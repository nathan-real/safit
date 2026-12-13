import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/camera_settings.dart';
import 'local_store.dart';

/// Derniers réglages de la caméra, repris à chaque test.
abstract interface class CameraSettingsService {
  ValueListenable<CameraSettings> get settings;

  Future<void> load();
  Future<void> save(CameraSettings settings);
  void dispose();
}

/// Réglages gardés en mémoire seulement (tests automatisés).
class MemoryCameraSettingsService implements CameraSettingsService {
  MemoryCameraSettingsService([CameraSettings initial = const CameraSettings()])
    : _settings = ValueNotifier(initial);

  final ValueNotifier<CameraSettings> _settings;

  @override
  ValueListenable<CameraSettings> get settings => _settings;

  @override
  Future<void> load() async {}

  @override
  Future<void> save(CameraSettings settings) async => _settings.value = settings;

  @override
  void dispose() => _settings.dispose();
}

/// Réglages enregistrés sur le téléphone.
class LocalCameraSettingsService implements CameraSettingsService {
  LocalCameraSettingsService(this._store);

  static const _file = 'camera_settings';

  final LocalStore _store;
  final _settings = ValueNotifier(const CameraSettings());

  /// Une écriture à la fois : le curseur d'exposition en déclenche beaucoup.
  Future<void> _writing = Future.value();

  @override
  ValueListenable<CameraSettings> get settings => _settings;

  @override
  Future<void> load() async {
    final json = await _store.read(_file);
    if (json is Map<String, Object?>) _settings.value = CameraSettings.fromJson(json);
  }

  @override
  Future<void> save(CameraSettings settings) {
    _settings.value = settings;
    return _writing = _writing.then((_) => _store.write(_file, _settings.value.toJson()));
  }

  @override
  void dispose() => _settings.dispose();
}
