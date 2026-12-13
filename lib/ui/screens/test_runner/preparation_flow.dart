import 'package:flutter/material.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../models/camera_state.dart';
import '../../../models/test_protocol.dart';
import '../../../services/app_services.dart';
import '../../../core/theme/app_colors.dart';
import '../../widgets/protocol_icon.dart';
import '../../widgets/safit_button.dart';
import '../../widgets/safit_page.dart';
import 'live_test_screen.dart';
import 'prep_step_bar.dart';
import 'preparation_steps.dart';

enum PreparationStep {
  presentation('Test', Icons.info_outline_rounded),
  setup('Matériel', Icons.phone_android_rounded),
  camera('Caméra', Icons.photo_camera_outlined),
  heartRate('Cœur', Icons.favorite_border_rounded),
  ready('Départ', Icons.outlined_flag_rounded);

  const PreparationStep(this.label, this.icon);

  /// Nom court, dans la barre d'étapes.
  final String label;
  final IconData icon;
}

/// Parcours guidé avant un test : présentation → préparation → caméra
/// → ceinture → récapitulatif. Le retour (flèche ou bouton Android)
/// revient à l'étape précédente ; la croix permet d'abandonner.
class PreparationFlow extends StatefulWidget {
  const PreparationFlow({super.key, required this.protocol});

  final TestProtocol protocol;

  static Future<void> open(BuildContext context, TestProtocol protocol) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PreparationFlow(protocol: protocol)),
    );
  }

  @override
  State<PreparationFlow> createState() => _PreparationFlowState();
}

class _PreparationFlowState extends State<PreparationFlow> {
  static const _steps = PreparationStep.values;

  int _index = 0;

  PreparationStep get _step => _steps[_index];
  bool get _isLast => _index == _steps.length - 1;

  void _next() {
    if (_isLast) {
      LiveTestScreen.replace(context, widget.protocol);
    } else {
      setState(() => _index++);
    }
  }

  void _back() {
    if (_index == 0) {
      Navigator.of(context).pop();
    } else {
      setState(() => _index--);
    }
  }

  Future<void> _confirmAbandon() async {
    final abandon = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Abandonner le test ?'),
        content: const Text('La préparation en cours sera perdue.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Continuer la préparation'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Abandonner'),
          ),
        ],
      ),
    );
    if (abandon == true && mounted) Navigator.of(context).pop();
  }

  /// Grand titre de l'étape (la présentation et le départ ont le leur).
  PrepStepTitle? _title() => switch (_step) {
    PreparationStep.setup => const PrepStepTitle(
      title: 'Installez le matériel',
      subtitle: 'Quelques vérifications rapides avant de commencer.',
    ),
    PreparationStep.camera => const PrepStepTitle(
      title: 'Visez le volant',
      subtitle: 'Faites tourner le volant à la main : les traits doivent passer dans le cadre.',
    ),
    PreparationStep.heartRate => PrepStepTitle(
      title: 'Connectez la ceinture',
      subtitle: widget.protocol.requiresHeartRate
          ? 'Indispensable pour ce test : il mesure votre cœur.'
          : 'Facultatif pour ce test, conseillé pour suivre votre cœur.',
    ),
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final protocol = widget.protocol;
    final title = _title();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: DecoratedBox(
          // Halo turquoise en haut de l'écran, derrière l'en-tête.
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -1.15),
              radius: 1.1,
              colors: [AppColors.brandTeal.withValues(alpha: 0.16), AppColors.background],
              stops: const [0, 0.7],
            ),
          ),
          child: SafitPage(
            header: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.sm,
                AppSpacing.page,
                AppSpacing.md,
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      GlassCircleButton(
                        icon: Icons.chevron_left_rounded,
                        tooltip: 'Retour',
                        onPressed: _back,
                      ),
                      Expanded(
                        child: Text(
                          protocol.title,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      GlassCircleButton(
                        icon: Icons.close_rounded,
                        tooltip: 'Abandonner',
                        onPressed: _confirmAbandon,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  PrepStepBar(
                    current: _index,
                    onStepTap: (i) => setState(() => _index = i),
                    steps: [
                      for (final step in _steps)
                        PrepStepItem(
                          icon: step == PreparationStep.presentation ? protocol.icon : step.icon,
                          label: step.label,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            bottom: _ContinueButton(step: _step, protocol: protocol, onPressed: _next),
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0.04, 0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: Column(
                  key: ValueKey(_step),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ?title,
                    switch (_step) {
                      PreparationStep.presentation => PresentationStep(protocol: protocol),
                      PreparationStep.setup => SetupStep(protocol: protocol),
                      PreparationStep.camera => const CameraCheckStep(),
                      PreparationStep.heartRate => HeartRateStep(protocol: protocol),
                      PreparationStep.ready => ReadyStep(protocol: protocol),
                    },
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bouton du bas : désactivé tant que l'étape n'est pas validée
/// (caméra prête, ceinture connectée si le test l'exige).
class _ContinueButton extends StatelessWidget {
  const _ContinueButton({
    required this.step,
    required this.protocol,
    required this.onPressed,
  });

  final PreparationStep step;
  final TestProtocol protocol;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final services = AppServices.of(context);

    return switch (step) {
      PreparationStep.camera => ValueListenableBuilder(
          valueListenable: services.camera.state,
          // Sans caméra 240 i/s prête (émulateur, zone non réglée), le test
          // est simulé : on peut quand même continuer, en le sachant.
          builder: (_, camera, _) {
            final measured = camera.isReady && camera.highSpeed;
            return SafitButton(
              label: measured ? 'Continuer' : 'Continuer en simulation',
              onPressed: camera.status == CameraStatus.checking ? null : onPressed,
            );
          },
        ),
      PreparationStep.heartRate => ValueListenableBuilder(
          valueListenable: services.heartRate.state,
          builder: (_, belt, _) => SafitButton(
            label: belt.isConnected || protocol.requiresHeartRate
                ? 'Continuer'
                : 'Continuer sans ceinture',
            onPressed: belt.isConnected || !protocol.requiresHeartRate ? onPressed : null,
          ),
        ),
      PreparationStep.ready => SafitButton(
          label: 'Commencer le test',
          icon: Icons.play_arrow_rounded,
          onPressed: onPressed,
        ),
      _ => SafitButton(label: 'Continuer', onPressed: onPressed),
    };
  }
}
