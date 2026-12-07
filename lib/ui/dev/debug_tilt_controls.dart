import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../game/hello_glass_controller.dart';
import '../theme.dart';

/// On-screen drag sliders and keyboard controls for [DebugTiltSource].
class DebugTiltControls extends StatelessWidget {
  /// Creates debug tilt controls bound to [controller].
  const DebugTiltControls({super.key, required this.controller});

  /// Controller managing the active debug tilt source.
  final HelloGlassController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final sample = controller.rawSample;
        final springOn = controller.debugSpringReturn;

        return Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm + 2,
          ),
          decoration: BoxDecoration(
            color: AppColors.cardWhite,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: AppColors.ink, width: 2.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: <Widget>[
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.tune_rounded,
                        size: 16,
                        color: AppColors.coastalTeal,
                      ),
                      SizedBox(width: AppSpacing.xs),
                      Text('DEBUG CONTROLS', style: AppTypography.label),
                    ],
                  ),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: <Widget>[
                      PressableButton(
                        label: 'Center (R)',
                        icon: Icons.center_focus_strong_rounded,
                        variant: PressableButtonVariant.neutral,
                        compact: true,
                        onPressed: controller.resetDebugTilt,
                      ),
                      PressableButton(
                        label: springOn ? 'Spring: ON' : 'Spring: OFF',
                        variant: springOn
                            ? PressableButtonVariant.secondary
                            : PressableButtonVariant.neutral,
                        compact: true,
                        onPressed: controller.toggleDebugSpringReturn,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              _TiltSliderRow(
                key: const Key('debug_roll_slider_row'),
                sliderKey: const Key('debug_roll_slider'),
                label: 'ROLL (A/D or ←/→)',
                valueRad: sample.rollRad,
                minRad: -TiltConfig.maxDebugRollRad,
                maxRad: TiltConfig.maxDebugRollRad,
                onChanged: controller.setDebugRoll,
              ),
              _TiltSliderRow(
                key: const Key('debug_pitch_slider_row'),
                sliderKey: const Key('debug_pitch_slider'),
                label: 'PITCH (W/S or ↑/↓)',
                valueRad: sample.pitchRad,
                minRad: -TiltConfig.maxDebugPitchRad,
                maxRad: TiltConfig.maxDebugPitchRad,
                onChanged: controller.setDebugPitch,
              ),
              const SizedBox(height: 2),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: AppColors.warmSand,
                  borderRadius: BorderRadius.circular(AppRadii.chip),
                ),
                child: const Text(
                  'A/D or ←/→: Roll  •  W/S or ↑/↓: Pitch  •  R: Center',
                  style: AppTypography.label,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TiltSliderRow extends StatelessWidget {
  const _TiltSliderRow({
    super.key,
    required this.sliderKey,
    required this.label,
    required this.valueRad,
    required this.minRad,
    required this.maxRad,
    required this.onChanged,
  });

  final Key sliderKey;
  final String label;
  final double valueRad;
  final double minRad;
  final double maxRad;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final deg = valueRad * 57.29577951308232;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                label,
                style: AppTypography.label,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              '${valueRad >= 0 ? '+' : ''}${valueRad.toStringAsFixed(2)} rad '
              '(${deg >= 0 ? '+' : ''}${deg.toStringAsFixed(1)}°)',
              style: AppTypography.telemetrySub,
            ),
          ],
        ),
        SizedBox(
          height: 30,
          child: Slider(
            key: sliderKey,
            value: valueRad.clamp(minRad, maxRad),
            min: minRad,
            max: maxRad,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
