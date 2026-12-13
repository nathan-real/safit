import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:safit/app.dart';
import 'package:safit/models/camera_settings.dart';
import 'package:safit/models/test_protocol.dart';
import 'package:safit/services/app_services.dart';
import 'package:safit/services/camera/high_speed_channel.dart';

/// Fausse caméra 240 i/s pour l'aperçu en direct de l'étape « Caméra ».
class _FakeChannel implements HighSpeedCameraChannel {
  bool torch = false;
  bool focusLocked = false;
  int stops = 0;
  Rect? savedRoi;

  @override
  Stream<SampleBatch> get samples => const Stream.empty();

  @override
  Future<Rect?> loadRoi() async => savedRoi;

  @override
  Future<void> saveRoi(Rect roi) async => savedRoi = roi;

  @override
  Future<void> setRoi(Rect roi) async {}

  @override
  Future<HighSpeedSession> start(Rect roi) async => HighSpeedSession.fromMap({
        'textureId': 1,
        'previewWidth': 720,
        'previewHeight': 1280,
        'captureWidth': 1280,
        'captureHeight': 720,
        'fps': 240,
        'highSpeed': true,
        'cameraId': '0',
        'sensorOrientation': 90,
        'highSpeedOptions': <String>[],
        'hasTorch': true,
        'torchOn': torch,
      });

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> setTorch(bool on) async => torch = on;

  @override
  Future<void> setExposureLocked(bool locked) async {}

  @override
  Future<void> setFocusLocked(bool locked) async => focusLocked = locked;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late ServiceRegistry services;

  setUp(() => services = ServiceRegistry.mock(live: false));
  tearDown(() => services.dispose());

  Future<void> openFlow(WidgetTester tester, TestProtocol protocol) async {
    await tester.pumpWidget(SafitApp(services: services));
    await tester.tap(find.text('Tests'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text(protocol.title), 100);
    // Ramène la carte au milieu : sinon la barre flottante du bas peut la cacher.
    await Scrollable.ensureVisible(tester.element(find.text(protocol.title)), alignment: 0.4);
    await tester.pumpAndSettle();
    await tester.tap(find.text(protocol.title));
    await tester.pumpAndSettle();
  }

  Future<void> tapContinue(WidgetTester tester) async {
    await tester.tap(find.text('Continuer'));
    await tester.pumpAndSettle();
  }

  testWidgets('Le parcours enchaîne les 5 étapes jusqu\'à « Tout est prêt »',
      (tester) async {
    await openFlow(tester, TestProtocol.incremental);

    expect(find.text('CE QUE L\'ON MESURE'), findsOneWidget);
    expect(find.text(TestProtocol.incremental.procedure.first), findsOneWidget);

    await tapContinue(tester);
    expect(find.text('Installez le matériel'), findsOneWidget);

    await tapContinue(tester);
    expect(find.text('Traits détectés'), findsOneWidget);

    await tapContinue(tester);
    expect(find.text('Fréquence cardiaque en direct'), findsOneWidget);

    await tapContinue(tester);
    expect(find.text('Tout est prêt !'), findsOneWidget);
    expect(find.text('Commencer le test'), findsOneWidget);
  });

  testWidgets('Le retour revient à l\'étape précédente', (tester) async {
    await openFlow(tester, TestProtocol.subMaximal);
    await tapContinue(tester);
    expect(find.text('Installez le matériel'), findsOneWidget);

    await tester.tap(find.byTooltip('Retour'));
    await tester.pumpAndSettle();
    expect(find.text('CE QUE L\'ON MESURE'), findsOneWidget);
  });

  testWidgets('Abandonner demande confirmation puis ferme le parcours',
      (tester) async {
    await openFlow(tester, TestProtocol.forceVelocity);

    await tester.tap(find.byTooltip('Abandonner'));
    await tester.pumpAndSettle();
    expect(find.text('Abandonner le test ?'), findsOneWidget);

    await tester.tap(find.text('Continuer la préparation'));
    await tester.pumpAndSettle();
    expect(find.text('CE QUE L\'ON MESURE'), findsOneWidget);

    await tester.tap(find.byTooltip('Abandonner'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Abandonner'));
    await tester.pumpAndSettle();
    expect(find.text('Choisir un test'), findsOneWidget);
  });

  testWidgets('Sans ceinture, on ne peut continuer que si le test le permet',
      (tester) async {
    await services.heartRate.disconnect();
    await openFlow(tester, TestProtocol.incremental);
    for (var i = 0; i < 3; i++) {
      await tapContinue(tester);
    }
    final button = tester.widget<FilledButton>(
      find.ancestor(of: find.text('Continuer'), matching: find.byWidgetPredicate((w) => w is FilledButton)),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('Le test force-vitesse peut se faire sans ceinture', (tester) async {
    await services.heartRate.disconnect();
    await openFlow(tester, TestProtocol.forceVelocity);
    for (var i = 0; i < 3; i++) {
      await tapContinue(tester);
    }
    await tester.tap(find.text('Continuer sans ceinture'));
    await tester.pumpAndSettle();
    expect(find.text('Tout est prêt !'), findsOneWidget);
  });

  testWidgets('Étape caméra : aperçu en direct et derniers réglages, modifiables sur place',
      (tester) async {
    final channel = _FakeChannel()..torch = true;
    final phone = ServiceRegistry.mock(live: false, cameraChannel: channel);
    await phone.cameraSettings.save(const CameraSettings(lockFocus: false));
    await tester.pumpWidget(SafitApp(services: phone));
    await tester.tap(find.text('Tests'));
    await tester.pumpAndSettle();
    final card = find.text(TestProtocol.forceVelocity.title);
    await Scrollable.ensureVisible(tester.element(card), alignment: 0.4);
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuer'));
    await tester.pumpAndSettle();

    expect(find.text('Caméra'), findsWidgets);
    expect(find.text('Réglages de la caméra'), findsOneWidget);
    // Première fois : la zone affichée est mémorisée pour le test.
    expect(channel.savedRoi, isNotNull);

    final page = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.byKey(const Key('cameraFocusLock')), 200, scrollable: page);
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('cameraExposureLock'))),
      alignment: 0.3,
    );
    await tester.pump();
    // Réglages repris de la dernière fois : flash allumé, mise au point libre.
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('cameraTorch'))).value, isTrue);
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('cameraFocusLock'))).value, isFalse);
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('cameraExposureLock'))).value, isTrue);

    // On corrige sur place : c'est gardé pour le test et les suivants.
    await tester.tap(find.byKey(const Key('cameraFocusLock')));
    await tester.pump();
    expect(phone.cameraSettings.settings.value.lockFocus, isTrue);
    await tester.tap(find.byKey(const Key('cameraTorch')));
    await tester.pump();
    expect(channel.torch, isFalse);

    // En continuant, la caméra s'éteint : le test la rallumera.
    await tester.tap(find.text('Continuer'));
    await tester.pumpAndSettle();
    expect(find.text('Connectez la ceinture'), findsOneWidget);
    expect(channel.stops, 1);

    await tester.pumpWidget(const SizedBox());
    phone.dispose();
  });

  testWidgets('Toucher une étape cochée de la barre y revient', (tester) async {
    await openFlow(tester, TestProtocol.forceVelocity);
    await tapContinue(tester);
    await tapContinue(tester);
    expect(find.text('Visez le volant'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.check_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('CE QUE L\'ON MESURE'), findsOneWidget);
  });
}
