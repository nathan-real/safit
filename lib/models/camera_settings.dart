/// Réglages de la caméra choisis par l'utilisateur, repris à chaque test.
///
/// La zone de détection et le flash sont mémorisés par la partie native
/// (Android / iPhone) ; le nombre de traits fait partie de l'ergocycle.
class CameraSettings {
  const CameraSettings({
    this.lockExposure = true,
    this.lockFocus = true,
    this.exposureCompensation = 0,
  });

  factory CameraSettings.fromJson(Map<String, Object?> j) => CameraSettings(
    lockExposure: j['lockExposure'] as bool? ?? true,
    lockFocus: j['lockFocus'] as bool? ?? true,
    exposureCompensation: j['exposureCompensation'] as int? ?? 0,
  );

  /// Bloquer l'exposition une fois réglée (1 s après le démarrage de la caméra).
  final bool lockExposure;

  /// Bloquer la mise au point une fois réglée (1 s après le démarrage).
  final bool lockFocus;

  /// Correction d'exposition, en pas du téléphone (négatif = plus sombre).
  final int exposureCompensation;

  CameraSettings copyWith({bool? lockExposure, bool? lockFocus, int? exposureCompensation}) =>
      CameraSettings(
        lockExposure: lockExposure ?? this.lockExposure,
        lockFocus: lockFocus ?? this.lockFocus,
        exposureCompensation: exposureCompensation ?? this.exposureCompensation,
      );

  Map<String, Object?> toJson() => {
    'lockExposure': lockExposure,
    'lockFocus': lockFocus,
    'exposureCompensation': exposureCompensation,
  };
}
