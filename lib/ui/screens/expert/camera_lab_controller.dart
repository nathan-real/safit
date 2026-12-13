import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../domain/signal_processing/frame_stats.dart';
import '../../../domain/signal_processing/mark_detector.dart';
import '../../../models/camera_monitor.dart';
import '../../../models/camera_settings.dart';
import '../../../services/camera/high_speed_channel.dart';
import '../../../services/storage/camera_settings_service.dart';
import '../../../services/test/real_test_service.dart';

/// Logique du réglage de la caméra : reçoit les mesures, calcule les
/// statistiques, détecte les traits et enregistre vidéo + CSV à la demande.
///
/// Les réglages (blocages, correction d'exposition) partent des derniers
/// choisis et sont enregistrés à chaque changement : le test les reprend.
/// Comme pendant le test, les blocages sont appliqués 1 s après le
/// démarrage de la caméra, le temps qu'elle règle lumière et netteté.
class CameraLabController extends ChangeNotifier {
  CameraLabController(this._camera, {CameraSettingsService? settings}) : _settings = settings {
    final saved = settings?.settings.value ?? const CameraSettings();
    exposureLocked = saved.lockExposure;
    focusLocked = saved.lockFocus;
    exposureCompensation = saved.exposureCompensation;
  }

  final HighSpeedCameraChannel _camera;
  final CameraSettingsService? _settings;

  /// Temps laissé à la caméra pour régler lumière et netteté avant les blocages.
  static const settle = Duration(seconds: 1);
  Timer? _lockTimer;
  bool _disposed = false;

  /// Durée affichée sur la courbe.
  static const chartWindowNs = 2000000000;

  HighSpeedSession? session;
  String? error;
  bool starting = false;

  /// Vrai pendant l'arrêt : la caméra est coupée, l'analyse finit les dernières images.
  bool stopping = false;

  Rect roi = const Rect.fromLTWH(0.2, 0.4, 0.6, 0.15);

  /// Faux tant qu'aucune zone n'a été mémorisée sur le téléphone.
  bool roiSaved = false;

  /// Blocage de l'exposition choisi (appliqué [settle] après chaque réglage).
  bool exposureLocked = false;

  /// Correction d'exposition, en pas de [HighSpeedSession.aeCompensationStep] EV.
  int exposureCompensation = 0;

  /// Blocage de la mise au point choisi (appliqué [settle] après le démarrage).
  bool focusLocked = false;
  bool torchOn = false;

  /// Derniers réglages appliqués par la caméra (-1 si inconnus).
  int exposureTimeNs = -1;
  int iso = -1;
  int afState = -1;
  int markersPerTurn = 4;

  FrameStats stats = FrameStats(nominalFps: 240);
  final detector = MarkDetector();
  double sensorFps = 0;
  double videoFps = 0;

  /// Retard de l'analyse sur la vidéo (ms) : proche de 0 = analyse en temps réel.
  double analysisLagMs = 0;

  /// Dernières mesures, pour la courbe : (horodatage ns, luminosité).
  final chart = ListQueue<(int, double)>();

  StreamSubscription<SampleBatch>? _subscription;
  final _counterHistory = ListQueue<(int, int, int)>();
  int _lastAnalyzedNs = 0;

  StringBuffer? _recording;
  String? _recordingVideoPath;
  int recordedSamples = 0;
  List<String> lastSavedPaths = [];

  bool get isRunning => session != null;
  bool get isRecording => _recording != null;

  /// Nombre d'intervalles entre traits utilisés pour les moyennes affichées.
  static const intervalWindow = 8;

  /// Intervalle moyen entre deux traits (ms), sur les derniers traits.
  double? get meanIntervalMs {
    final intervals = detector.recentIntervals(intervalWindow);
    if (intervals.isEmpty) return null;
    return intervals.reduce((a, b) => a + b) / intervals.length / 1e6;
  }

  /// Écart-type des intervalles (ms) : mesure la régularité, donc la précision.
  double? get intervalSpreadMs {
    final intervals = detector.recentIntervals(intervalWindow);
    if (intervals.length < 2) return null;
    final mean = intervals.reduce((a, b) => a + b) / intervals.length;
    final variance = intervals.map((i) => (i - mean) * (i - mean)).reduce((a, b) => a + b) /
        (intervals.length - 1);
    return sqrt(variance) / 1e6;
  }

  /// Qualité du signal, comme sur l'écran du test.
  SignalQuality get signal {
    final marks = detector.marks;
    if (marks.isEmpty || chart.isEmpty) return SignalQuality.waiting;
    // Plus de trait depuis un moment : le volant est arrêté.
    if (chart.last.$1 - marks.last > 1200000000) return SignalQuality.waiting;
    return detector.contrast < RealTestService.weakContrast
        ? SignalQuality.weak
        : SignalQuality.good;
  }

  /// Vitesse du volant (tours/min), d'après l'intervalle moyen entre traits.
  double? get wheelRpm {
    final interval = meanIntervalMs;
    if (interval == null || interval <= 0) return null;
    return 60000 / (interval * markersPerTurn);
  }

  Future<void> start() async {
    starting = true;
    error = null;
    notifyListeners();
    try {
      _subscription = _camera.samples.listen(_onBatch, onError: _onStreamError);
      final s = await _camera.start(roi);
      if (_disposed) {
        // Écran quitté pendant l'ouverture : on ne laisse pas la caméra allumée.
        await _camera.stop();
        await _subscription?.cancel();
        _subscription = null;
        return;
      }
      session = s;
      torchOn = s.torchOn;
      stats = FrameStats(nominalFps: s.fps.toDouble());
      detector.reset();
      chart.clear();
      _counterHistory.clear();
      _lastAnalyzedNs = 0;
      exposureCompensation = exposureCompensation.clamp(s.aeCompensationMin, s.aeCompensationMax);
      if (exposureCompensation != 0) await _camera.setExposureCompensation(exposureCompensation);
      _lockAfterSettle();
    } on PlatformException catch (e) {
      error = e.message ?? e.code;
      await _subscription?.cancel();
      _subscription = null;
    } finally {
      starting = false;
      notifyListeners();
    }
  }

  /// Coupe la caméra, attend la fin de l'analyse, puis écrit le CSV si besoin.
  Future<void> stop() async {
    if (session == null || stopping) return;
    stopping = true;
    _lockTimer?.cancel();
    notifyListeners();
    try {
      await _camera.stop();
    } on PlatformException catch (e) {
      error = e.message ?? e.code;
    }
    // La vidéo a été terminée par l'arrêt ; il reste le CSV.
    if (isRecording) await _saveCsv(_recordingVideoPath);
    await _subscription?.cancel();
    _subscription = null;
    session = null;
    stopping = false;
    notifyListeners();
  }

  /// Reprend la zone de détection mémorisée sur le téléphone, s'il y en a une.
  Future<void> loadSavedRoi() async {
    try {
      final saved = await _camera.loadRoi();
      if (saved != null) {
        roi = saved;
        roiSaved = true;
        notifyListeners();
      }
    } on MissingPluginException {
      // Pas de caméra native (tests, autre plateforme) : on garde la zone par défaut.
    }
  }

  /// Déplace la zone de détection et la mémorise : elle servira à chaque test.
  void setRoi(Rect value) {
    roi = value;
    roiSaved = true;
    if (isRunning) _camera.setRoi(value);
    _camera.saveRoi(value);
    notifyListeners();
  }

  void setExposureLocked(bool value) {
    exposureLocked = value;
    if (isRunning) _camera.setExposureLocked(value);
    _save();
    notifyListeners();
  }

  /// Une exposition bloquée ignore la correction : on la relâche le temps
  /// que la caméra s'adapte, puis on la rebloque.
  void setExposureCompensation(int steps) {
    exposureCompensation = steps;
    if (isRunning) {
      if (exposureLocked) _camera.setExposureLocked(false);
      _camera.setExposureCompensation(steps);
      _lockAfterSettle();
    }
    _save();
    notifyListeners();
  }

  /// Correction d'exposition courante, en EV.
  double get exposureCompensationEv => exposureCompensation * (session?.aeCompensationStep ?? 0);

  void setFocusLocked(bool value) {
    focusLocked = value;
    if (isRunning) _camera.setFocusLocked(value);
    _save();
    notifyListeners();
  }

  /// Le flash change beaucoup la lumière : on relâche l'exposition le temps
  /// que la caméra s'y adapte, puis on la rebloque si elle doit l'être.
  void setTorch(bool value) {
    torchOn = value;
    _camera.setTorch(value);
    if (isRunning && exposureLocked) {
      _camera.setExposureLocked(false);
      _lockAfterSettle();
    }
    notifyListeners();
  }

  /// Applique les blocages choisis une fois la caméra réglée.
  void _lockAfterSettle() {
    _lockTimer?.cancel();
    if (!exposureLocked && !focusLocked) return;
    _lockTimer = Timer(settle, () async {
      if (!isRunning || stopping) return;
      try {
        if (exposureLocked) await _camera.setExposureLocked(true);
        if (focusLocked) await _camera.setFocusLocked(true);
      } on PlatformException {
        // Caméra arrêtée entre-temps.
      }
    });
  }

  void _save() {
    final settings = _settings;
    if (settings == null) return;
    settings.save(
      settings.settings.value.copyWith(
        lockExposure: exposureLocked,
        lockFocus: focusLocked,
        exposureCompensation: exposureCompensation,
      ),
    );
  }

  void setMarkersPerTurn(int value) {
    markersPerTurn = value.clamp(1, 64);
    notifyListeners();
  }

  /// Démarre l'enregistrement de la vidéo et du CSV des mesures.
  Future<void> startRecording() async {
    final s = session;
    if (s == null || isRecording) return;
    final r = roi;
    _recordingVideoPath = await _camera.startRecording();
    _recording = StringBuffer()
      ..writeln('# SAFiT - prototype caméra (vidéo + analyse de chaque image)')
      ..writeln('# date=${DateTime.now().toIso8601String()}')
      ..writeln('# camera=${s.cameraId} taille=${s.captureWidth}x${s.captureHeight} '
          'fps=${s.fps} haute_vitesse=${s.highSpeed}')
      ..writeln('# roi=${r.left.toStringAsFixed(3)},${r.top.toStringAsFixed(3)},'
          '${r.width.toStringAsFixed(3)},${r.height.toStringAsFixed(3)} '
          'marqueurs_par_tour=$markersPerTurn exposition_bloquee=$exposureLocked '
          'correction_ev=${exposureCompensationEv.toStringAsFixed(2)} focus_bloque=$focusLocked flash=$torchOn')
      ..writeln('# au debut : temps_de_pose_ms=${exposureTimeNs < 0 ? '?' : (exposureTimeNs / 1e6).toStringAsFixed(3)} '
          'iso=${iso < 0 ? '?' : iso}')
      ..writeln('# video=${_recordingVideoPath ?? '-'}')
      ..writeln('# instant_trait_ns : instant du passage sous le seuil, interpolé entre deux images')
      ..writeln('# traits_ajoutes : traits manqués pendant un trou d\'images, ajoutés juste avant ce trait')
      ..writeln('timestamp_ns,luminosite,trait,instant_trait_ns,traits_ajoutes');
    recordedSamples = 0;
    notifyListeners();
  }

  /// Termine la vidéo et écrit le CSV ; renvoie les chemins des fichiers.
  Future<List<String>> stopRecording() async {
    if (!isRecording) return const [];
    final video = await _camera.stopRecording();
    return _saveCsv(video);
  }

  Future<List<String>> _saveCsv(String? videoPath) async {
    final buffer = _recording;
    _recording = null;
    _recordingVideoPath = null;
    if (buffer == null) return const [];

    final dir = await _camera.outputDirectory();
    if (dir == null) {
      error = 'Dossier de sortie introuvable';
      notifyListeners();
      return const [];
    }
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
    final file = File('$dir/safit_camera_$stamp.csv');
    await file.writeAsString(buffer.toString());
    lastSavedPaths = [file.path, ?videoPath];
    notifyListeners();
    return lastSavedPaths;
  }

  void _onBatch(SampleBatch batch) {
    final recording = _recording;
    for (var i = 0; i < batch.timestampsNs.length; i++) {
      final t = batch.timestampsNs[i];
      final y = batch.luma[i];
      stats.add(t);
      final addedBefore = detector.addedMarks;
      final mark = detector.add(t, y);
      chart.add((t, y));
      recording?.writeln(
        mark
            ? '$t,${y.toStringAsFixed(4)},1,${detector.marks.last},${detector.addedMarks - addedBefore}'
            : '$t,${y.toStringAsFixed(4)},0,,',
      );
      _lastAnalyzedNs = t;
    }
    if (recording != null) recordedSamples += batch.timestampsNs.length;
    while (chart.isNotEmpty && chart.last.$1 - chart.first.$1 > chartWindowNs) {
      chart.removeFirst();
    }
    if (batch.lastEncodedNs > 0 && _lastAnalyzedNs > 0) {
      analysisLagMs = (batch.lastEncodedNs - _lastAnalyzedNs) / 1e6;
    }
    _updateCounters(batch.sensorFrames, batch.encodedFrames);
    exposureTimeNs = batch.exposureTimeNs;
    iso = batch.iso;
    afState = batch.afState;
    notifyListeners();
  }

  /// Images capteur et images vidéo par seconde (horloge du téléphone).
  void _updateCounters(int sensorFrames, int encodedFrames) {
    if (sensorFrames < 0 || encodedFrames < 0) return;
    final now = DateTime.now().microsecondsSinceEpoch;
    _counterHistory.add((now, sensorFrames, encodedFrames));
    while (now - _counterHistory.first.$1 > 1000000) {
      _counterHistory.removeFirst();
    }
    final (t0, sensor0, encoded0) = _counterHistory.first;
    final elapsed = now - t0;
    if (elapsed > 0) {
      sensorFps = (sensorFrames - sensor0) * 1e6 / elapsed;
      videoFps = (encodedFrames - encoded0) * 1e6 / elapsed;
    }
  }

  void _onStreamError(Object e) {
    error = e is PlatformException ? (e.message ?? e.code) : e.toString();
    stop();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _lockTimer?.cancel();
    stop();
    _disposed = true;
    super.dispose();
  }
}
