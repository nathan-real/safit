import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:safit/models/camera_settings.dart';
import 'package:safit/services/camera/high_speed_channel.dart';
import 'package:safit/services/storage/camera_settings_service.dart';
import 'package:safit/ui/screens/expert/camera_lab_controller.dart';

class _FakeChannel implements HighSpeedCameraChannel {
  bool torch = true;
  bool exposureLocked = false;
  bool focusLocked = false;
  int compensation = 0;
  int stops = 0;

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
    'aeCompensationMin': -12,
    'aeCompensationMax': 12,
    'aeCompensationStep': 0.1666,
  });

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> setTorch(bool on) async => torch = on;

  @override
  Future<void> setExposureLocked(bool locked) async => exposureLocked = locked;

  @override
  Future<void> setFocusLocked(bool locked) async => focusLocked = locked;

  @override
  Future<void> setExposureCompensation(int steps) async => compensation = steps;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('Reprend les derniers réglages et bloque 1 s après le démarrage', () {
    fakeAsync((async) {
      final channel = _FakeChannel();
      final settings = MemoryCameraSettingsService(
        const CameraSettings(lockExposure: true, lockFocus: false, exposureCompensation: -3),
      );
      final lab = CameraLabController(channel, settings: settings);
      expect(lab.exposureLocked, isTrue);
      expect(lab.focusLocked, isFalse);
      expect(lab.exposureCompensation, -3);

      lab.start();
      async.flushMicrotasks();
      expect(lab.torchOn, isTrue);
      expect(channel.compensation, -3);
      // La caméra règle d'abord la lumière…
      expect(channel.exposureLocked, isFalse);
      async.elapse(CameraLabController.settle);
      // … puis l'exposition est figée ; la mise au point reste automatique.
      expect(channel.exposureLocked, isTrue);
      expect(channel.focusLocked, isFalse);

      lab.stop();
      async.flushMicrotasks();
      lab.dispose();
      settings.dispose();
    });
  });

  test('Chaque changement est enregistré pour les prochains tests', () async {
    final channel = _FakeChannel();
    final settings = MemoryCameraSettingsService();
    final lab = CameraLabController(channel, settings: settings);
    await lab.start();

    lab.setFocusLocked(false);
    lab.setExposureCompensation(4);
    lab.setExposureLocked(false);
    expect(settings.settings.value.lockFocus, isFalse);
    expect(settings.settings.value.exposureCompensation, 4);
    expect(settings.settings.value.lockExposure, isFalse);
    expect(channel.compensation, 4);

    // Un nouvel écran (prochain test) repart de ces réglages.
    final next = CameraLabController(channel, settings: settings);
    expect(next.focusLocked, isFalse);
    expect(next.exposureCompensation, 4);
    await lab.stop();
    lab.dispose();
    next.dispose();
    settings.dispose();
  });

  test('Flash : relâche l\'exposition le temps de s\'adapter, puis la rebloque', () {
    fakeAsync((async) {
      final channel = _FakeChannel();
      final settings = MemoryCameraSettingsService();
      final lab = CameraLabController(channel, settings: settings);
      lab.start();
      async.elapse(CameraLabController.settle);
      expect(lab.session!.hasTorch, isTrue);
      expect(channel.exposureLocked, isTrue);

      lab.setTorch(false);
      expect(channel.torch, isFalse);
      expect(lab.torchOn, isFalse);
      expect(channel.exposureLocked, isFalse);
      // Le choix « bloquer » ne change pas.
      expect(lab.exposureLocked, isTrue);
      expect(settings.settings.value.lockExposure, isTrue);
      async.elapse(CameraLabController.settle);
      expect(channel.exposureLocked, isTrue);

      lab.stop();
      async.flushMicrotasks();
      lab.dispose();
      settings.dispose();
    });
  });

  test('Écran quitté pendant l\'ouverture : la caméra ne reste pas allumée', () async {
    final channel = _FakeChannel();
    final lab = CameraLabController(channel);
    final starting = lab.start();
    lab.dispose();
    await starting;
    expect(channel.stops, 1);
    expect(lab.session, isNull);
  });
}
