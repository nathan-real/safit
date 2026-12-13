import 'package:flutter/material.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../services/app_services.dart';
import '../../widgets/safit_card.dart';
import 'camera_lab_controller.dart';
import 'roi_overlay.dart';

// Morceaux du réglage de la caméra, partagés entre l'écran « Réglage caméra »
// et l'étape « Caméra » de la préparation d'un test.

/// Aperçu de la caméra avec la zone de détection à placer au doigt,
/// et un zoom pour la placer plus finement.
class CameraPreviewEditor extends StatefulWidget {
  const CameraPreviewEditor({
    super.key,
    required this.lab,
    this.height = 300,
    this.overlays = const [],
  });

  final CameraLabController lab;
  final double height;

  /// Infos posées sur l'aperçu (Positioned), qui ne bougent pas avec le zoom.
  final List<Widget> overlays;

  @override
  State<CameraPreviewEditor> createState() => _CameraPreviewEditorState();
}

class _CameraPreviewEditorState extends State<CameraPreviewEditor> {
  /// Agrandissement de l'aperçu, seulement pour placer la zone plus finement :
  /// la caméra et l'analyse ne changent pas.
  double _zoom = 1;

  /// Point de l'aperçu (0..1) qui reste fixe quand on agrandit : le centre de
  /// la zone au moment du choix du zoom. Il ne suit pas la zone pendant qu'on
  /// la déplace, sinon l'image bougerait sous le doigt.
  Offset _zoomFocus = const Offset(0.5, 0.5);

  void _setZoom(double zoom) {
    setState(() {
      _zoom = zoom;
      _zoomFocus = widget.lab.roi.center;
    });
  }

  @override
  Widget build(BuildContext context) {
    final lab = widget.lab;
    final session = lab.session;
    if (session == null) return const SizedBox.shrink();
    final textTheme = Theme.of(context).textTheme;

    return Column(
      children: [
        Center(
          child: SizedBox(
            height: widget.height,
            child: AspectRatio(
              aspectRatio: session.previewWidth / session.previewHeight,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Agrandi autour de [_zoomFocus] : l'image remplit toujours le cadre.
                    Transform.scale(
                      scale: _zoom,
                      alignment: Alignment(_zoomFocus.dx * 2 - 1, _zoomFocus.dy * 2 - 1),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Texture(textureId: session.textureId),
                          RoiOverlay(roi: lab.roi, onChanged: lab.setRoi, zoom: _zoom),
                        ],
                      ),
                    ),
                    ...widget.overlays,
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        SegmentedButton<double>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 1, label: Text('×1')),
            ButtonSegment(value: 2, label: Text('×2')),
            ButtonSegment(value: 4, label: Text('×4')),
          ],
          selected: {_zoom},
          onSelectionChanged: (v) => _setZoom(v.first),
        ),
        if (_zoom > 1)
          TextButton.icon(
            icon: const Icon(Icons.center_focus_strong_outlined, size: 18),
            label: const Text('Recentrer sur la zone'),
            onPressed: () => _setZoom(_zoom),
          ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Glissez le rectangle sur les traits ; la poignée ronde le redimensionne.',
          style: textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// Réglages de la caméra : flash, exposition, mise au point, traits du volant.
/// Ils partent des derniers choisis et sont enregistrés à chaque changement.
class CameraSettingsCard extends StatelessWidget {
  const CameraSettingsCard({super.key, required this.lab});

  final CameraLabController lab;

  /// Le nombre de traits est un paramètre de l'ergocycle : il sert aussi au test.
  void _setMarks(BuildContext context, int value) {
    lab.setMarkersPerTurn(value);
    final ergocycle = AppServices.of(context).ergocycle;
    ergocycle.save(ergocycle.parameters.value.copyWith(marksPerFlywheelTurn: lab.markersPerTurn));
  }

  @override
  Widget build(BuildContext context) {
    final session = lab.session;
    if (session == null) return const SizedBox.shrink();
    final textTheme = Theme.of(context).textTheme;
    const divider = Divider(indent: AppSpacing.lg, endIndent: AppSpacing.lg);

    return SafitCard(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Column(
        children: [
          if (session.hasTorch) ...[
            SwitchListTile(
              key: const Key('cameraTorch'),
              title: const Text('Flash'),
              subtitle: Text(
                'Éclaire les traits en continu, aussi pendant les tests',
                style: textTheme.bodySmall,
              ),
              value: lab.torchOn,
              onChanged: lab.setTorch,
            ),
            divider,
          ],
          SwitchListTile(
            key: const Key('cameraExposureLock'),
            title: const Text('Bloquer l\'exposition'),
            subtitle: Text(
              'Réglée pendant 1 s puis figée, aussi pendant les tests : '
              'la luminosité ne change plus toute seule',
              style: textTheme.bodySmall,
            ),
            value: lab.exposureLocked,
            onChanged: lab.setExposureLocked,
          ),
          if (session.canCompensateExposure) _ExposureSlider(lab: lab),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(_exposureReadings(), style: textTheme.bodySmall),
            ),
          ),
          divider,
          SwitchListTile(
            key: const Key('cameraFocusLock'),
            title: const Text('Bloquer la mise au point'),
            subtitle: Text(_focusState(), style: textTheme.bodySmall),
            value: lab.focusLocked,
            onChanged: lab.setFocusLocked,
          ),
          divider,
          ListTile(
            title: const Text('Traits sur le volant'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.remove),
                  tooltip: 'Un trait de moins',
                  onPressed: () => _setMarks(context, lab.markersPerTurn - 1),
                ),
                Text('${lab.markersPerTurn}', style: textTheme.titleMedium),
                IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: 'Un trait de plus',
                  onPressed: () => _setMarks(context, lab.markersPerTurn + 1),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _exposureReadings() {
    final exposure = lab.exposureTimeNs;
    final pose = exposure < 0 ? '—' : '${(exposure / 1e6).toStringAsFixed(2)} ms';
    final iso = lab.iso < 0 ? '—' : '${lab.iso}';
    return 'Temps de pose : $pose · ISO $iso (plus court = traits moins flous)';
  }

  /// Libellé de l'état de la mise au point (CaptureResult.CONTROL_AF_STATE).
  String _focusState() => switch (lab.afState) {
    4 => 'Bloquée, image nette',
    5 => 'Bloquée, mais image floue : relâchez et réessayez',
    1 || 3 => 'Mise au point en cours…',
    2 => 'Nette (automatique)',
    6 => 'Floue (automatique)',
    _ =>
      lab.focusLocked
          ? 'Réglée pendant 1 s puis figée, aussi pendant les tests'
          : 'Mise au point automatique',
  };
}

/// Curseur de correction d'exposition : vers la gauche, image plus sombre et
/// temps de pose plus court, donc des traits moins flous.
class _ExposureSlider extends StatelessWidget {
  const _ExposureSlider({required this.lab});

  final CameraLabController lab;

  @override
  Widget build(BuildContext context) {
    final session = lab.session!;
    final textTheme = Theme.of(context).textTheme;
    final ev = lab.exposureCompensationEv;
    final label = '${ev > 0 ? '+' : ''}${ev.toStringAsFixed(1)} EV';
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xs, AppSpacing.sm, 0),
      child: Row(
        children: [
          Text('Exposition', style: textTheme.bodyMedium),
          Expanded(
            child: Slider(
              min: session.aeCompensationMin.toDouble(),
              max: session.aeCompensationMax.toDouble(),
              divisions: session.aeCompensationMax - session.aeCompensationMin,
              value: lab.exposureCompensation.toDouble(),
              label: label,
              onChanged: (v) => lab.setExposureCompensation(v.round()),
            ),
          ),
          SizedBox(
            width: 64,
            child: Text(label, style: textTheme.bodySmall, textAlign: TextAlign.end),
          ),
        ],
      ),
    );
  }
}
