import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:safit/app.dart';
import 'package:safit/models/test_protocol.dart';
import 'package:safit/models/test_result.dart';
import 'package:safit/services/app_services.dart';
import 'package:safit/ui/widgets/protocol_icon.dart';

void main() {
  late ServiceRegistry services;

  setUp(() => services = ServiceRegistry.mock(live: false));
  tearDown(() => services.dispose());

  testWidgets('La coque navigue entre les onglets et ouvre les réglages',
      (tester) async {
    await tester.pumpWidget(SafitApp(services: services));

    expect(find.text('Nouveau test'), findsOneWidget);

    await tester.tap(find.text('Tests'));
    await tester.pumpAndSettle();
    expect(find.text('Choisir un test'), findsOneWidget);

    await tester.tap(find.text('Résultats'));
    await tester.pumpAndSettle();
    expect(find.text('Tous'), findsOneWidget);

    await tester.tap(find.byTooltip('Réglages').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Mode expert'), findsOneWidget);

    await tester.tap(find.byTooltip('Retour'));
    await tester.pumpAndSettle();
    expect(find.text('Mode expert'), findsNothing);
  });

  testWidgets('« Nouveau test » mène à l\'onglet Tests', (tester) async {
    await tester.pumpWidget(SafitApp(services: services));

    await tester.tap(find.text('Nouveau test'));
    await tester.pumpAndSettle();
    expect(find.text('Choisir un test'), findsOneWidget);
  });

  testWidgets('L\'accueil affiche l\'état des capteurs simulés', (tester) async {
    await tester.pumpWidget(SafitApp(services: services));
    await tester.pumpAndSettle();

    expect(find.text('Bonjour Léa 👋'), findsOneWidget);
    expect(find.text('Connectée · 72 bpm'), findsOneWidget);
    expect(find.text('Prête · 240 fps'), findsOneWidget);
    expect(find.text('Test incrémental'), findsOneWidget);
  });

  testWidgets('Chaque test affiche son résumé, sa durée et son étiquette', (tester) async {
    await tester.pumpWidget(SafitApp(services: services));
    await tester.tap(find.text('Tests'));
    await tester.pumpAndSettle();

    for (final protocol in TestProtocol.values) {
      await tester.scrollUntilVisible(find.text(protocol.tag), 100);
      expect(find.text(protocol.tagline), findsOneWidget);
      expect(find.text(protocol.shortDuration), findsOneWidget);
    }

    final calibration = find.text(TestProtocol.frictionCalibration.title);
    await Scrollable.ensureVisible(tester.element(calibration), alignment: 0.4);
    await tester.pumpAndSettle();
    await tester.tap(calibration);
    await tester.pumpAndSettle();
    expect(find.text('CE QUE L\'ON MESURE'), findsOneWidget);
  });

  testWidgets('Les cartes capteurs ouvrent leurs écrans', (tester) async {
    await tester.pumpWidget(SafitApp(services: services));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Polar H10'));
    await tester.pumpAndSettle();
    expect(find.text('Bien porter la ceinture'), findsOneWidget);

    await tester.tap(find.byTooltip('Retour'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Caméra'));
    await tester.pumpAndSettle();
    expect(find.text('Réglage caméra'), findsOneWidget);
  });

  testWidgets('Un test enregistré apparaît aussitôt dans « Tests récents »', (tester) async {
    await tester.pumpWidget(SafitApp(services: services));
    await tester.pumpAndSettle();

    await services.results.save(TestResult(
      id: 'nouveau',
      protocol: TestProtocol.forceVelocity,
      date: DateTime.now(),
      duration: const Duration(seconds: 7),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Test force-vitesse'), findsOneWidget);
  });

  testWidgets('Un test récent ouvre son bilan', (tester) async {
    await tester.pumpWidget(SafitApp(services: services));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Test incrémental'));
    await tester.pumpAndSettle();
    expect(find.text('Bilan'), findsOneWidget);
    expect(find.text('Puissance moyenne'), findsOneWidget);
  });
}
