import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// Rectangle de la zone de détection, posé sur l'aperçu caméra.
/// On le déplace en le faisant glisser, on le redimensionne par la poignée
/// en bas à droite. [roi] est en coordonnées 0..1 de l'aperçu.
class RoiOverlay extends StatefulWidget {
  const RoiOverlay({super.key, required this.roi, required this.onChanged, this.zoom = 1});

  final Rect roi;
  final ValueChanged<Rect> onChanged;

  /// Agrandissement appliqué à l'aperçu (et au rectangle) par l'écran : le cadre
  /// et la poignée sont réduits d'autant, pour garder leur taille à l'écran.
  final double zoom;

  @override
  State<RoiOverlay> createState() => _RoiOverlayState();
}

class _RoiOverlayState extends State<RoiOverlay> {
  static const _minSize = 0.05;
  static const _handle = 36.0;

  /// Position courante, mise à jour à chaque mouvement du doigt : plusieurs
  /// mouvements peuvent arriver avant que l'écran ne se redessine.
  late Rect _roi = widget.roi;

  @override
  void didUpdateWidget(RoiOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _roi = widget.roi;
  }

  void _update(Rect value) {
    _roi = value;
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final rect = Rect.fromLTWH(_roi.left * w, _roi.top * h, _roi.width * w, _roi.height * h);
        final handle = _handle / widget.zoom;

        void move(Offset delta) {
          final left = (_roi.left + delta.dx / w).clamp(0.0, 1 - _roi.width);
          final top = (_roi.top + delta.dy / h).clamp(0.0, 1 - _roi.height);
          _update(Rect.fromLTWH(left, top, _roi.width, _roi.height));
        }

        void resize(Offset delta) {
          final width = (_roi.width + delta.dx / w).clamp(_minSize, 1 - _roi.left);
          final height = (_roi.height + delta.dy / h).clamp(_minSize, 1 - _roi.top);
          _update(Rect.fromLTWH(_roi.left, _roi.top, width, height));
        }

        return Stack(
          children: [
            Positioned.fromRect(
              rect: rect,
              child: _Draggable(
                onDrag: move,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.12),
                    border: Border.all(color: AppColors.accent, width: 2 / widget.zoom),
                  ),
                ),
              ),
            ),
            Positioned(
              left: rect.right - handle / 2,
              top: rect.bottom - handle / 2,
              width: handle,
              height: handle,
              child: _Draggable(
                onDrag: resize,
                child: Center(
                  child: Container(
                    width: 18 / widget.zoom,
                    height: 18 / widget.zoom,
                    decoration: const BoxDecoration(
                      color: AppColors.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Zone qui « capture » le doigt dès qu'il la touche : la page ne défile pas
/// pendant qu'on déplace le rectangle (sinon la liste gagne le geste vertical).
class _Draggable extends StatelessWidget {
  const _Draggable({required this.onDrag, required this.child});

  final ValueChanged<Offset> onDrag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      gestures: {
        EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
          EagerGestureRecognizer.new,
          (_) {},
        ),
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        // localDelta : déplacement dans le repère de l'aperçu, même agrandi.
        onPointerMove: (e) => onDrag(e.localDelta),
        child: child,
      ),
    );
  }
}
