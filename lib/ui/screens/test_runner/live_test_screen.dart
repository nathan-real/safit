import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../domain/results/test_summary.dart';
import '../../../models/camera_monitor.dart';
import '../../../models/ergocycle_parameters.dart';
import '../../../models/test_protocol.dart';
import '../../../models/test_recording.dart';
import '../../../models/test_result.dart';
import '../../../models/test_session.dart';
import '../../../services/app_services.dart';
import '../../../services/storage/results_service.dart';
import '../../../services/test/test_data_service.dart';
import '../../widgets/safit_button.dart';
import '../../widgets/safit_card.dart';
import '../../widgets/safit_header.dart';
import '../../widgets/safit_page.dart';
import '../results/test_result_screen.dart';
import 'deceleration_view.dart';
import 'test_camera_card.dart';

/// Écran du test en direct : attente des premiers coups de pédale, puis
/// cadence, fréquence cardiaque et chrono, avec un affichage propre à chaque
/// protocole. Pas de puissance ici : elle n'est connue qu'après la décélération.
class LiveTestScreen extends StatefulWidget {
  const LiveTestScreen({super.key, required this.protocol});

  final TestProtocol protocol;

  /// Remplace l'écran courant (le parcours de préparation) : le retour mène
  /// ensuite directement au choix du test.
  static Future<void> replace(BuildContext context, TestProtocol protocol) {
    return Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute<void>(builder: (_) => LiveTestScreen(protocol: protocol)));
  }

  @override
  State<LiveTestScreen> createState() => _LiveTestScreenState();
}

class _LiveTestScreenState extends State<LiveTestScreen> {
  late TestDataService _test;
  late ResultsService _results;
  late ValueListenable<ErgocycleParameters> _ergocycle;
  int? _lastStage;
  TestPhase? _lastPhase;

  /// Résultat du test, calculé et enregistré dès la fin de la mesure.
  TestResult? _result;

  /// Essais terminés (le sous-maximal en compte 2, les autres tests 1).
  final _completedBouts = <TestSession>[];
  bool _finishHandled = false;

  /// Repos entre deux essais : début du repos et minuterie d'affichage.
  DateTime? _restStart;
  Timer? _restTicker;

  int get _boutCount => widget.protocol == TestProtocol.subMaximal ? 2 : 1;
  bool get _resting => _restStart != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = AppServices.of(context);
    _test = services.testData;
    _results = services.results;
    _ergocycle = services.ergocycle.parameters;
  }

  @override
  void initState() {
    super.initState();
    _keepScreenOn(true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _test.session.addListener(_signalChanges);
      _test.arm(widget.protocol);
    });
  }

  @override
  void dispose() {
    _restTicker?.cancel();
    _test.session.removeListener(_signalChanges);
    if (_test.session.value?.isActive ?? false) _test.abort();
    _test.reset();
    _keepScreenOn(false);
    super.dispose();
  }

  /// L'écran ne doit pas s'éteindre pendant le test (téléphone posé sur le vélo).
  static void _keepScreenOn(bool on) {
    WakelockPlus.toggle(enable: on).catchError((Object _) {
      // Pas disponible (tests automatisés) : sans conséquence.
    });
  }

  /// Bip + vibration à chaque nouveau palier, et quand il faut arrêter de pédaler.
  void _signalChanges() {
    final s = _test.session.value;
    if (s == null) return;
    final newStage =
        s.phase == TestPhase.running &&
        s.stageIndex != null &&
        _lastStage != null &&
        s.stageIndex != _lastStage;
    final stopSignal = s.phase == TestPhase.deceleration && _lastPhase == TestPhase.running;
    if (newStage || stopSignal) {
      SystemSound.play(SystemSoundType.alert);
      HapticFeedback.heavyImpact();
    }
    if (s.phase == TestPhase.finished && !_finishHandled) {
      _finishHandled = true;
      _onBoutFinished(s);
    }
    _lastStage = s.stageIndex;
    _lastPhase = s.phase;
  }

  /// Un essai vient de finir : repos avant l'essai suivant, ou bilan du test.
  void _onBoutFinished(TestSession session) {
    _completedBouts.add(session);
    if (_completedBouts.length < _boutCount) {
      setState(() => _restStart = DateTime.now());
      _restTicker = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    } else {
      _saveResult();
    }
  }

  void _startNextBout() {
    _restTicker?.cancel();
    setState(() {
      _restStart = null;
      _finishHandled = false;
    });
    _lastPhase = null;
    _lastStage = null;
    _test.arm(widget.protocol, bout: _completedBouts.length);
  }

  /// Calcule le bilan du test et l'ajoute à l'historique.
  void _saveResult() {
    final now = DateTime.now();
    final id = now.microsecondsSinceEpoch.toString();
    final ergo = _ergocycle.value;
    final result = _completedBouts.length > 1
        ? summarizeBouts(_completedBouts, ergo, id: id, date: now)
        : summarizeTest(_completedBouts.single, ergo, id: id, date: now);
    _results.save(result, recording: TestRecording.fromSessions(_completedBouts));
    setState(() => _result = result);
  }

  /// Titre de l'écran : l'essai en cours pour le sous-maximal.
  String _title() {
    if (_boutCount == 1) return widget.protocol.title;
    final current = _resting ? _completedBouts.length : _completedBouts.length + 1;
    return 'Sous-max · essai ${min(current, _boutCount)}/$_boutCount';
  }

  /// « Arrêter » arrête vraiment le test : caméra éteinte tout de suite.
  /// Si quelque chose a déjà été mesuré, on demande s'il faut le garder ;
  /// le test enregistré est alors marqué « interrompu ».
  Future<void> _confirmStop() async {
    final s = _resting ? null : _test.session.value;
    if (!_resting && (s == null || !s.isActive)) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final measured = _completedBouts.isNotEmpty || (s?.samples.isNotEmpty ?? false);
    final notStarted = s?.phase == TestPhase.armed && _completedBouts.isEmpty;
    final choice = await showDialog<_StopChoice>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(notStarted ? 'Annuler le test ?' : 'Arrêter le test ?'),
        content: Text(
          notStarted
              ? 'La mesure n\'a pas encore commencé.'
              : measured
              ? 'Le test s\'arrête tout de suite et la caméra s\'éteint. '
                    'Voulez-vous garder ce qui a déjà été mesuré ? '
                    'Il sera marqué « interrompu » dans l\'historique.'
              : 'Le test s\'arrête tout de suite. Rien n\'a encore été mesuré.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(_StopChoice.resume),
            child: const Text('Continuer le test'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: () => Navigator.of(context).pop(_StopChoice.discard),
            child: Text(
              notStarted
                  ? 'Annuler'
                  : measured
                  ? 'Arrêter sans enregistrer'
                  : 'Arrêter',
            ),
          ),
          if (measured && !notStarted)
            TextButton(
              onPressed: () => Navigator.of(context).pop(_StopChoice.save),
              child: const Text('Arrêter et enregistrer'),
            ),
        ],
      ),
    );
    if (choice == null || choice == _StopChoice.resume || !mounted) return;
    _restTicker?.cancel();
    await _test.abort();
    if (!mounted) return;
    if (choice == _StopChoice.save) {
      final result = _saveInterrupted(s);
      await TestResultScreen.replace(context, result);
    } else {
      Navigator.of(context).pop();
    }
  }

  /// Enregistre ce qui a été mesuré avant l'arrêt : essais finis et essai en cours.
  TestResult _saveInterrupted(TestSession? current) {
    final bouts = [..._completedBouts, if (current != null && current.samples.isNotEmpty) current];
    final now = DateTime.now();
    final id = now.microsecondsSinceEpoch.toString();
    final ergo = _ergocycle.value;
    final result = bouts.length > 1
        ? summarizeBouts(bouts, ergo, id: id, date: now, interrupted: true)
        : summarizeTest(bouts.single, ergo, id: id, date: now, interrupted: true);
    _results.save(result, recording: TestRecording.fromSessions(bouts));
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmStop();
      },
      child: Scaffold(
        body: ValueListenableBuilder(
          valueListenable: _test.session,
          builder: (context, session, _) => ValueListenableBuilder(
            valueListenable: _test.camera,
            builder: (context, monitor, _) => _buildPage(context, session, monitor),
          ),
        ),
      ),
    );
  }

  Widget _buildPage(BuildContext context, TestSession? session, CameraMonitor? monitor) {
    final phase = session?.phase ?? TestPhase.armed;
    final header = SafitHeader(
      title: _title(),
      showSettings: false,
      actions: [if (_test.isSimulation) const _SimulationBadge()],
    );
    if (_resting) {
      return SafitPage(
        header: header,
        bottom: SafitButton(
          label: 'Commencer l\'essai ${_completedBouts.length + 1}',
          icon: Icons.play_arrow_rounded,
          onPressed: _startNextBout,
        ),
        children: [
          _RestView(
            bout: _completedBouts.last,
            boutNumber: _completedBouts.length,
            rest: DateTime.now().difference(_restStart!),
            ergocycle: _ergocycle.value,
          ),
        ],
      );
    }
    return SafitPage(
      header: header,
      bottom: switch (phase) {
        TestPhase.armed => SafitButton(
          label: 'Annuler',
          variant: SafitButtonVariant.secondary,
          onPressed: _confirmStop,
        ),
        TestPhase.running => SafitButton(
          label: 'Arrêter',
          icon: Icons.stop_rounded,
          variant: SafitButtonVariant.danger,
          onPressed: _confirmStop,
        ),
        TestPhase.deceleration => SafitButton(
          label: 'Arrêter',
          icon: Icons.stop_rounded,
          variant: SafitButtonVariant.danger,
          onPressed: _confirmStop,
        ),
        TestPhase.finished => SafitButton(
          label: 'Voir les résultats',
          icon: Icons.insights_outlined,
          onPressed: _result == null ? null : () => TestResultScreen.replace(context, _result!),
        ),
        TestPhase.aborted => SafitButton(
          label: 'Terminer',
          onPressed: () => Navigator.of(context).pop(),
        ),
      },
      children: [
        switch (phase) {
          TestPhase.armed => _ArmedView(compact: monitor != null),
          TestPhase.running => _RunningView(session!, signal: monitor?.signal),
          TestPhase.deceleration => DecelerationView(session!),
          TestPhase.finished => DecelerationResult(session!),
          TestPhase.aborted => const _AbortedView(),
        },
        // Sous les infos du sportif : ce que voit la caméra. La zone ne
        // se déplace qu'avant le départ.
        if (monitor != null &&
            (phase == TestPhase.armed ||
                phase == TestPhase.running ||
                phase == TestPhase.deceleration)) ...[
          const SizedBox(height: AppSpacing.xl),
          TestCameraCard(
            monitor: monitor,
            editable: phase == TestPhase.armed,
            onRoiChanged: phase == TestPhase.armed ? _test.setRoi : null,
          ),
        ],
      ],
    );
  }
}

/// Repos entre deux essais du sous-maximal : bilan rapide de l'essai fini
/// et consigne de resserrer la courroie.
class _RestView extends StatelessWidget {
  const _RestView({
    required this.bout,
    required this.boutNumber,
    required this.rest,
    required this.ergocycle,
  });

  final TestSession bout;
  final int boutNumber;
  final Duration rest;
  final ErgocycleParameters ergocycle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final summary = summarizeTest(bout, ergocycle, id: '', date: DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.lg),
        Text(
          'Essai $boutNumber terminé',
          style: textTheme.headlineMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Repos : ${formatDuration(rest)}',
          style: textTheme.titleLarge?.copyWith(
            color: AppColors.accent,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.xl),
        Row(
          children: [
            Expanded(
              child: _Metric(
                icon: Icons.bolt,
                label: 'Puissance moyenne',
                value: summary.avgPowerW?.round().toString() ?? '--',
                unit: 'W',
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: _Metric(
                icon: Icons.favorite,
                iconColor: AppColors.heartRate,
                label: 'FC moyenne',
                value: summary.avgHeartRateBpm?.toString() ?? '--',
                unit: 'bpm',
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xl),
        SafitCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Avant l\'essai ${boutNumber + 1}', style: textTheme.titleMedium),
              const SizedBox(height: AppSpacing.md),
              Text(
                '1. Reposez-vous.\n'
                '2. Resserrez la courroie : l\'effort doit être un peu plus dur qu\'au premier essai.\n'
                '3. Quand vous êtes prêt, lancez l\'essai ${boutNumber + 1}.',
                style: textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Avant le départ : la mesure se lancera seule aux premiers traits détectés.
class _ArmedView extends StatelessWidget {
  const _ArmedView({this.compact = false});

  /// Moins d'espace en haut quand l'aperçu caméra est affiché dessous.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(top: compact ? AppSpacing.xl : AppSpacing.xxl * 2),
      child: Column(
        children: [
          Icon(Icons.pedal_bike, size: compact ? 72 : 96, color: AppColors.accent),
          const SizedBox(height: AppSpacing.xl),
          Text('Commencez à pédaler', style: textTheme.headlineMedium, textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.md),
          Text(
            'La mesure démarre toute seule dès les premiers coups de pédale.',
            style: textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xl),
          const SizedBox(width: 32, height: 32, child: CircularProgressIndicator(strokeWidth: 3)),
        ],
      ),
    );
  }
}

class _RunningView extends StatelessWidget {
  const _RunningView(this.session, {this.signal});

  final TestSession session;

  /// Signal de la caméra (null en simulation) : alerte s'il est faible ou perdu.
  final SignalQuality? signal;

  /// Écart toléré autour de la cadence cible (rpm).
  static const cadenceTolerance = 3.0;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final protocol = session.protocol;
    final target = session.targetCadenceRpm;
    final cadence = session.cadenceRpm;
    final offTarget =
        target != null && cadence != null && (cadence - target).abs() > cadenceTolerance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Text(
            formatDuration(session.elapsed),
            style: textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        if (signal == SignalQuality.weak || signal == SignalQuality.lost) ...[
          const SizedBox(height: AppSpacing.sm),
          _SignalAlert(signal!),
        ],
        const SizedBox(height: AppSpacing.sm),
        if (protocol == TestProtocol.forceVelocity)
          const _Banner('Sprintez !', color: AppColors.accent),
        if (protocol == TestProtocol.frictionCalibration)
          const _Banner('Lancez le volant, puis arrêtez de pédaler'),
        const SizedBox(height: AppSpacing.md),
        Center(
          child: _CadenceGauge(
            cadence: cadence,
            target: target,
            color: offTarget ? AppColors.warning : AppColors.accent,
          ),
        ),
        if (target != null) ...[
          const SizedBox(height: AppSpacing.md),
          Center(
            child: _CadenceAdvice(cadence: cadence, target: target),
          ),
        ],
        const SizedBox(height: AppSpacing.xl),
        Row(
          children: [
            Expanded(
              child: _Metric(
                icon: Icons.favorite,
                iconColor: AppColors.heartRate,
                label: 'Fréquence cardiaque',
                value: session.heartRateBpm?.toString() ?? '--',
                unit: 'bpm',
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: _protocolMetric()),
          ],
        ),
      ],
    );
  }

  /// Seconde carte, selon le protocole.
  Widget _protocolMetric() {
    switch (session.protocol) {
      case TestProtocol.incremental:
        final stage = (session.stageIndex ?? 0) + 1;
        return _Metric(
          icon: Icons.stairs_outlined,
          label: 'Palier $stage/${session.stageCount ?? '-'}',
          value: session.stageRemaining == null ? '--' : formatDuration(session.stageRemaining!),
          unit: 'avant le suivant',
        );
      case TestProtocol.subMaximal:
      case TestProtocol.frictionCalibration:
        return _Metric(
          icon: Icons.timer_outlined,
          label: 'Temps restant',
          value: session.remaining == null ? '--' : formatDuration(session.remaining!),
          unit: '',
        );
      case TestProtocol.forceVelocity:
        return _Metric(
          icon: Icons.bolt,
          label: 'Durée du sprint',
          value: (session.elapsed.inMilliseconds / 1000).toStringAsFixed(1),
          unit: 's',
        );
    }
  }
}

/// « Bonne cadence » / « Trop vite » / « Trop lent » par rapport à la cible.
class _CadenceAdvice extends StatelessWidget {
  const _CadenceAdvice({required this.cadence, required this.target});

  final double? cadence;
  final double target;

  @override
  Widget build(BuildContext context) {
    final c = cadence;
    final (text, color) = switch (c) {
      null => ('En attente', AppColors.textSecondary),
      _ when c > target + _RunningView.cadenceTolerance => (
        'Trop vite : ralentissez',
        AppColors.warning,
      ),
      _ when c < target - _RunningView.cadenceTolerance => (
        'Trop lent : accélérez',
        AppColors.warning,
      ),
      _ => ('Bonne cadence', AppColors.accent),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: color)),
    );
  }
}

/// Grand cercle : cadence au centre, arc proportionnel à la cadence,
/// et repère blanc sur la cadence cible (test incrémental).
class _CadenceGauge extends StatelessWidget {
  const _CadenceGauge({required this.cadence, required this.target, required this.color});

  final double? cadence;
  final double? target;
  final Color color;

  /// Cadence correspondant à l'arc plein.
  static const maxRpm = 140.0;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SizedBox(
      width: 240,
      height: 240,
      child: CustomPaint(
        painter: _GaugePainter(
          fraction: ((cadence ?? 0) / maxRpm).clamp(0.0, 1.0),
          targetFraction: target == null ? null : (target! / maxRpm).clamp(0.0, 1.0),
          color: color,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                cadence == null ? '--' : cadence!.round().toString(),
                style: textTheme.displayLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text('rpm', style: textTheme.titleMedium?.copyWith(color: AppColors.textSecondary)),
              if (target != null)
                Text(
                  'Cible ${target!.round()} rpm',
                  style: textTheme.titleSmall?.copyWith(color: AppColors.textPrimary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  _GaugePainter({required this.fraction, required this.targetFraction, required this.color});

  final double fraction;
  final double? targetFraction;
  final Color color;

  // Arc de 270°, ouvert en bas.
  static const _start = 0.75 * pi;
  static const _sweep = 1.5 * pi;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 14.0;
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(stroke);
    final base = Paint()
      ..color = AppColors.surfaceRaised
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(arcRect, _start, _sweep, false, base);
    canvas.drawArc(arcRect, _start, _sweep * fraction, false, base..color = color);

    final t = targetFraction;
    if (t != null) {
      final angle = _start + _sweep * t;
      final center = rect.center;
      final radius = arcRect.width / 2;
      final inner = center + Offset(cos(angle), sin(angle)) * (radius - stroke);
      final outer = center + Offset(cos(angle), sin(angle)) * (radius + stroke);
      canvas.drawLine(
        inner,
        outer,
        Paint()
          ..color = AppColors.textPrimary
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.fraction != fraction || old.targetFraction != targetFraction || old.color != color;
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.label,
    required this.value,
    required this.unit,
    this.iconColor = AppColors.accent,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SafitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: iconColor),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(label, style: textTheme.bodySmall, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            value,
            style: textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (unit.isNotEmpty) Text(unit, style: textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Bandeau en haut de l'écran quand la caméra voit mal les traits : les
/// mesures affichées risquent d'être fausses.
class _SignalAlert extends StatelessWidget {
  const _SignalAlert(this.signal);

  final SignalQuality signal;

  @override
  Widget build(BuildContext context) {
    final color = signal == SignalQuality.lost ? AppColors.danger : AppColors.warning;
    return Container(
      key: const Key('signalAlert'),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: color, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              signalAdvice(signal),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner(this.text, {this.color = AppColors.textPrimary});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: color),
    );
  }
}

/// Test annulé avant la fin.
class _AbortedView extends StatelessWidget {
  const _AbortedView();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xxl * 2),
      child: Column(
        children: [
          const Icon(Icons.stop_circle_outlined, size: 80, color: AppColors.warning),
          const SizedBox(height: AppSpacing.lg),
          Text('Test arrêté', style: textTheme.headlineMedium),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'La mesure n\'a pas pu continuer (caméra arrêtée ou zone non réglée). '
            'Vérifiez la caméra puis relancez le test.',
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// Signale que les mesures sont simulées (émulateur, caméra 240 i/s indisponible
/// ou zone de détection pas réglée).
class _SimulationBadge extends StatelessWidget {
  const _SimulationBadge();

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Caméra 240 i/s indisponible ou zone non réglée : mesures simulées',
      child: Container(
        margin: const EdgeInsets.only(right: AppSpacing.sm),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.warning),
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Text(
          'Simulation',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: AppColors.warning),
        ),
      ),
    );
  }
}

/// Choix de la fenêtre « Arrêter le test ? ».
enum _StopChoice { resume, discard, save }
