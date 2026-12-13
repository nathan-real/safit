import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Session caméra ouverte côté natif (voir HighSpeedCameraPlugin.kt sur
/// Android, HighSpeedCameraPlugin.swift sur iPhone).
class HighSpeedSession {
  HighSpeedSession.fromMap(Map<Object?, Object?> m)
      : textureId = m['textureId'] as int,
        previewWidth = m['previewWidth'] as int,
        previewHeight = m['previewHeight'] as int,
        captureWidth = m['captureWidth'] as int,
        captureHeight = m['captureHeight'] as int,
        fps = m['fps'] as int,
        highSpeed = m['highSpeed'] as bool,
        cameraId = m['cameraId'] as String,
        sensorOrientation = m['sensorOrientation'] as int,
        highSpeedOptions = (m['highSpeedOptions'] as List).cast<String>(),
        aeCompensationMin = m['aeCompensationMin'] as int? ?? 0,
        aeCompensationMax = m['aeCompensationMax'] as int? ?? 0,
        aeCompensationStep = (m['aeCompensationStep'] as num?)?.toDouble() ?? 0,
        hasTorch = m['hasTorch'] as bool? ?? false,
        torchOn = m['torchOn'] as bool? ?? false;

  /// Texture Flutter où s'affiche l'aperçu.
  final int textureId;
  final int previewWidth;
  final int previewHeight;
  final int captureWidth;
  final int captureHeight;

  /// Fréquence demandée à la caméra.
  final int fps;

  /// Vrai si la session « haute vitesse » a pu être ouverte.
  final bool highSpeed;
  final String cameraId;
  final int sensorOrientation;

  /// Modes haute vitesse proposés par le téléphone, ex. « 1280x720@240 ».
  final List<String> highSpeedOptions;

  /// Correction d'exposition possible, en pas de [aeCompensationStep] EV.
  final int aeCompensationMin;
  final int aeCompensationMax;
  final double aeCompensationStep;

  /// Vrai si la caméra utilisée a un flash.
  final bool hasTorch;

  /// Vrai si le flash a été allumé au démarrage (réglage mémorisé).
  final bool torchOn;

  /// Faux si le téléphone ne permet pas de corriger l'exposition.
  bool get canCompensateExposure => aeCompensationMax > aeCompensationMin && aeCompensationStep > 0;
}

/// Ce que la caméra du téléphone permet, sans l'allumer.
class CameraDescription {
  CameraDescription.fromMap(Map<Object?, Object?> m)
      : available = m['available'] as bool,
        highSpeed = m['highSpeed'] as bool? ?? false,
        fps = m['fps'] as int? ?? 0,
        error = m['error'] as String?;

  /// Faux s'il n'y a pas de caméra arrière utilisable.
  final bool available;

  /// Vrai si le mode haute vitesse (≈240 fps) est accessible à l'app.
  final bool highSpeed;
  final int fps;
  final String? error;
}

/// Lot de mesures envoyé environ toutes les 50 ms.
class SampleBatch {
  SampleBatch.fromMap(Map<Object?, Object?> m)
      : timestampsNs = m['t'] as Int64List,
        luma = m['y'] as Float32List,
        sensorFrames = m['sensorFrames'] as int,
        encodedFrames = m['encodedFrames'] as int,
        lastEncodedNs = m['lastEncodedNs'] as int,
        exposureTimeNs = m['exposureTimeNs'] as int? ?? -1,
        iso = m['iso'] as int? ?? -1,
        afState = m['afState'] as int? ?? -1;

  /// Horodatage capteur de chaque image analysée (nanosecondes).
  final Int64List timestampsNs;

  /// Luminosité moyenne de la zone de détection (0 = noir, 1 = blanc).
  final Float32List luma;

  /// Total d'images sorties du capteur depuis le démarrage (-1 si inconnu).
  final int sensorFrames;

  /// Total d'images vidéo encodées (-1 si inconnu).
  final int encodedFrames;

  /// Horodatage de la dernière image vidéo encodée (-1 si inconnu) :
  /// l'écart avec la dernière image analysée donne le retard de l'analyse.
  final int lastEncodedNs;

  /// Temps de pose choisi par la caméra (ns, -1 si inconnu).
  final int exposureTimeNs;

  /// Sensibilité ISO (-1 si inconnue).
  final int iso;

  /// État de la mise au point (CaptureResult.CONTROL_AF_STATE d'Android, -1 si inconnu).
  final int afState;
}

/// Accès à la caméra haute fréquence (Android et iPhone).
class HighSpeedCameraChannel {
  static const _methods = MethodChannel('safit/highspeed');
  static const _events = EventChannel('safit/highspeed/samples');

  Stream<SampleBatch> get samples => _events
      .receiveBroadcastStream()
      .map((m) => SampleBatch.fromMap(m as Map<Object?, Object?>));

  /// [roi] : zone de détection en coordonnées de l'aperçu (0..1).
  Future<HighSpeedSession> start(Rect roi) async {
    final result = await _methods.invokeMapMethod<Object?, Object?>(
      'start',
      {'roi': _roiArgs(roi)},
    );
    return HighSpeedSession.fromMap(result!);
  }

  /// Arrête la caméra ; se termine quand toutes les images filmées sont analysées.
  Future<void> stop() => _methods.invokeMethod('stop');

  Future<void> setRoi(Rect roi) => _methods.invokeMethod('setRoi', _roiArgs(roi));

  Future<void> setExposureLocked(bool locked) =>
      _methods.invokeMethod('setExposureLocked', locked);

  /// Correction d'exposition, en pas de [HighSpeedSession.aeCompensationStep] EV.
  Future<void> setExposureCompensation(int steps) =>
      _methods.invokeMethod('setExposureCompensation', steps);

  /// Bloque la mise au point à sa position actuelle, ou la relâche.
  Future<void> setFocusLocked(bool locked) => _methods.invokeMethod('setFocusLocked', locked);

  /// Allume ou éteint le flash en continu. Le choix est mémorisé sur le
  /// téléphone : il s'applique à chaque démarrage de la caméra, donc aux tests.
  Future<void> setTorch(bool on) => _methods.invokeMethod('setTorch', on);

  /// Commence à enregistrer la vidéo ; renvoie le chemin du futur fichier MP4.
  Future<String?> startRecording() => _methods.invokeMethod<String>('startRecording');

  /// Termine la vidéo ; renvoie son chemin (null si rien n'a été écrit).
  Future<String?> stopRecording() => _methods.invokeMethod<String>('stopRecording');

  /// Dossier où enregistrer les fichiers de mesures : accessible en USB sur
  /// Android (Android/data/fr.ensc.safit/files), dans l'app « Fichiers » sur
  /// iPhone (Sur mon iPhone › SAFiT).
  Future<String?> outputDirectory() => _methods.invokeMethod<String>('outputDirectory');

  Future<CameraDescription> describe() async {
    final result = await _methods.invokeMapMethod<Object?, Object?>('describe');
    return CameraDescription.fromMap(result!);
  }

  /// Zone de détection mémorisée sur le téléphone, ou null si jamais réglée.
  Future<Rect?> loadRoi() async {
    final r = await _methods.invokeListMethod<double>('loadRoi');
    return r == null ? null : Rect.fromLTWH(r[0], r[1], r[2], r[3]);
  }

  Future<void> saveRoi(Rect roi) => _methods.invokeMethod('saveRoi', _roiArgs(roi));

  static List<double> _roiArgs(Rect r) => [r.left, r.top, r.width, r.height];
}
