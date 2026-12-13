import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/heart_rate.dart';
import '../../models/sensor_connection.dart';
import '../storage/local_store.dart';
import 'heart_rate_link.dart';
import 'heart_rate_measurement.dart';
import 'heart_rate_service.dart';

/// Vraie ceinture, en Bluetooth.
///
/// Si la connexion se coupe toute seule (ceinture trop loin, module déclipsé),
/// on réessaie jusqu'à ce qu'elle revienne ou que l'utilisateur annule.
/// Pendant ce temps la FC est vide : on n'affiche jamais une vieille valeur.
class PolarHeartRateService implements HeartRateService {
  PolarHeartRateService({HeartRateLink? link, this._store})
      : _link = link ?? UniversalBleHeartRateLink();

  static const _file = 'ceinture';

  /// Où mémoriser la dernière ceinture connectée (null : pas mémorisée).
  final LocalStore? _store;

  /// Durée maximale d'une recherche.
  static const scanTimeout = Duration(seconds: 12);

  /// Après la première ceinture trouvée, temps laissé pour en voir d'autres.
  static const scanExtra = Duration(seconds: 2);

  /// Durée de la recherche automatique de la dernière ceinture.
  static const reconnectTimeout = Duration(seconds: 30);

  static const connectTimeout = Duration(seconds: 15);
  static const retryDelay = Duration(seconds: 2);

  /// Sans message pendant ce temps (il en arrive un par seconde), la FC
  /// affichée n'est plus valable.
  static const staleAfter = Duration(seconds: 5);

  final HeartRateLink _link;
  final _state = ValueNotifier(const HeartRateState());
  final _samples = StreamController<HeartRateSample>.broadcast();

  /// Incrémenté à chaque action : une connexion ou une recherche dont le
  /// numéro n'est plus le bon a été annulée.
  int _generation = 0;
  bool _disposed = false;

  /// L'utilisateur a touché « Déconnecter » ou « Annuler » : on ne se
  /// reconnecte plus tout seul avant la prochaine connexion (ou relance de l'app).
  bool _stoppedByUser = false;
  HeartRateDevice? _device;
  StreamSubscription<bool>? _connectionSub;
  StreamSubscription<Uint8List>? _measurementSub;
  Timer? _staleTimer;
  Completer<void>? _scanDone;

  @override
  ValueListenable<HeartRateState> get state => _state;

  @override
  Stream<HeartRateSample> get samples => _samples.stream;

  bool _isCurrent(int generation) => !_disposed && generation == _generation;

  @override
  Future<void> scan() async {
    if (_state.value.connection != SensorConnection.disconnected) return;
    final generation = ++_generation;
    _state.value = const HeartRateState(connection: SensorConnection.searching);

    final devices = <String, HeartRateDevice>{};
    HeartRateProblem? problem;
    Timer? extra;
    try {
      problem = await _link.prepare();
      if (problem == null && _isCurrent(generation)) {
        await _search(scanTimeout, (device, finish) {
          devices[device.id] = device;
          extra ??= Timer(scanExtra, finish);
        });
        if (devices.isEmpty) problem = HeartRateProblem.notFound;
      }
    } on Exception catch (e) {
      debugPrint('Ceinture : recherche impossible : $e');
      problem = HeartRateProblem.scanFailed;
    } finally {
      extra?.cancel();
    }
    if (!_isCurrent(generation)) return;
    _state.value = HeartRateState(foundDevices: devices.values.toList(), problem: problem);
  }

  /// Cherche jusqu'à [timeout], ou jusqu'à ce que [onFound] appelle `finish`
  /// ou que la recherche soit annulée ([_endScan]).
  Future<void> _search(
    Duration timeout,
    void Function(HeartRateDevice device, void Function() finish) onFound,
  ) async {
    final done = _scanDone = Completer<void>();
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    final found = _link.found.listen((device) => onFound(device, finish));
    Timer? limit;
    try {
      await _link.startScan();
      limit = Timer(timeout, finish);
      await done.future;
    } finally {
      limit?.cancel();
      unawaited(found.cancel());
      await _quietly(_link.stopScan());
    }
  }

  /// On cherche la ceinture avant de s'y connecter : c'est plus fiable sur
  /// Android qu'une connexion directe à une adresse pas vue récemment.
  @override
  Future<void> reconnectLast() async {
    if (_disposed || _stoppedByUser) return;
    if (_state.value.connection != SensorConnection.disconnected) return;
    final generation = ++_generation;
    try {
      final device = await _loadLast();
      if (device == null || !await _link.isReady() || !_isCurrent(generation)) return;
      _state.value = HeartRateState(connection: SensorConnection.searching, device: device);
      var seen = false;
      await _search(reconnectTimeout, (found, finish) {
        if (found.id != device.id) return;
        seen = true;
        finish();
      });
      if (!_isCurrent(generation)) return;
      if (seen) {
        await connect(device);
        return;
      }
    } on Exception catch (e) {
      debugPrint('Ceinture : reconnexion automatique impossible : $e');
    }
    if (_isCurrent(generation)) _state.value = const HeartRateState();
  }

  Future<HeartRateDevice?> _loadLast() async {
    final json = await _store?.read(_file);
    if (json case {'id': final String id, 'name': final String name}) {
      return HeartRateDevice(id: id, name: name);
    }
    return null;
  }

  @override
  Future<void> connect(HeartRateDevice device) async {
    final generation = ++_generation;
    _stoppedByUser = false;
    _endScan();
    final previous = _device;
    _release();
    if (previous != null && previous.id != device.id) await _quietly(_link.disconnect(previous.id));
    if (!_isCurrent(generation)) return;

    _device = device;
    final foundDevices = _state.value.foundDevices;
    _state.value = HeartRateState(
      connection: SensorConnection.connecting,
      foundDevices: foundDevices,
    );

    // La première tentative échoue parfois sur Android sans raison : on en fait deux.
    for (var attempt = 0; attempt < 2; attempt++) {
      if (await _open(device, generation)) {
        final store = _store;
        if (store != null) {
          await _quietly(store.write(_file, {'id': device.id, 'name': device.name}));
        }
        return;
      }
      if (!_isCurrent(generation)) return;
    }
    _device = null;
    _state.value = HeartRateState(
      foundDevices: foundDevices,
      problem: HeartRateProblem.connectionFailed,
    );
  }

  @override
  Future<void> disconnect() async {
    _generation++;
    _stoppedByUser = true;
    _endScan();
    final device = _device;
    _device = null;
    _state.value = HeartRateState(foundDevices: _state.value.foundDevices);
    _release();
    if (device != null) await _quietly(_link.disconnect(device.id));
  }

  /// Une tentative complète : connexion, abonnement à la FC, batterie.
  Future<bool> _open(HeartRateDevice device, int generation) async {
    var ready = false;
    var lost = false;
    try {
      await _link.connect(device.id, connectTimeout);
      if (!_isCurrent(generation)) {
        // Annulée pendant la connexion (sauf si on s'est reconnecté à la même).
        if (_device?.id != device.id) await _quietly(_link.disconnect(device.id));
        return false;
      }
      _connectionSub = _link.connection(device.id).listen((connected) {
        if (connected || !_isCurrent(generation)) return;
        lost = true;
        if (ready) unawaited(_reconnect(device, generation));
      });
      _measurementSub = _link.measurements(device.id).listen((bytes) {
        if (_isCurrent(generation)) _onMeasurement(bytes);
      });
      await _link.enableMeasurements(device.id);

      int? battery;
      try {
        battery = await _link.readBattery(device.id);
      } on Exception catch (e) {
        debugPrint('Ceinture : batterie illisible : $e');
      }
      if (!_isCurrent(generation)) return false;
      if (lost) throw StateError('Connexion perdue pendant la préparation');

      ready = true;
      _state.value = HeartRateState(
        connection: SensorConnection.connected,
        device: device,
        bpm: _state.value.bpm,
        batteryPercent: battery,
        foundDevices: _state.value.foundDevices,
      );
      return true;
    } catch (e) {
      debugPrint('Ceinture : connexion impossible : $e');
      if (_isCurrent(generation)) {
        _release();
        _setBpm(null);
        await _quietly(_link.disconnect(device.id));
      }
      return false;
    }
  }

  Future<void> _reconnect(HeartRateDevice device, int generation) async {
    _release();
    _state.value = HeartRateState(
      connection: SensorConnection.connecting,
      device: device,
      foundDevices: _state.value.foundDevices,
    );
    while (_isCurrent(generation)) {
      if (await _open(device, generation)) return;
      await Future<void>.delayed(retryDelay);
    }
  }

  void _onMeasurement(Uint8List bytes) {
    final measurement = HeartRateMeasurement.parse(bytes);
    if (measurement == null) return;
    _staleTimer?.cancel();
    _staleTimer = Timer(staleAfter, () => _setBpm(null));
    _setBpm(measurement.bpm);
    final bpm = measurement.bpm;
    if (bpm != null) {
      _samples.add(HeartRateSample(
        timestamp: DateTime.now(),
        bpm: bpm,
        rrIntervalsMs: measurement.rrIntervalsMs,
      ));
    }
  }

  void _setBpm(int? bpm) {
    final s = _state.value;
    _state.value = HeartRateState(
      connection: s.connection,
      device: s.device,
      bpm: bpm,
      batteryPercent: s.batteryPercent,
      foundDevices: s.foundDevices,
    );
  }

  void _endScan() {
    final done = _scanDone;
    if (done != null && !done.isCompleted) done.complete();
  }

  /// Arrête d'écouter la ceinture (effet immédiat, rien à attendre).
  void _release() {
    _staleTimer?.cancel();
    unawaited(_connectionSub?.cancel());
    unawaited(_measurementSub?.cancel());
    _connectionSub = null;
    _measurementSub = null;
  }

  /// Pour les arrêts : une erreur ici ne change rien pour l'utilisateur.
  Future<void> _quietly(Future<void> action) async {
    try {
      await action;
    } on Exception catch (e) {
      debugPrint('Ceinture : $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _endScan();
    final device = _device;
    _release();
    if (device != null) unawaited(_quietly(_link.disconnect(device.id)));
    _samples.close();
    _state.dispose();
  }
}
