import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:safit/core/theme/app_theme.dart';
import 'package:safit/models/camera_monitor.dart';
import 'package:safit/ui/screens/test_runner/test_camera_card.dart';

const _monitor = CameraMonitor(
  textureId: 1,
  previewWidth: 720,
  previewHeight: 1280,
  roi: Rect.fromLTWH(0.2, 0.4, 0.6, 0.15),
  signal: SignalQuality.good,
  contrast: 0.62,
  fps: 239.6,
  lostFramesPercent: 0.4,
  exposureMs: 2,
  iso: 400,
  torchOn: true,
);

Future<void> _show(WidgetTester tester, CameraMonitor monitor, {bool editable = false}) =>
    tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: TestCameraCard(
              monitor: monitor,
              editable: editable,
              onRoiChanged: editable ? (_) {} : null,
            ),
          ),
        ),
      ),
    );

void main() {
  testWidgets('Pendant l\'effort : signal, images/s, flash et détails repliés', (tester) async {
    await _show(tester, _monitor);
    expect(find.text('Signal bon'), findsOneWidget);
    expect(find.text('240 images/s'), findsOneWidget);
    expect(find.text('Flash allumé'), findsOneWidget);
    expect(find.text('ISO'), findsNothing);

    await tester.tap(find.text('Détails caméra'));
    await tester.pumpAndSettle();
    expect(find.text('ISO'), findsOneWidget);
    expect(find.text('400'), findsOneWidget);
    expect(find.text('2.00 ms'), findsOneWidget);
  });

  testWidgets('Les quatre états du signal ont chacun leur libellé', (tester) async {
    const labels = {
      SignalQuality.waiting: 'En attente du volant',
      SignalQuality.good: 'Signal bon',
      SignalQuality.weak: 'Signal faible',
      SignalQuality.lost: 'Signal perdu',
    };
    for (final MapEntry(key: signal, value: label) in labels.entries) {
      await _show(tester, _monitor.copyWith(signal: signal));
      expect(find.text(label), findsOneWidget);
      expect(find.text(signalAdvice(signal)), findsOneWidget);
    }
  });
}
