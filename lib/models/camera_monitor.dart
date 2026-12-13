import 'dart:ui';

/// Qualité du signal des traits, vue par le détecteur.
enum SignalQuality {
  /// Pas encore de trait : le volant ne tourne pas.
  waiting,

  /// Traits nets : contraste franc entre secteurs noirs et blancs.
  good,

  /// Traits détectés mais peu contrastés : la zone est mal placée ou la
  /// lumière insuffisante. Les mesures risquent d'être fausses.
  weak,

  /// Plus de traits alors que le volant devrait tourner : le téléphone a
  /// sans doute bougé.
  lost,
}

/// Ce que la caméra voit pendant un vrai test : de quoi afficher l'aperçu,
/// la zone de détection et l'état de la mesure.
class CameraMonitor {
  const CameraMonitor({
    required this.textureId,
    required this.previewWidth,
    required this.previewHeight,
    required this.roi,
    this.signal = SignalQuality.waiting,
    this.contrast = 0,
    this.fps = 0,
    this.lostFramesPercent = 0,
    this.exposureMs,
    this.iso,
    this.torchOn = false,
  });

  /// Texture Flutter de l'aperçu.
  final int textureId;
  final int previewWidth;
  final int previewHeight;

  /// Zone de détection, en coordonnées 0..1 de l'aperçu.
  final Rect roi;

  final SignalQuality signal;

  /// Écart de luminosité entre secteurs noirs et blancs (0..1).
  final double contrast;

  /// Images réellement reçues par seconde.
  final double fps;

  /// Part des images perdues depuis le début du test (%).
  final double lostFramesPercent;

  /// Temps de pose (ms) et sensibilité ISO choisis par la caméra.
  final double? exposureMs;
  final int? iso;

  final bool torchOn;

  double get previewAspectRatio => previewWidth / previewHeight;

  CameraMonitor copyWith({
    Rect? roi,
    SignalQuality? signal,
    double? contrast,
    double? fps,
    double? lostFramesPercent,
    double? exposureMs,
    int? iso,
  }) => CameraMonitor(
    textureId: textureId,
    previewWidth: previewWidth,
    previewHeight: previewHeight,
    roi: roi ?? this.roi,
    signal: signal ?? this.signal,
    contrast: contrast ?? this.contrast,
    fps: fps ?? this.fps,
    lostFramesPercent: lostFramesPercent ?? this.lostFramesPercent,
    exposureMs: exposureMs ?? this.exposureMs,
    iso: iso ?? this.iso,
    torchOn: torchOn,
  );
}
