import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:safit/domain/signal_processing/mark_detector.dart';

/// Rejoue de vrais enregistrements du disque (4 secteurs noirs + 4 blancs,
/// exposition et mise au point bloquées), filmés le 09/12/2026 sur
/// l'ergocycle. Voir docs/camera/2026-12-09-essais-disque.md.
///
/// Si une modification du détecteur fait échouer ce test, elle dégrade la
/// mesure sur de vraies images : à vérifier avant de la garder.
void main() {
  test('16h55 : un seul secteur manqué, rattrapé', () {
    final r = _Replay('test/fixtures/disque_2026-12-09_16h55.csv');
    expect(r.marks, inInclusiveRange(320, 328));
    expect(r.addedMarks, 1);
    expect(r.maxFlywheelRpm, closeTo(464, 10));
    expect(r.worstLagMs, lessThan(20));
    expect(r.irregularTurnsRatio, lessThan(0.04));
  });

  test('18h00 : aucun secteur manqué, tours réguliers', () {
    final r = _Replay('test/fixtures/disque_2026-12-09_18h00.csv');
    expect(r.marks, inInclusiveRange(349, 357));
    expect(r.addedMarks, 0);
    expect(r.maxFlywheelRpm, closeTo(345, 10));
    expect(r.worstLagMs, lessThan(60));
    expect(r.irregularTurnsRatio, lessThan(0.04));
  });

  test('Volant arrêté au début et à la fin : aucun trait inventé', () {
    for (final path in [
      'test/fixtures/disque_2026-12-09_16h55.csv',
      'test/fixtures/disque_2026-12-09_18h00.csv',
    ]) {
      final r = _Replay(path);
      // Le premier trait arrive bien après le début (volant immobile au départ)
      // et aucun écart entre traits n'est absurdement court (< 1 image).
      expect(r.shortestIntervalMs, greaterThan(4), reason: path);
    }
  });
}

/// Traits par tour du disque utilisé ce jour-là.
const _marksPerTurn = 4;

class _Replay {
  _Replay(String path) {
    final detector = MarkDetector();
    for (final line in File(path).readAsLinesSync()) {
      if (line.startsWith('#') || line.startsWith('timestamp') || line.isEmpty) continue;
      final p = line.split(',');
      final t = int.parse(p[0]);
      if (detector.add(t, double.parse(p[1]))) {
        worstLagMs = max(worstLagMs, (t - detector.marks.last).abs() / 1e6);
      }
    }
    final m = detector.marks;
    marks = m.length;
    addedMarks = detector.addedMarks;

    final rpm = [for (var i = _marksPerTurn; i < m.length; i++) 60e9 / (m[i] - m[i - _marksPerTurn])];
    maxFlywheelRpm = rpm.reduce(max);
    var irregular = 0;
    for (var i = 1; i < rpm.length; i++) {
      if ((rpm[i] - rpm[i - 1]).abs() / rpm[i - 1] > 0.08) irregular++;
    }
    irregularTurnsRatio = irregular / rpm.length;
    shortestIntervalMs = [for (var i = 1; i < m.length; i++) (m[i] - m[i - 1]) / 1e6].reduce(min);
  }

  late final int marks;
  late final int addedMarks;

  /// Vitesse max du volant, calculée sur un tour complet (tr/min).
  late final double maxFlywheelRpm;

  /// Part des tours dont la vitesse diffère de plus de 8 % du tour précédent.
  late final double irregularTurnsRatio;

  /// Plus grand écart entre l'instant d'un trait et l'image qui l'a détecté.
  double worstLagMs = 0;

  late final double shortestIntervalMs;
}
