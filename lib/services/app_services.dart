import 'dart:io';

import 'package:flutter/widgets.dart';

import '../models/camera_state.dart';
import 'ble/heart_rate_service.dart';
import 'ble/mock_heart_rate_service.dart';
import 'ble/polar_heart_rate_service.dart';
import 'camera/camera_service.dart';
import 'camera/high_speed_channel.dart';
import 'camera/mock_camera_service.dart';
import 'camera/real_camera_service.dart';
import 'storage/account_service.dart';
import 'storage/camera_settings_service.dart';
import 'storage/ergocycle_service.dart';
import 'storage/local_account_service.dart';
import 'storage/local_results_service.dart';
import 'storage/local_store.dart';
import 'storage/mock_account_service.dart';
import 'storage/mock_results_service.dart';
import 'storage/results_service.dart';
import 'test/auto_test_service.dart';
import 'test/mock_test_service.dart';
import 'test/real_test_service.dart';
import 'test/test_data_service.dart';

/// Regroupe les services de l'app. C'est le seul endroit où l'on choisit
/// entre les versions simulées et réelles.
class ServiceRegistry {
  const ServiceRegistry({
    required this.heartRate,
    required this.camera,
    required this.testData,
    required this.results,
    required this.account,
    required this.ergocycle,
    required this.cameraSettings,
    this.cameraChannel,
  });

  /// Tout simulé, en mémoire. [live] à faux coupe les minuteries (tests
  /// automatisés). [account] : état du compte au lancement.
  /// [cameraChannel] : fausse caméra 240 i/s, pour tester les écrans qui filment.
  factory ServiceRegistry.mock({
    bool live = true,
    AccountStatus account = AccountStatus.loggedIn,
    HighSpeedCameraChannel? cameraChannel,
  }) {
    return ServiceRegistry(
      heartRate: MockHeartRateService(live: live),
      camera: MockCameraService(),
      testData: MockTestService(),
      results: MockResultsService(),
      account: MockAccountService(initial: account),
      ergocycle: MemoryErgocycleService(),
      cameraSettings: MemoryCameraSettingsService(),
      cameraChannel: cameraChannel,
    );
  }

  /// Ce qu'utilise l'app : compte, historique et réglages enregistrés sur le
  /// téléphone ; vraie caméra et vraie ceinture Bluetooth sur Android et iPhone.
  ///
  /// Sans ceinture sous la main (émulateur) :
  /// `flutter run --dart-define=CEINTURE_SIMULEE=true`.
  factory ServiceRegistry.forDevice() {
    final store = LocalStore.appDocuments();
    const simulatedBelt = bool.fromEnvironment('CEINTURE_SIMULEE');
    final isPhone = Platform.isAndroid || Platform.isIOS;
    final HeartRateService heartRate =
        isPhone && !simulatedBelt ? PolarHeartRateService(store: store) : MockHeartRateService();
    final ergocycle = LocalErgocycleService(store);
    final cameraSettings = LocalCameraSettingsService(store);
    final CameraService camera;
    final TestDataService testData;
    if (isPhone) {
      camera = RealCameraService();
      testData = AutoTestService(
        real: RealTestService(
          heartRate: heartRate,
          ergocycle: ergocycle.parameters,
          cameraSettings: cameraSettings.settings,
        ),
        simulated: MockTestService(),
        cameraReady: () {
          final c = camera.state.value;
          return c.highSpeed && c.status == CameraStatus.ready;
        },
      );
    } else {
      camera = MockCameraService();
      testData = MockTestService();
    }
    return ServiceRegistry(
      heartRate: heartRate,
      camera: camera,
      testData: testData,
      results: LocalResultsService(store),
      account: LocalAccountService(store),
      ergocycle: ergocycle,
      cameraSettings: cameraSettings,
      cameraChannel: isPhone ? HighSpeedCameraChannel() : null,
    );
  }

  final HeartRateService heartRate;
  final CameraService camera;
  final TestDataService testData;
  final ResultsService results;
  final AccountService account;
  final ErgocycleService ergocycle;

  /// Derniers réglages de la caméra (exposition, mise au point).
  final CameraSettingsService cameraSettings;

  /// Accès direct à la caméra 240 i/s pour l'aperçu en direct ; null sans
  /// vraie caméra (émulateur, ordinateur, tests).
  final HighSpeedCameraChannel? cameraChannel;

  /// Relit ce qui est enregistré sur le téléphone (compte, réglages).
  Future<void> load() async {
    await Future.wait([account.load(), ergocycle.load(), cameraSettings.load()]);
  }

  void dispose() {
    heartRate.dispose();
    camera.dispose();
    testData.dispose();
    account.dispose();
    ergocycle.dispose();
    cameraSettings.dispose();
  }
}

/// Rend les services accessibles à tous les écrans :
/// `AppServices.of(context).heartRate`.
class AppServices extends InheritedWidget {
  const AppServices({super.key, required this.registry, required super.child});

  final ServiceRegistry registry;

  static ServiceRegistry of(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppServices>();
    assert(scope != null, 'AppServices introuvable dans l\'arbre de widgets');
    return scope!.registry;
  }

  @override
  bool updateShouldNotify(AppServices oldWidget) => registry != oldWidget.registry;
}
