import 'dart:async';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:safit/models/heart_rate.dart';
import 'package:safit/models/sensor_connection.dart';
import 'package:safit/services/ble/heart_rate_link.dart';
import 'package:safit/services/ble/polar_heart_rate_service.dart';
import 'package:safit/services/storage/local_store.dart';

const _belt = HeartRateDevice(id: 'aa:bb', name: 'Polar H10 12345678');

/// Fichiers gardés en mémoire.
class _FakeStore implements LocalStore {
  final files = <String, Object?>{};

  @override
  Future<Object?> read(String name) async => files[name];
  @override
  Future<void> write(String name, Object? json) async => files[name] = json;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Faux Bluetooth, piloté à la main.
class _FakeLink implements HeartRateLink {
  HeartRateProblem? problem;
  int failures = 0;
  Completer<void>? pendingConnect;
  bool batteryFails = false;
  bool ready = true;
  int connects = 0;
  int disconnects = 0;
  bool scanning = false;

  final foundController = StreamController<HeartRateDevice>.broadcast();
  final connectionController = StreamController<bool>.broadcast();
  final measurementController = StreamController<Uint8List>.broadcast();

  void sendBpm(int bpm) => measurementController.add(Uint8List.fromList([0x10, bpm, 0x00, 0x04]));

  @override
  Future<HeartRateProblem?> prepare() async => problem;
  @override
  Future<bool> isReady() async => ready;
  @override
  Stream<HeartRateDevice> get found => foundController.stream;
  @override
  Future<void> startScan() async => scanning = true;
  @override
  Future<void> stopScan() async => scanning = false;
  @override
  Future<void> connect(String deviceId, Duration timeout) async {
    connects++;
    await pendingConnect?.future;
    if (failures > 0) {
      failures--;
      throw Exception('échec');
    }
  }

  @override
  Future<void> disconnect(String deviceId) async => disconnects++;
  @override
  Stream<bool> connection(String deviceId) => connectionController.stream;
  @override
  Stream<Uint8List> measurements(String deviceId) => measurementController.stream;
  @override
  Future<void> enableMeasurements(String deviceId) async {}
  @override
  Future<int?> readBattery(String deviceId) async =>
      batteryFails ? throw Exception('illisible') : 90;
}

void main() {
  late _FakeLink link;
  late PolarHeartRateService service;
  late _FakeStore store;

  HeartRateState state() => service.state.value;

  void run(void Function(FakeAsync async) body) => fakeAsync((async) {
        link = _FakeLink();
        store = _FakeStore();
        service = PolarHeartRateService(link: link, store: store);
        body(async);
        service.dispose();
        async.flushMicrotasks();
      });

  void connect(FakeAsync async) {
    service.connect(_belt);
    async.flushMicrotasks();
  }

  test('Recherche : liste la ceinture une seule fois et arrête de chercher', () {
    run((async) {
      service.scan();
      async.flushMicrotasks();
      expect(state().connection, SensorConnection.searching);
      link.foundController
        ..add(_belt)
        ..add(_belt);
      async.elapse(PolarHeartRateService.scanExtra);
      expect(state().connection, SensorConnection.disconnected);
      expect(state().foundDevices.single.name, _belt.name);
      expect(state().problem, isNull);
      expect(link.scanning, isFalse);
    });
  });

  test('Recherche sans résultat, Bluetooth éteint, accès refusé', () {
    run((async) {
      service.scan();
      async.elapse(PolarHeartRateService.scanTimeout);
      expect(state().problem, HeartRateProblem.notFound);

      for (final problem in [HeartRateProblem.bluetoothOff, HeartRateProblem.permissionDenied]) {
        link.problem = problem;
        service.scan();
        async.flushMicrotasks();
        expect(state().connection, SensorConnection.disconnected);
        expect(state().problem, problem);
      }
    });
  });

  test('Connexion : FC, batterie et RR', () {
    run((async) {
      final samples = <HeartRateSample>[];
      service.samples.listen(samples.add);
      connect(async);
      expect(state().isConnected, isTrue);
      expect(state().batteryPercent, 90);
      expect(state().bpm, isNull);

      link.sendBpm(72);
      async.flushMicrotasks();
      expect(state().bpm, 72);
      expect(samples.single.rrIntervalsMs, [1000]);
    });
  });

  test('Batterie illisible : connectée quand même', () {
    run((async) {
      link.batteryFails = true;
      connect(async);
      expect(state().isConnected, isTrue);
      expect(state().batteryPercent, isNull);
    });
  });

  test('Un premier échec est réessayé, deux échecs sont signalés', () {
    run((async) {
      link.failures = 1;
      connect(async);
      expect(state().isConnected, isTrue);

      service.disconnect();
      async.flushMicrotasks();
      link.failures = 2;
      connect(async);
      expect(state().connection, SensorConnection.disconnected);
      expect(state().problem, HeartRateProblem.connectionFailed);
    });
  });

  test('Plus de messages : la FC est vidée', () {
    run((async) {
      connect(async);
      link.sendBpm(72);
      async.elapse(PolarHeartRateService.staleAfter);
      expect(state().isConnected, isTrue);
      expect(state().bpm, isNull);
    });
  });

  test('Connexion perdue : FC vidée, puis reconnexion', () {
    run((async) {
      connect(async);
      link.sendBpm(72);
      async.flushMicrotasks();

      link.failures = 3;
      link.connectionController.add(false);
      async.flushMicrotasks();
      expect(state().isReconnecting, isTrue);
      expect(state().bpm, isNull);

      async.elapse(PolarHeartRateService.retryDelay * 3);
      expect(state().isConnected, isTrue);
      link.sendBpm(95);
      async.flushMicrotasks();
      expect(state().bpm, 95);
    });
  });

  test('Déconnexion voulue : pas de reconnexion', () {
    run((async) {
      connect(async);
      service.disconnect();
      link.connectionController.add(false);
      async.elapse(const Duration(minutes: 1));
      expect(state().connection, SensorConnection.disconnected);
      expect(link.connects, 1);
      expect(link.disconnects, 1);
    });
  });

  test('Annuler pendant la reconnexion arrête les tentatives', () {
    run((async) {
      connect(async);
      link.failures = 1000;
      link.connectionController.add(false);
      async.elapse(const Duration(seconds: 5));
      service.disconnect();
      async.flushMicrotasks();
      final connects = link.connects;
      async.elapse(const Duration(minutes: 1));
      expect(link.connects, connects);
      expect(state().connection, SensorConnection.disconnected);
    });
  });

  test('La dernière ceinture est retrouvée au lancement suivant', () {
    run((async) {
      connect(async);
      service.dispose();
      async.flushMicrotasks();

      service = PolarHeartRateService(link: link, store: store)..reconnectLast();
      async.flushMicrotasks();
      expect(state().connection, SensorConnection.searching);
      expect(state().device!.name, _belt.name);

      link.foundController.add(const HeartRateDevice(id: 'autre', name: 'Autre ceinture'));
      async.flushMicrotasks();
      expect(state().connection, SensorConnection.searching);

      link.foundController.add(_belt);
      async.flushMicrotasks();
      expect(state().isConnected, isTrue);
      expect(link.scanning, isFalse);
    });
  });

  test('Reconnexion automatique : reste discrète si rien n\'est possible', () {
    run((async) {
      // Aucune ceinture mémorisée.
      service.reconnectLast();
      async.flushMicrotasks();
      expect(link.scanning, isFalse);

      store.files['ceinture'] = {'id': _belt.id, 'name': _belt.name};
      // Bluetooth éteint ou accès refusé.
      link.ready = false;
      service.reconnectLast();
      async.flushMicrotasks();
      expect(link.scanning, isFalse);

      // Ceinture absente.
      link.ready = true;
      service.reconnectLast();
      async.elapse(PolarHeartRateService.reconnectTimeout);
      expect(state().connection, SensorConnection.disconnected);
      expect(state().problem, isNull);
      expect(link.scanning, isFalse);
    });
  });

  test('Après « Déconnecter », pas de reconnexion automatique', () {
    run((async) {
      connect(async);
      service.disconnect();
      async.flushMicrotasks();
      service.reconnectLast();
      async.flushMicrotasks();
      expect(state().connection, SensorConnection.disconnected);
      expect(link.scanning, isFalse);
    });
  });

  test('Annuler pendant la connexion : la ceinture est libérée', () {
    run((async) {
      final pending = link.pendingConnect = Completer<void>();
      connect(async);
      expect(state().connection, SensorConnection.connecting);
      service.disconnect();
      async.flushMicrotasks();
      pending.complete();
      async.flushMicrotasks();
      expect(state().connection, SensorConnection.disconnected);
      expect(link.disconnects, 2);
    });
  });
}
