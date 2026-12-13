import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

import '../../models/heart_rate.dart';

/// Accès Bluetooth dont a besoin la ceinture. Séparé de la logique de
/// connexion pour pouvoir la tester sans ceinture ni Bluetooth.
abstract interface class HeartRateLink {
  /// Demande les autorisations et vérifie que le Bluetooth est allumé.
  /// Renvoie null si tout est prêt.
  Future<HeartRateProblem?> prepare();

  /// Vrai si on peut chercher tout de suite, sans rien demander à l'utilisateur.
  Future<bool> isReady();

  /// Ceintures vues pendant la recherche (la même peut revenir plusieurs fois).
  Stream<HeartRateDevice> get found;
  Future<void> startScan();
  Future<void> stopScan();

  Future<void> connect(String deviceId, Duration timeout);
  Future<void> disconnect(String deviceId);

  /// Vrai à chaque connexion, faux à chaque déconnexion.
  Stream<bool> connection(String deviceId);

  /// Messages bruts de FC, après [enableMeasurements].
  Stream<Uint8List> measurements(String deviceId);
  Future<void> enableMeasurements(String deviceId);
  Future<int?> readBattery(String deviceId);
}

/// Version réelle, identique sur Android et iPhone. Elle n'utilise que les
/// services Bluetooth standard : FC (0x180D) et batterie (0x180F).
class UniversalBleHeartRateLink implements HeartRateLink {
  static final _heartRateService = BleUuidParser.string('180d');
  static final _heartRateMeasurement = BleUuidParser.string('2a37');
  static final _batteryService = BleUuidParser.string('180f');
  static final _batteryLevel = BleUuidParser.string('2a19');
  static const _commandTimeout = Duration(seconds: 10);

  @override
  Future<HeartRateProblem?> prepare() async {
    try {
      await UniversalBle.requestPermissions();
    } on UniversalBleException catch (e) {
      // Téléphone (ou émulateur) sans Bluetooth.
      return e.code == UniversalBleErrorCode.notSupported
          ? HeartRateProblem.bluetoothOff
          : HeartRateProblem.permissionDenied;
    } on Exception {
      return HeartRateProblem.permissionDenied;
    }
    return switch (await UniversalBle.getBluetoothAvailabilityState()) {
      AvailabilityState.poweredOn => null,
      AvailabilityState.unauthorized => HeartRateProblem.permissionDenied,
      _ => HeartRateProblem.bluetoothOff,
    };
  }

  @override
  Future<bool> isReady() async =>
      await UniversalBle.hasPermissions() &&
      await UniversalBle.getBluetoothAvailabilityState() == AvailabilityState.poweredOn;

  @override
  Stream<HeartRateDevice> get found => UniversalBle.scanStream
      .where((d) => d.name?.isNotEmpty ?? false)
      .map((d) => HeartRateDevice(id: d.deviceId, name: d.name!));

  @override
  Future<void> startScan() =>
      UniversalBle.startScan(scanFilter: ScanFilter(withServices: [_heartRateService]));

  @override
  Future<void> stopScan() => UniversalBle.stopScan();

  @override
  Future<void> connect(String deviceId, Duration timeout) => UniversalBle.connect(
        deviceId,
        timeout: timeout,
        // Libère la ceinture aussitôt si l'app est fermée.
        platformConfig: ConnectionPlatformConfig(
          android: AndroidConnectionOptions(closeGattOnDetach: true),
        ),
      );

  @override
  Future<void> disconnect(String deviceId) =>
      UniversalBle.disconnect(deviceId, timeout: const Duration(seconds: 3));

  @override
  Stream<bool> connection(String deviceId) => UniversalBle.connectionStream(deviceId);

  @override
  Stream<Uint8List> measurements(String deviceId) => UniversalBle.characteristicValueStream(
        deviceId,
        _heartRateMeasurement,
        serviceId: _heartRateService,
      );

  @override
  Future<void> enableMeasurements(String deviceId) async {
    await UniversalBle.discoverServices(deviceId, timeout: _commandTimeout);
    await UniversalBle.subscribeNotifications(
      deviceId,
      _heartRateService,
      _heartRateMeasurement,
      timeout: _commandTimeout,
    );
  }

  @override
  Future<int?> readBattery(String deviceId) async {
    final value = await UniversalBle.read(
      deviceId,
      _batteryService,
      _batteryLevel,
      timeout: _commandTimeout,
    );
    return value.isEmpty ? null : value.first;
  }
}
