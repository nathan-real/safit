import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../models/camera_monitor.dart';
import '../../../models/camera_state.dart';
import '../../../models/test_protocol.dart';
import '../../../services/app_services.dart';
import '../../widgets/check_row.dart';
import '../../widgets/heart_rate_panel.dart';
import '../../widgets/protocol_icon.dart';
import '../../widgets/safit_button.dart';
import '../../widgets/safit_card.dart';
import '../../widgets/section_header.dart';
import '../../../services/camera/high_speed_channel.dart';
import '../expert/camera_lab_controller.dart';
import '../expert/camera_lab_screen.dart';
import '../expert/camera_settings_panel.dart';
import 'test_camera_card.dart';

// Contenu des étapes du parcours de préparation (voir PreparationFlow).

/// 1. Ce que fait le test et comment il se déroule.
class PresentationStep extends StatelessWidget {
  const PresentationStep({super.key, required this.protocol});

  final TestProtocol protocol;

  /// Effort demandé, en un mot.
  String get _intensity => switch (protocol) {
    TestProtocol.subMaximal => 'Modérée',
    TestProtocol.incremental => 'Progressive',
    TestProtocol.forceVelocity => 'Max',
    TestProtocol.frictionCalibration => 'Légère',
  };

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final color = protocol.color;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.lg + 2),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0.10)],
                ),
                border: Border.all(color: color.withValues(alpha: 0.35)),
              ),
              child: Icon(protocol.icon, color: color, size: 34),
            ),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    protocol.title,
                    style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    protocol.tagline,
                    style: textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(child: _InfoTile(label: 'Durée', value: protocol.shortDuration)),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _InfoTile(
                label: 'Intensité',
                value: _intensity,
                color: protocol == TestProtocol.forceVelocity ? AppColors.warning : null,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _InfoTile(
                label: 'Cœur',
                value: protocol.requiresHeartRate ? 'Requis' : 'Facultatif',
                color: protocol.requiresHeartRate ? AppColors.heartRate : AppColors.accent,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _LabeledCard(
          label: 'Ce que l\'on mesure',
          child: Text(
            protocol.objective,
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, height: 1.35),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        _LabeledCard(label: 'Déroulement', child: _Timeline(steps: protocol.procedure)),
      ],
    );
  }
}

/// Petite tuile « libellé + valeur » (durée, intensité…).
class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md + 2),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: textTheme.bodySmall),
          const SizedBox(height: AppSpacing.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: color ?? AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Carte avec un petit titre en capitales.
class _LabeledCard extends StatelessWidget {
  const _LabeledCard({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg + 2),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg + 2),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: AppColors.textSecondary,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          child,
        ],
      ),
    );
  }
}

/// Déroulement en frise : pastilles numérotées reliées par un trait.
class _Timeline extends StatelessWidget {
  const _Timeline({required this.steps});

  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == 0 ? AppColors.accent : AppColors.accent.withValues(alpha: 0.16),
                      ),
                      child: Text(
                        '${i + 1}',
                        style: textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: i == 0 ? AppColors.onAccent : AppColors.accent,
                        ),
                      ),
                    ),
                    if (i < steps.length - 1)
                      Expanded(
                        child: Container(
                          width: 2,
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          color: AppColors.accent.withValues(alpha: 0.25),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: 5,
                      bottom: i < steps.length - 1 ? AppSpacing.lg : 0,
                    ),
                    child: Text(steps[i], style: textTheme.bodyMedium),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 2. Installation du téléphone et de la ceinture : une liste à cocher.
class SetupStep extends StatefulWidget {
  const SetupStep({super.key, required this.protocol});

  final TestProtocol protocol;

  @override
  State<SetupStep> createState() => _SetupStepState();
}

class _SetupStepState extends State<SetupStep> {
  final _done = <int>{};

  @override
  Widget build(BuildContext context) {
    final items = [
      ('Téléphone sur son support', 'À plat, au-dessus du volant, caméra vers les traits'),
      ('Ceinture cardiaque', 'Électrodes humidifiées, sous les pectoraux'),
      if (widget.protocol != TestProtocol.frictionCalibration)
        ('Tension de la courroie', 'L\'effort doit rester confortable'),
      ('Sur le vélo', 'L\'écran du téléphone à portée de main'),
    ];
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg + 2),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 76, endIndent: AppSpacing.lg),
            _CheckItem(
              title: items[i].$1,
              subtitle: items[i].$2,
              checked: _done.contains(i),
              onTap: () => setState(() => _done.contains(i) ? _done.remove(i) : _done.add(i)),
            ),
          ],
        ],
      ),
    );
  }
}

class _CheckItem extends StatelessWidget {
  const _CheckItem({
    required this.title,
    required this.subtitle,
    required this.checked,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool checked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: checked ? AppColors.accent : Colors.transparent,
                border: Border.all(
                  color: checked ? AppColors.accent : AppColors.textMuted,
                  width: 2,
                ),
              ),
              child: checked
                  ? const Icon(Icons.check_rounded, color: AppColors.onAccent, size: 22)
                  : null,
            ),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 3. Caméra : sur un téléphone, aperçu en direct et réglages de la caméra,
/// repris de la dernière fois. Sinon (émulateur, tests), vérification simulée.
class CameraCheckStep extends StatelessWidget {
  const CameraCheckStep({super.key});

  @override
  Widget build(BuildContext context) {
    final services = AppServices.of(context);
    final channel = services.cameraChannel;
    if (channel == null) return const _SimulatedCameraCheck();
    return ValueListenableBuilder(
      valueListenable: services.camera.state,
      builder: (context, state, _) => state.status == CameraStatus.error
          ? const _SimulatedCameraCheck()
          : _LiveCameraStep(channel: channel),
    );
  }
}

/// Aperçu en direct : on vérifie que la caméra voit les traits, et on
/// corrige les réglages sur place si besoin. La caméra s'éteint en quittant
/// l'étape ; le test la rallume avec ces mêmes réglages.
class _LiveCameraStep extends StatefulWidget {
  const _LiveCameraStep({required this.channel});

  final HighSpeedCameraChannel channel;

  @override
  State<_LiveCameraStep> createState() => _LiveCameraStepState();
}

class _LiveCameraStepState extends State<_LiveCameraStep> {
  late final CameraLabController _lab;
  late final ServiceRegistry _services;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _services = AppServices.of(context);
    _lab = CameraLabController(widget.channel, settings: _services.cameraSettings)
      ..setMarkersPerTurn(_services.ergocycle.parameters.value.marksPerFlywheelTurn);
    _start();
  }

  Future<void> _start() async {
    await _lab.loadSavedRoi();
    if (!mounted) return;
    await _lab.start();
    if (!mounted || !_lab.isRunning) return;
    // Première fois : la zone affichée devient celle du test.
    if (!_lab.roiSaved) _lab.setRoi(_lab.roi);
    await _services.camera.refresh();
  }

  @override
  void dispose() {
    final camera = _services.camera;
    _lab.dispose();
    camera.refresh();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: _lab,
      builder: (context, _) {
        final session = _lab.session;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (session == null && _lab.error == null)
              const SafitCard(
                child: Row(
                  children: [
                    SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                    SizedBox(width: AppSpacing.md),
                    Text('Ouverture de la caméra…'),
                  ],
                ),
              )
            else if (session == null)
              _Notice(text: _lab.error!, actionLabel: 'Réessayer', onAction: _start)
            else ...[
              _PreviewCard(lab: _lab),
              const SizedBox(height: AppSpacing.md),
              _LiveChecks(lab: _lab),
              const SectionHeader(title: 'Réglages de la caméra'),
              Text(
                'Repris de la dernière fois. Chaque changement est gardé pour les prochains tests.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              CameraSettingsCard(lab: _lab),
              if (!session.highSpeed) ...[
                const SizedBox(height: AppSpacing.lg),
                const _Notice(
                  text: 'Ce téléphone ne permet pas le mode 240 images/s : '
                      'le test sera simulé.',
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

/// Aperçu dans une carte : images par seconde et traits vus, en direct.
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.lab});

  final CameraLabController lab;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final fps = lab.stats.fps.round();
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg + 6),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.surfaceRaised, AppColors.surface],
        ),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _DarkChip(
                dot: fps > 0 ? AppColors.accent : AppColors.textMuted,
                label: '$fps i/s',
                color: fps > 0 ? AppColors.accent : AppColors.textSecondary,
              ),
              const Spacer(),
              Text(
                '${lab.detector.marks.length}',
                style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: AppSpacing.xs),
              Text('traits détectés', style: textTheme.bodySmall),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          CameraPreviewEditor(lab: lab, height: 300),
        ],
      ),
    );
  }
}

class _DarkChip extends StatelessWidget {
  const _DarkChip({required this.label, required this.color, this.dot});

  final String label;
  final Color color;
  final Color? dot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.background.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null) ...[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// État d'une vérification : bon, à corriger, ou pas encore connu.
enum _Check { ok, warn, unknown }

/// Trois vérifications en direct (traits, netteté, lumière) et un conseil.
class _LiveChecks extends StatelessWidget {
  const _LiveChecks({required this.lab});

  final CameraLabController lab;

  _Check get _marks => switch (lab.signal) {
    SignalQuality.good => _Check.ok,
    SignalQuality.weak || SignalQuality.lost => _Check.warn,
    SignalQuality.waiting => _Check.unknown,
  };

  /// État de la mise au point donné par la caméra (inconnu sur certains téléphones).
  _Check get _focus => switch (lab.afState) {
    2 || 4 => _Check.ok,
    5 || 6 => _Check.warn,
    _ => _Check.unknown,
  };

  /// Luminosité moyenne de la zone sur la dernière seconde (0 = noir, 1 = blanc).
  double? get _brightness {
    if (lab.chart.isEmpty) return null;
    final recent = lab.chart.toList().reversed.take(240);
    return recent.fold<double>(0, (sum, s) => sum + s.$2) / recent.length;
  }

  _Check get _light {
    final b = _brightness;
    if (b == null) return _Check.unknown;
    return b < 0.12 || b > 0.92 ? _Check.warn : _Check.ok;
  }

  String _advice() {
    final b = _brightness;
    if (_light == _Check.warn && b! < 0.5) {
      return 'Un peu sombre : allumez le flash ou rapprochez une lampe pour une mesure plus fiable.';
    }
    if (_light == _Check.warn) {
      return 'Image trop claire : baissez l\'exposition ou éteignez le flash.';
    }
    if (_focus == _Check.warn) {
      return 'Image floue : relâchez « Bloquer la mise au point », attendez que ce soit net, '
          'puis rebloquez.';
    }
    if (_marks == _Check.ok) return 'Tout est bon : vous pouvez continuer.';
    return signalAdvice(lab.signal);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Expanded(child: _CheckPill(label: 'Traits', check: _marks)),
              Expanded(child: _CheckPill(label: 'Netteté', check: _focus)),
              Expanded(child: _CheckPill(label: 'Lumière', check: _light)),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(_advice(), style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
  }
}

class _CheckPill extends StatelessWidget {
  const _CheckPill({required this.label, required this.check});

  final String label;
  final _Check check;

  @override
  Widget build(BuildContext context) {
    final color = switch (check) {
      _Check.ok => AppColors.accent,
      _Check.warn => AppColors.warning,
      _Check.unknown => AppColors.textMuted,
    };
    final warn = check == _Check.warn;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: warn ? AppColors.warning.withValues(alpha: 0.14) : Colors.transparent,
        border: Border.all(
          color: warn ? AppColors.warning.withValues(alpha: 0.4) : Colors.transparent,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: warn ? AppColors.warning : AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Vérification sans aperçu (pas de vraie caméra) : l'ancienne vérification.
class _SimulatedCameraCheck extends StatelessWidget {
  const _SimulatedCameraCheck();

  Future<void> _openCameraSettings(BuildContext context) async {
    final camera = AppServices.of(context).camera;
    await CameraLabScreen.open(context);
    await camera.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final camera = AppServices.of(context).camera;

    return ValueListenableBuilder(
      valueListenable: camera.state,
      builder: (context, state, _) {
        final checking = state.status == CameraStatus.checking;
        // La caméra a fonctionné si elle est prête, ou si une vérification a pu
        // filmer (même sans trouver de trait : c'est alors la détection qui échoue).
        final usable = state.status == CameraStatus.ready ||
            state.status == CameraStatus.checking ||
            state.markersDetected != null;
        CheckState check(bool ok) =>
            checking ? CheckState.pending : (ok ? CheckState.ok : CheckState.missing);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Lancez le test, puis faites tourner le volant à la main : '
              'la caméra doit voir passer les traits.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.lg),
            SafitCard(
              child: Column(
                children: [
                  CheckRow(
                    label: 'Caméra',
                    state: check(usable),
                    detail: state.fps == null ? null : '${state.fps!.round()} fps',
                  ),
                  CheckRow(
                    label: 'Traits détectés',
                    state: check((state.markersDetected ?? 0) > 0),
                    detail: state.markersDetected?.toString(),
                  ),
                  CheckRow(
                    label: 'Signal',
                    state: check(state.signalStable),
                    detail: state.signalStable ? 'Stable' : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            SafitButton(
              label: checking ? 'Vérification…' : 'Tester la détection',
              icon: Icons.center_focus_strong_outlined,
              variant: SafitButtonVariant.secondary,
              onPressed: checking || state.status == CameraStatus.notConfigured
                  ? null
                  : camera.runDetectionCheck,
            ),
            if (!state.highSpeed) ...[
              const SizedBox(height: AppSpacing.lg),
              const _Notice(
                text: 'Ce téléphone ne permet pas le mode 240 images/s : '
                    'le test sera simulé.',
              ),
            ],
            if (state.status == CameraStatus.notConfigured) ...[
              const SizedBox(height: AppSpacing.lg),
              _Notice(
                text: 'La zone de détection n\'est pas encore réglée : sans elle, '
                    'le test sera simulé. Demandez à l\'expérimentateur de la régler.',
                actionLabel: 'Régler la caméra',
                onAction: () => _openCameraSettings(context),
              ),
            ] else if (state.status == CameraStatus.error && state.message != null) ...[
              const SizedBox(height: AppSpacing.lg),
              _Notice(
                text: state.message!,
                actionLabel: 'Régler la caméra',
                onAction: () => _openCameraSettings(context),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// 4. Connexion de la ceinture cardiaque.
class HeartRateStep extends StatelessWidget {
  const HeartRateStep({super.key, required this.protocol});

  final TestProtocol protocol;

  @override
  Widget build(BuildContext context) {
    final heartRate = AppServices.of(context).heartRate;
    return ValueListenableBuilder(
      valueListenable: heartRate.state,
      builder: (context, state, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!state.isConnected) ...[
            const _HeartRadar(),
            const SizedBox(height: AppSpacing.lg),
          ],
          const HeartRatePanel(),
        ],
      ),
    );
  }
}

/// Cœur au centre de cercles, comme un radar qui cherche la ceinture.
class _HeartRadar extends StatelessWidget {
  const _HeartRadar();

  @override
  Widget build(BuildContext context) {
    Widget ring(double size, double alpha) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.heartRate.withValues(alpha: alpha)),
      ),
    );
    return SizedBox(
      height: 220,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ring(216, 0.10),
          ring(162, 0.18),
          Container(
            width: 108,
            height: 108,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  AppColors.heartRate.withValues(alpha: 0.32),
                  AppColors.heartRate.withValues(alpha: 0.08),
                ],
              ),
              border: Border.all(color: AppColors.heartRate.withValues(alpha: 0.35)),
              boxShadow: [
                BoxShadow(
                  color: AppColors.heartRate.withValues(alpha: 0.25),
                  blurRadius: 40,
                ),
              ],
            ),
            child: const Icon(Icons.favorite_rounded, color: AppColors.heartRate, size: 44),
          ),
        ],
      ),
    );
  }
}

/// 5. Récapitulatif avant de lancer.
class ReadyStep extends StatelessWidget {
  const ReadyStep({super.key, required this.protocol});

  final TestProtocol protocol;

  @override
  Widget build(BuildContext context) {
    final services = AppServices.of(context);
    final textTheme = Theme.of(context).textTheme;
    const divider = Divider(height: 1, indent: AppSpacing.lg, endIndent: AppSpacing.lg);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.lg),
        Center(
          child: Container(
            width: 168,
            height: 168,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.accent.withValues(alpha: 0.35), width: 2),
            ),
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.accent,
                boxShadow: [
                  BoxShadow(color: AppColors.accent.withValues(alpha: 0.35), blurRadius: 48),
                ],
              ),
              child: const Icon(Icons.check_rounded, size: 64, color: AppColors.onAccent),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        Text(
          'Tout est prêt !',
          textAlign: TextAlign.center,
          style: textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'La mesure démarre toute seule au premier coup de pédale.',
          textAlign: TextAlign.center,
          style: textTheme.bodyLarge?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: AppSpacing.xl),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.lg + 2),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              _SummaryRow(
                icon: protocol.icon,
                iconColor: protocol.color,
                label: protocol.title,
                value: protocol.shortDuration,
              ),
              divider,
              ValueListenableBuilder(
                valueListenable: services.camera.state,
                builder: (_, camera, _) => _SummaryRow(
                  icon: Icons.photo_camera_outlined,
                  iconColor: AppColors.accent,
                  label: 'Caméra',
                  value: camera.isReady
                      ? '${camera.fps?.round() ?? '--'} fps · '
                            '${services.ergocycle.parameters.value.marksPerFlywheelTurn} traits'
                      : 'Simulation',
                  valueColor: camera.isReady ? AppColors.accent : AppColors.warning,
                ),
              ),
              divider,
              ValueListenableBuilder(
                valueListenable: services.heartRate.state,
                builder: (_, belt, _) => _SummaryRow(
                  icon: Icons.favorite_border_rounded,
                  iconColor: AppColors.heartRate,
                  label: belt.device?.name ?? 'Polar H10',
                  value: belt.isConnected ? '${belt.bpm ?? '--'} bpm' : 'Non connectée',
                  valueColor: belt.isConnected ? AppColors.heartRate : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    this.valueColor = AppColors.textSecondary,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.lg + 2),
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 22),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Text(label, style: textTheme.titleSmall)),
          Text(
            value,
            style: textTheme.titleSmall?.copyWith(color: valueColor, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// Encadré d'information, avec une action optionnelle.
class _Notice extends StatelessWidget {
  const _Notice({required this.text, this.actionLabel, this.onAction});

  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return SafitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline, color: AppColors.textSecondary, size: 20),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
            ],
          ),
          if (actionLabel != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: onAction, child: Text(actionLabel!)),
            ),
        ],
      ),
    );
  }
}
