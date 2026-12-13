import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:safit/services/camera/high_speed_channel.dart';
import 'package:safit/ui/screens/expert/camera_lab_controller.dart';

class _FakeChannel implements HighSpeedCameraChannel {
  bool torch = true;
  bool exposureLocked = false;

  @override
  Stream<SampleBatch> get samples => const Stream.empty();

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
  Future<void> stop() async {}

  @override
  Future<void> setTorch(bool on) async => torch = on;

  @override
  Future<void> setExposureLocked(bool locked) async => exposureLocked = locked;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('Flash : reprend le réglage mémorisé, et le changer relâche l\'exposition', () async {
    final channel = _FakeChannel();
    final lab = CameraLabController(channel);
    await lab.start();
    expect(lab.session!.hasTorch, isTrue);
    expect(lab.torchOn, isTrue);

    lab.setExposureLocked(true);
    lab.setTorch(false);
    expect(channel.torch, isFalse);
    expect(lab.torchOn, isFalse);
    expect(lab.exposureLocked, isFalse);
    expect(channel.exposureLocked, isFalse);
    await lab.stop();
    lab.dispose();
  });
}
