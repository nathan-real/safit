import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Logo SAFiT : coureur en mouvement + nom en dégradé turquoise → vert citron.
/// [scale] agrandit tout le logo (1 = taille de l'en-tête d'accueil).
class SafitLogo extends StatelessWidget {
  const SafitLogo({super.key, this.scale = 1});

  final double scale;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'SAFiT, science du sport',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Runner(size: 40 * scale),
            SizedBox(width: 8 * scale),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Gradient(
                  child: Text(
                    'SAFIT',
                    style: TextStyle(
                      fontSize: 28 * scale,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1 * scale,
                      height: 1,
                      color: Colors.white,
                    ),
                  ),
                ),
                SizedBox(height: 3 * scale),
                Text(
                  'SCIENCE DU SPORT',
                  style: TextStyle(
                    fontSize: 9.5 * scale,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.4 * scale,
                    height: 1,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Coureur avec trois traits de vitesse derrière lui.
class _Runner extends StatelessWidget {
  const _Runner({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    Widget line(double top, double width) => Positioned(
      left: size * 0.02 + (size * 0.32 - width),
      top: top,
      child: Container(
        width: width,
        height: size * 0.055,
        decoration: BoxDecoration(
          color: AppColors.brandTeal.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(size),
        ),
      ),
    );

    return SizedBox(
      width: size * 1.15,
      height: size,
      child: Stack(
        children: [
          line(size * 0.36, size * 0.22),
          line(size * 0.50, size * 0.30),
          line(size * 0.64, size * 0.18),
          Positioned(
            right: 0,
            top: 0,
            child: _Gradient(
              child: Icon(Icons.directions_run_rounded, size: size, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

/// Peint son enfant avec le dégradé de la marque.
class _Gradient extends StatelessWidget {
  const _Gradient({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => AppColors.brandGradient.createShader(bounds),
      child: child,
    );
  }
}
