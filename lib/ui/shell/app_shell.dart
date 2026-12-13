import 'package:flutter/material.dart';

import '../screens/home/home_screen.dart';
import '../screens/profile/profile_screen.dart';
import '../screens/results/results_screen.dart';
import '../screens/tests/tests_screen.dart';
import 'glass_nav_bar.dart';

enum AppTab { home, tests, results, profile }

/// Coque de l'app : les 4 onglets + la barre de navigation du bas.
/// Les onglets sont gardés en vie (IndexedStack) pour conserver leur état.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  /// Permet à un écran de changer d'onglet (ex. « Nouveau test » → Tests).
  static AppShellState of(BuildContext context) =>
      context.findAncestorStateOfType<AppShellState>()!;

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> {
  AppTab _tab = AppTab.home;

  void goTo(AppTab tab) => setState(() => _tab = tab);

  @override
  Widget build(BuildContext context) {
    // Le bouton retour Android ramène d'abord à l'accueil avant de quitter.
    return PopScope(
      canPop: _tab == AppTab.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) goTo(AppTab.home);
      },
      child: Scaffold(
        body: IndexedStack(
          index: _tab.index,
          children: const [HomeScreen(), TestsScreen(), ResultsScreen(), ProfileScreen()],
        ),
        // Le contenu défile sous la barre, qui est en verre.
        extendBody: true,
        bottomNavigationBar: GlassNavBar(
          selectedIndex: _tab.index,
          onSelected: (i) => goTo(AppTab.values[i]),
          items: const [
            GlassNavItem(
              icon: Icons.home_outlined,
              selectedIcon: Icons.home_rounded,
              label: 'Accueil',
            ),
            GlassNavItem(
              icon: Icons.directions_bike_outlined,
              selectedIcon: Icons.directions_bike,
              label: 'Tests',
            ),
            GlassNavItem(
              icon: Icons.bar_chart_outlined,
              selectedIcon: Icons.bar_chart_rounded,
              label: 'Résultats',
            ),
            GlassNavItem(
              icon: Icons.person_outline,
              selectedIcon: Icons.person_rounded,
              label: 'Profil',
            ),
          ],
        ),
      ),
    );
  }
}
