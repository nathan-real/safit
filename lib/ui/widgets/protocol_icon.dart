import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../models/test_protocol.dart';

/// Apparence de chaque protocole (gardée côté interface, pas dans le modèle).
extension TestProtocolIcon on TestProtocol {
  IconData get icon => switch (this) {
    TestProtocol.subMaximal => Icons.monitor_heart_outlined,
    TestProtocol.incremental => Icons.stairs_outlined,
    TestProtocol.forceVelocity => Icons.bolt_rounded,
    TestProtocol.frictionCalibration => Icons.tune_rounded,
  };

  /// Couleur propre au test : icône, étiquette, reflet de la carte.
  Color get color => switch (this) {
    TestProtocol.subMaximal => AppColors.heartRate,
    TestProtocol.incremental => AppColors.info,
    TestProtocol.forceVelocity => AppColors.accent,
    TestProtocol.frictionCalibration => AppColors.brandTeal,
  };

  /// Résumé en une ligne pour la liste des tests.
  String get tagline => switch (this) {
    TestProtocol.subMaximal => '2 paliers · estime l\'aptitude aérobie (VO2max)',
    TestProtocol.incremental => 'Paliers de 40 à 80 tr/min, un bip à chaque palier',
    TestProtocol.forceVelocity => 'Sprint départ arrêté, effort maximal',
    TestProtocol.frictionCalibration => 'Lancez le volant puis laissez-le ralentir seul',
  };

  /// Durée courte pour l'étiquette.
  String get shortDuration => switch (this) {
    TestProtocol.subMaximal => '2 × 5 min',
    TestProtocol.incremental => '≈ 9 min',
    TestProtocol.forceVelocity => '6 – 8 s',
    TestProtocol.frictionCalibration => '< 1 min',
  };

  /// Ce qui distingue le test, en deux mots.
  String get tag => switch (this) {
    TestProtocol.subMaximal => 'Cœur requis',
    TestProtocol.incremental => 'Cadence guidée',
    TestProtocol.forceVelocity => 'Départ auto',
    TestProtocol.frictionCalibration => 'Étalonnage',
  };
}
