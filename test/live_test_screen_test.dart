import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:safit/core/theme/app_theme.dart';
import 'package:safit/models/test_protocol.dart';
import 'package:safit/services/app_services.dart';
import 'package:safit/ui/screens/test_runner/live_test_screen.dart';

void main() {
  late ServiceRegistry services;

  setUp(() => services = ServiceRegistry.mock(live: false));
  tearDown(() => services.dispose());

  // Le test simulé envoie des valeurs toutes les 250 ms : on avance l'horloge
  // avec pump(durée) plutôt que pumpAndSettle, qui n'aurait jamais fini.
  Future<void> openLive(WidgetTester tester, TestProtocol protocol) async {
    // Ouvert par-dessus un écran de départ, comme dans l'app : « Arrêter »
    // peut alors revenir en arrière.
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      AppServices(
        registry: services,
        child: MaterialApp(
          theme: AppTheme.dark,
          navigatorKey: navigator,
          home: const Scaffold(body: Text('Départ')),
        ),
      ),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => LiveTestScreen(protocol: protocol)),
    );
    await tester.pump();
    await tester.pump();
  }

  /// Retire l'écran avant la fin du test (et donc avant de libérer les services).
  Future<void> close(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  testWidgets('Incrémental : attente, cible, palier, signal de fin puis décélération', (tester) async {
    await openLive(tester, TestProtocol.incremental);
    expect(find.text('Commencez à pédaler'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Cible 40 rpm'), findsOneWidget);
    expect(find.text('Palier 1/5'), findsOneWidget);
    expect(
      find.textContaining(RegExp('Bonne cadence|Trop vite|Trop lent')),
      findsOneWidget,
    );
    expect(find.text('bpm'), findsOneWidget);

    // Fin des 5 paliers : signal d'arrêt, puis décélération.
    await tester.pump(const Duration(minutes: 5));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Arrêtez de pédaler'), findsOneWidget);
    expect(find.text('Vitesse du volant'), findsOneWidget);

    await tester.pump(const Duration(seconds: 15));
    expect(find.text('Mesure terminée'), findsOneWidget);
    expect(find.text('Décélération mesurée'), findsOneWidget);
    // Pente simulée : -12 tr/min par seconde, au bruit près.
    expect(find.textContaining(RegExp(r'^-1[12]\.\d$')), findsOneWidget);
    expect(find.text('décélération linéaire'), findsOneWidget);

    // Le test est enregistré dans l'historique, et son bilan s'ouvre.
    final saved = await services.results.listResults();
    expect(saved.first.protocol, TestProtocol.incremental);
    expect(saved.first.stages, isNotEmpty);

    await tester.tap(find.text('Voir les résultats'));
    await tester.pumpAndSettle();
    expect(find.text('Bilan'), findsOneWidget);
    final page = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Par palier'), 200, scrollable: page);
    expect(find.text('Par palier'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('paramètres d\'ergocycle provisoires'),
      200,
      scrollable: page,
    );
    expect(find.textContaining('paramètres d\'ergocycle provisoires'), findsOneWidget);
    await close(tester);
  });

  testWidgets('Sous-maximal : essai 1, repos, essai 2, puis pente FC / puissance',
      (tester) async {
    Future<void> runBout() async {
      await tester.pump(const Duration(seconds: 3)); // départ automatique
      await tester.pump(const Duration(minutes: 5)); // fin de l'essai au signal
      await tester.pump(const Duration(seconds: 15)); // décélération
    }

    await openLive(tester, TestProtocol.subMaximal);
    expect(find.text('Sous-max · essai 1/2'), findsOneWidget);
    await runBout();

    expect(find.text('Essai 1 terminé'), findsOneWidget);
    expect(find.textContaining('Resserrez la courroie'), findsOneWidget);
    await tester.tap(find.text('Commencer l\'essai 2'));
    await tester.pump();
    expect(find.text('Sous-max · essai 2/2'), findsOneWidget);
    expect(find.text('Commencez à pédaler'), findsOneWidget);
    await runBout();

    final saved = (await services.results.listResults()).first;
    expect(saved.protocol, TestProtocol.subMaximal);
    expect(saved.bouts, hasLength(2));
    // Courroie plus serrée au 2e essai : plus de puissance, et un cœur plus rapide.
    expect(saved.bouts[1].avgPowerW!, greaterThan(saved.bouts[0].avgPowerW!));
    expect(saved.heartRatePowerSlope, greaterThan(0));

    await tester.tap(find.text('Voir les résultats'));
    await tester.pumpAndSettle();
    expect(find.text('Pente FC / puissance'), findsOneWidget);
    final page = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Par essai'), 200, scrollable: page);
    expect(find.text('Par essai'), findsOneWidget);
    await close(tester);
  });

  testWidgets('Force-vitesse : « Sprintez ! » puis arrêt automatique', (tester) async {
    await openLive(tester, TestProtocol.forceVelocity);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Sprintez !'), findsOneWidget);
    expect(find.text('Durée du sprint'), findsOneWidget);

    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Arrêtez de pédaler'), findsOneWidget);
    await close(tester);
  });

  testWidgets('Sous-maximal : le temps restant est affiché', (tester) async {
    await openLive(tester, TestProtocol.subMaximal);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Temps restant'), findsOneWidget);
    expect(find.text('04:59'), findsOneWidget);
    await close(tester);
  });

  testWidgets('Avant le départ, on peut annuler avec confirmation', (tester) async {
    await openLive(tester, TestProtocol.subMaximal);
    await tester.tap(find.text('Annuler'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Annuler le test ?'), findsOneWidget);

    await tester.tap(find.text('Continuer le test'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Commencez à pédaler'), findsOneWidget);
    await close(tester);
  });

  /// Laisse se fermer la fenêtre puis l'écran du test.
  Future<void> settleClose(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> tapStop(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Arrêter'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Arrêter le test ?'), findsOneWidget);
  }

  testWidgets('Arrêter sans enregistrer : le test s\'arrête vraiment, rien n\'est gardé',
      (tester) async {
    final before = (await services.results.listResults()).length;
    await openLive(tester, TestProtocol.incremental);
    await tester.pump(const Duration(seconds: 5));
    await tapStop(tester);
    await tester.tap(find.text('Arrêter sans enregistrer'));
    await settleClose(tester);

    expect(find.byType(LiveTestScreen), findsNothing);
    expect(services.testData.session.value, isNull);
    expect((await services.results.listResults()).length, before);
    // Plus rien ne tourne : le temps qui passe ne relance rien.
    await tester.pump(const Duration(seconds: 30));
    expect(services.testData.session.value, isNull);
    await close(tester);
  });

  testWidgets('Arrêter et enregistrer : le test est gardé, marqué « interrompu »',
      (tester) async {
    await openLive(tester, TestProtocol.incremental);
    await tester.pump(const Duration(seconds: 20));
    await tapStop(tester);
    await tester.tap(find.text('Arrêter et enregistrer'));
    await settleClose(tester);

    final saved = (await services.results.listResults()).first;
    expect(saved.protocol, TestProtocol.incremental);
    expect(saved.interrupted, isTrue);
    expect(saved.avgCadenceRpm, isNotNull);
    expect(find.text('Bilan'), findsOneWidget);
    expect(find.text('Interrompu'), findsOneWidget);
    expect(find.textContaining('Test interrompu avant la fin'), findsOneWidget);
    await close(tester);
  });

  testWidgets('Pendant la décélération aussi, on peut arrêter', (tester) async {
    await openLive(tester, TestProtocol.frictionCalibration);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Arrêtez de pédaler'), findsOneWidget);
    await tapStop(tester);
    await tester.tap(find.text('Arrêter sans enregistrer'));
    await settleClose(tester);
    expect(find.byType(LiveTestScreen), findsNothing);
    await close(tester);
  });

  testWidgets('Avant le départ, « Annuler » ne propose pas d\'enregistrer', (tester) async {
    await openLive(tester, TestProtocol.incremental);
    await tester.tap(find.text('Annuler'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Annuler le test ?'), findsOneWidget);
    expect(find.text('Arrêter et enregistrer'), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, 'Annuler'));
    await settleClose(tester);
    expect(find.byType(LiveTestScreen), findsNothing);
    await close(tester);
  });
}
