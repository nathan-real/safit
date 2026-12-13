import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../models/test_protocol.dart';
import '../../widgets/protocol_icon.dart';
import '../../widgets/safit_header.dart';
import '../../widgets/safit_page.dart';
import '../../widgets/section_header.dart';
import '../test_runner/preparation_flow.dart';

class TestsScreen extends StatelessWidget {
  const TestsScreen({super.key});

  static const _efforts = [
    TestProtocol.subMaximal,
    TestProtocol.incremental,
    TestProtocol.forceVelocity,
  ];

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final efforts = [
      for (final p in TestProtocol.values)
        if (_efforts.contains(p)) p,
    ];
    final settings = [
      for (final p in TestProtocol.values)
        if (!_efforts.contains(p)) p,
    ];

    Widget cards(List<TestProtocol> protocols) => Column(
      children: [
        for (final protocol in protocols) ...[
          ProtocolCard(protocol: protocol, onTap: () => PreparationFlow.open(context, protocol)),
          const SizedBox(height: AppSpacing.md),
        ],
      ],
    );

    return SafitPage(
      header: const SafitHeader(title: 'Choisir un test'),
      children: [
        Text(
          'Posez le téléphone face au volant : la caméra mesure la cadence.',
          style: textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
        ),
        const SectionHeader(title: 'Tests d\'effort'),
        cards(efforts),
        if (settings.isNotEmpty) ...[
          const SectionHeader(title: 'Réglage de l\'ergocycle'),
          cards(settings),
        ],
      ],
    );
  }
}

/// Carte d'un test : icône colorée, nom, résumé et deux étiquettes.
class ProtocolCard extends StatelessWidget {
  const ProtocolCard({super.key, required this.protocol, required this.onTap});

  final TestProtocol protocol;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final color = protocol.color;
    final radius = BorderRadius.circular(AppRadius.lg + 4);

    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: AppColors.border),
          // Léger reflet de la couleur du test dans le coin de la carte.
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: const [0, 0.55],
            colors: [
              Color.alphaBlend(color.withValues(alpha: 0.07), AppColors.surface),
              AppColors.surface,
            ],
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          splashColor: color.withValues(alpha: 0.12),
          highlightColor: color.withValues(alpha: 0.06),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg + 2),
            child: Row(
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(color: color.withValues(alpha: 0.18)),
                  ),
                  child: Icon(protocol.icon, color: color, size: 28),
                ),
                const SizedBox(width: AppSpacing.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        protocol.title,
                        style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        protocol.tagline,
                        style: textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          _Chip(
                            icon: Icons.timer_outlined,
                            label: protocol.shortDuration,
                            color: AppColors.textPrimary,
                            background: AppColors.background,
                          ),
                          _Chip(
                            label: protocol.tag,
                            color: color,
                            background: color.withValues(alpha: 0.13),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                const Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.color, required this.background, this.icon});

  final String label;
  final Color color;
  final Color background;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color.withValues(alpha: 0.8)),
            const SizedBox(width: 4),
          ],
          Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
        ],
      ),
    );
  }
}
