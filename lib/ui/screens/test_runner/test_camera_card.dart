import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../models/camera_monitor.dart';
import '../../widgets/safit_card.dart';
import '../expert/roi_overlay.dart';

/// Carte « Caméra » de l'écran du test : aperçu avec la zone de détection,
/// qualité du signal et, repliés, les réglages de la caméra.
///
/// [editable] : la zone se déplace au doigt (seulement avant le départ) ;
/// l'aperçu est alors grand. Pendant l'effort, il est petit et fixe.
class TestCameraCard extends StatelessWidget {
  const TestCameraCard({
    super.key,
    required this.monitor,
    this.editable = false,
    this.onRoiChanged,
  });

  final CameraMonitor monitor;
  final bool editable;
  final ValueChanged<Rect>? onRoiChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final header = Row(
      children: [
        const Icon(Icons.videocam_outlined, size: 18, color: AppColors.textSecondary),
        const SizedBox(width: AppSpacing.xs),
        Text('Caméra', style: textTheme.titleSmall),
        const Spacer(),
        SignalChip(monitor.signal),
      ],
    );

    return SafitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: AppSpacing.md),
          if (editable) ...[
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 340),
                child: _Preview(monitor: monitor, onRoiChanged: onRoiChanged),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Placez le rectangle sur le disque, étroit et en travers d\'une limite '
              'noir/blanc. Il ne bouge plus une fois la mesure lancée.',
              style: textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 96, child: _Preview(monitor: monitor)),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: _Summary(monitor)),
              ],
            ),
          _Details(monitor),
        ],
      ),
    );
  }
}

/// Aperçu caméra avec la zone de détection par-dessus.
class _Preview extends StatelessWidget {
  const _Preview({required this.monitor, this.onRoiChanged});

  final CameraMonitor monitor;
  final ValueChanged<Rect>? onRoiChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = onRoiChanged;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: AspectRatio(
        aspectRatio: monitor.previewAspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Texture(textureId: monitor.textureId),
            if (onChanged != null)
              RoiOverlay(roi: monitor.roi, onChanged: onChanged)
            else
              IgnorePointer(
                child: RoiOverlay(roi: monitor.roi, onChanged: (_) {}),
              ),
          ],
        ),
      ),
    );
  }
}

/// Les infos utiles pendant l'effort, à côté du petit aperçu.
class _Summary extends StatelessWidget {
  const _Summary(this.monitor);

  final CameraMonitor monitor;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final secondary = textTheme.bodySmall?.copyWith(color: AppColors.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(signalAdvice(monitor.signal), style: textTheme.bodyMedium),
        const SizedBox(height: AppSpacing.sm),
        Text('${monitor.fps.round()} images/s', style: secondary),
        Text('${_percent(monitor.lostFramesPercent)} d\'images perdues', style: secondary),
        if (monitor.torchOn) Text('Flash allumé', style: secondary),
      ],
    );
  }
}

/// Réglages de la caméra, repliés : utiles pour comprendre un signal faible.
class _Details extends StatelessWidget {
  const _Details(this.monitor);

  final CameraMonitor monitor;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final exposure = monitor.exposureMs;
    final rows = [
      ('Contraste des traits', '${(monitor.contrast * 100).round()} %'),
      ('Images par seconde', '${monitor.fps.round()}'),
      ('Images perdues', _percent(monitor.lostFramesPercent)),
      ('Temps de pose', exposure == null ? '—' : '${exposure.toStringAsFixed(2)} ms'),
      ('ISO', monitor.iso?.toString() ?? '—'),
      ('Flash', monitor.torchOn ? 'Allumé' : 'Éteint'),
    ];
    return Theme(
      // Pas de traits au-dessus et au-dessous de la partie dépliée.
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: const Key('cameraDetails'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: AppSpacing.xs),
        title: Text('Détails caméra', style: textTheme.bodyMedium),
        children: [
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(child: Text(label, style: textTheme.bodySmall)),
                  Text(
                    value,
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

String _percent(double value) => '${value.toStringAsFixed(1).replaceAll('.', ',')} %';

/// Pastille de couleur : état du signal des traits.
class SignalChip extends StatelessWidget {
  const SignalChip(this.signal, {super.key});

  final SignalQuality signal;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (signal) {
      SignalQuality.waiting => ('En attente du volant', AppColors.textSecondary),
      SignalQuality.good => ('Signal bon', AppColors.accent),
      SignalQuality.weak => ('Signal faible', AppColors.warning),
      SignalQuality.lost => ('Signal perdu', AppColors.danger),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 8, color: color),
          const SizedBox(width: 6),
          Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
        ],
      ),
    );
  }
}

/// Phrase courte qui dit quoi faire selon l'état du signal.
String signalAdvice(SignalQuality signal) => switch (signal) {
  SignalQuality.waiting => 'Les traits apparaîtront quand le volant tournera.',
  SignalQuality.good => 'Les traits sont bien détectés.',
  SignalQuality.weak => 'Traits peu nets : vérifiez la zone et la lumière.',
  SignalQuality.lost => 'Plus de traits : le téléphone a-t-il bougé ?',
};
