import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:safit/domain/signal_processing/frame_stats.dart';
import 'package:safit/domain/signal_processing/mark_detector.dart';

const _frameNs = 1000000000 ~/ 240;

/// Signal simulé : volant clair (0.8), traits sombres (0.2), bruit ±0.03.
double _signal(double tSeconds, double marksPerSecond, Random random) {
  final phase = (tSeconds * marksPerSecond) % 1;
  final base = phase < 0.3 ? 0.2 : 0.8;
  return base + (random.nextDouble() - 0.5) * 0.06;
}

void main() {
  group('MarkDetector', () {
    test('compte les traits d\'un signal bruité à 240 images/s', () {
      final detector = MarkDetector();
      final random = Random(1);
      for (var i = 0; i < 240 * 3; i++) {
        detector.add(i * _frameNs, _signal(i / 240, 10, random));
      }
      // 10 traits/s pendant 3 s.
      expect(detector.marks.length, inInclusiveRange(29, 31));
      expect(detector.marksInLastSecond(240 * 3 * _frameNs), inInclusiveRange(9, 11));
    });

    test('ne voit rien sur un signal plat', () {
      final detector = MarkDetector();
      final random = Random(2);
      for (var i = 0; i < 240 * 2; i++) {
        detector.add(i * _frameNs, 0.6 + (random.nextDouble() - 0.5) * 0.02);
      }
      expect(detector.marks, isEmpty);
      expect(detector.threshold, isNull);
    });

    test('suit une décélération', () {
      final detector = MarkDetector();
      final random = Random(3);
      // La fréquence des traits passe de 20 à 5 par seconde en 4 s.
      var phase = 0.0;
      for (var i = 0; i < 240 * 4; i++) {
        final rate = 20 - 15 * (i / (240 * 4));
        phase += rate / 240;
        final base = (phase % 1) < 0.3 ? 0.2 : 0.8;
        detector.add(i * _frameNs, base + (random.nextDouble() - 0.5) * 0.06);
      }
      // Intégrale de la fréquence : (20 + 5) / 2 × 4 s = 50 traits.
      expect(detector.marks.length, inInclusiveRange(49, 51));
      // Pas d'image perdue : rien à compenser, même si le volant ralentit.
      expect(detector.addedMarks, 0);
    });
  });

  test('date les traits précisément malgré les images perdues', () {
    // Comme le CSV de Nathan : un trait toutes les 0,70 s, transitions
    // progressives (~40 ms), bruit, et 4 images perdues toutes les 12.
    const periodS = 0.70;
    final detector = MarkDetector();
    final random = Random(4);
    double luma(double t) {
      final phase = (t % periodS) / periodS;
      // 0.61 → 0.32 en descente linéaire sur 6 % de la période, plateau, remontée.
      if (phase < 0.06) return 0.61 - 0.29 * phase / 0.06;
      if (phase < 0.25) return 0.32;
      if (phase < 0.31) return 0.32 + 0.29 * (phase - 0.25) / 0.06;
      return 0.61;
    }

    for (var i = 0; i < 240 * 20; i++) {
      if (i % 12 >= 8) continue; // images perdues
      final t = i / 240;
      detector.add(i * _frameNs, luma(t) + (random.nextDouble() - 0.5) * 0.01);
    }

    // Le tout premier trait tombe pendant que le seuil se règle : on l'ignore.
    final intervals = detector.recentIntervals(1000).skip(1).toList();
    expect(intervals.length, greaterThan(20));
    for (final interval in intervals) {
      // Datation à l'image près : jusqu'à ±20 ms. Avec l'ajustement du front : ~1 ms.
      expect(interval / 1e6, closeTo(periodS * 1000, 1.5));
    }
  });

  test('date chaque trait entre les deux images qui encadrent le seuil', () {
    // Cas du test vidéo du 09/12 : un reflet très clair dans la fenêtre place le
    // haut du front au-dessus de tout le signal récent. L'ancienne droite était
    // alors ajustée sur toute la fenêtre et datait des traits à des secondes près.
    const periodS = 0.10;
    final detector = MarkDetector();
    final random = Random(5);
    final detections = <int>[];
    for (var i = 0; i < 240 * 3; i++) {
      if (i % 12 >= 8) continue; // images perdues, comme sur le téléphone
      final t = i / 240;
      var y = (t % periodS) / periodS < 0.5 ? 0.20 : 0.65; // secteurs noirs/blancs
      if (i == 30) y = 0.80; // reflet
      y += (random.nextDouble() - 0.5) * 0.01;
      if (detector.add(i * _frameNs, y)) detections.add(i * _frameNs);
    }

    expect(detector.marks.length, greaterThan(20));
    for (var k = 0; k < detector.marks.length; k++) {
      final mark = detector.marks[k];
      // Jamais après l'image qui l'a déclenché, au plus un trou (5 images) avant.
      expect(mark, lessThanOrEqualTo(detections[k]));
      expect(detections[k] - mark, lessThanOrEqualTo(5 * _frameNs));
    }
  });

  group('Traits manqués pendant un trou d\'images', () {
    // Disque à 4 secteurs noirs et 4 blancs, volant à ~460 tr/min : un trait
    // toutes les 34 ms, secteurs de 17 ms, plus courts qu'un trou de 21 ms.
    const intervalS = 0.034;

    double disc(double t, Random random) =>
        ((t % intervalS) / intervalS < 0.5 ? 0.2 : 0.8) + (random.nextDouble() - 0.5) * 0.02;

    /// 3 s filmées, 4 images perdues toutes les 37 (trous de 21 ms).
    MarkDetector run({required bool compensate}) {
      final detector = MarkDetector(compensateMissed: compensate);
      final random = Random(6);
      for (var i = 0; i < 240 * 3; i++) {
        if (i % 37 >= 33) continue;
        detector.add(i * _frameNs, disc(i / 240, random));
      }
      return detector;
    }

    test('sans compensation, des secteurs avalés par les trous manquent', () {
      final detector = run(compensate: false);
      final intervals = detector.recentIntervals(1000).skip(1);
      expect(intervals.where((i) => i > 1.6 * intervalS * 1e9), isNotEmpty);
    });

    test('ajoute le trait manqué au milieu d\'un écart double', () {
      final detector = run(compensate: true);
      expect(detector.addedMarks, greaterThan(0));
      // Il faut 3 écarts de référence avant de pouvoir repérer un écart double ;
      // le tout premier trait tombe aussi pendant que le seuil se règle.
      // (Un passage qui tombe dans un trou est daté moins finement : un écart
      // peut s'allonger de quelques ms, le suivant raccourcit d'autant.)
      final intervals = detector.recentIntervals(1000).skip(4).toList();
      for (final interval in intervals) {
        expect(interval / 1e6, inInclusiveRange(0.6 * intervalS * 1000, 1.6 * intervalS * 1000));
      }
      final mean = intervals.reduce((a, b) => a + b) / intervals.length;
      expect(mean / 1e6, closeTo(intervalS * 1000, 0.5));
    });

    test('n\'ajoute rien si le trou est trop court pour cacher un secteur', () {
      // Volant lent : un trait toutes les 200 ms, secteurs de 100 ms. Un
      // secteur noir manque vraiment sur le disque (repeint en blanc) : l'écart
      // double est réel, un trou de 21 ms n'a pas pu le cacher.
      final detector = MarkDetector();
      final random = Random(7);
      for (var i = 0; i < 240 * 3; i++) {
        if (i % 37 >= 33) continue;
        final t = i / 240;
        final sector = (t / 0.2).floor();
        final dark = (t % 0.2) / 0.2 < 0.5 && sector != 8;
        detector.add(i * _frameNs, (dark ? 0.2 : 0.8) + (random.nextDouble() - 0.5) * 0.02);
      }
      expect(detector.addedMarks, 0);
      expect(detector.recentIntervals(1000).where((i) => i > 0.35e9), hasLength(1));
    });
  });

  group('FrameStats', () {
    test('mesure la fréquence et compte les images perdues', () {
      final stats = FrameStats(nominalFps: 240);
      var t = 0;
      for (var i = 0; i < 480; i++) {
        // Un trou de 5 intervalles (4 images perdues) toutes les 100 images.
        t += (i % 100 == 99) ? 5 * _frameNs : _frameNs;
        stats.add(t);
      }
      expect(stats.droppedFrames, 4 * 4);
      expect(stats.maxGapMs, closeTo(20.8, 0.1));
      expect(stats.fps, closeTo(230, 5));
    });
  });
}
