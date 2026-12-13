import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';

/// Une étape dans la barre du haut de la préparation.
class PrepStepItem {
  const PrepStepItem({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

/// Barre d'étapes en verre : étapes faites cochées, étape en cours en bulle
/// avec son nom, étapes à venir en simple icône. Toucher une étape faite y
/// revient.
class PrepStepBar extends StatelessWidget {
  const PrepStepBar({super.key, required this.steps, required this.current, this.onStepTap});

  final List<PrepStepItem> steps;

  /// Étape en cours, à partir de 0.
  final int current;

  /// Appelé quand on touche une étape déjà faite.
  final ValueChanged<int>? onStepTap;

  static const _height = 64.0;
  static const _duration = Duration(milliseconds: 380);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Étape ${current + 1} sur ${steps.length} : ${steps[current].label}',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(_height / 2),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            height: _height,
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(_height / 2),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white.withValues(alpha: 0.07),
                  AppColors.surface.withValues(alpha: 0.6),
                ],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            ),
            child: Row(
              children: [
                for (var i = 0; i < steps.length; i++)
                  if (i == current)
                    _CurrentStep(item: steps[i])
                  else
                    Expanded(
                      child: i < current
                          ? _DoneStep(
                              label: steps[i].label,
                              onTap: onStepTap == null ? null : () => onStepTap!(i),
                            )
                          : _NextStep(item: steps[i]),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Étape en cours : bulle de verre avec l'icône et le nom.
class _CurrentStep extends StatelessWidget {
  const _CurrentStep({required this.item});

  final PrepStepItem item;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      key: ValueKey(item.label),
      tween: Tween(begin: 0.85, end: 1),
      duration: PrepStepBar._duration,
      curve: Curves.easeOutBack,
      builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
      child: Container(
        height: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg + 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(PrepStepBar._height),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: 0.14),
              AppColors.brandTeal.withValues(alpha: 0.18),
              Colors.white.withValues(alpha: 0.04),
            ],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
          boxShadow: [
            BoxShadow(
              color: AppColors.brandTeal.withValues(alpha: 0.18),
              blurRadius: 16,
              spreadRadius: -4,
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(item.icon, size: 20, color: AppColors.accent),
            const SizedBox(width: AppSpacing.sm),
            Text(
              item.label,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
}

/// Étape faite : pastille cochée.
class _DoneStep extends StatelessWidget {
  const _DoneStep({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: '$label, fait',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.accent.withValues(alpha: 0.16),
              border: Border.all(color: AppColors.accent.withValues(alpha: 0.12)),
            ),
            child: const Icon(Icons.check_rounded, size: 22, color: AppColors.accent),
          ),
        ),
      ),
    );
  }
}

/// Étape à venir : icône discrète.
class _NextStep extends StatelessWidget {
  const _NextStep({required this.item});

  final PrepStepItem item;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: item.label,
      excludeSemantics: true,
      child: Center(child: Icon(item.icon, size: 22, color: AppColors.textSecondary)),
    );
  }
}

/// Bouton rond en verre de l'en-tête (retour, abandon).
class GlassCircleButton extends StatelessWidget {
  const GlassCircleButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: Ink(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.06),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: Icon(icon, size: 22, color: AppColors.textPrimary),
          ),
        ),
      ),
    );
  }
}

/// Grand titre d'une étape, avec sa phrase d'explication.
class PrepStepTitle extends StatelessWidget {
  const PrepStepTitle({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(subtitle!, style: textTheme.bodyLarge?.copyWith(color: AppColors.textSecondary)),
          ],
        ],
      ),
    );
  }
}
