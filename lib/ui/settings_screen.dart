import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../core/tilt_source.dart';
import '../game/player_settings.dart';
import 'calibration_screen.dart';
import 'theme.dart';

/// Assist, accessibility, and hold-calibration settings screen.
class SettingsScreen extends StatelessWidget {
  /// Creates the Settings screen.
  const SettingsScreen({
    super.key,
    this.calibrationTiltSourceFactory,
  });

  /// Optional tilt source factory forwarded to [CalibrationScreen] in tests.
  final TiltSource Function()? calibrationTiltSourceFactory;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<PlayerSettings>();
    final assist = settings.assist;
    final cal = settings.calibration;

    final neutralRollDeg = (cal.neutralRollRad * 180.0 / math.pi)
        .toStringAsFixed(1);
    final neutralPitchDeg = (cal.neutralPitchRad * 180.0 / math.pi)
        .toStringAsFixed(1);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: UiConfig.maxPortraitStageWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      PressableButton(
                        label: 'Back',
                        icon: Icons.arrow_back_rounded,
                        variant: PressableButtonVariant.neutral,
                        compact: true,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      const Expanded(
                        child: Text(
                          'Settings',
                          key: Key('settings_title'),
                          style: AppTypography.displayTitle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Expanded(
                    child: ListView(
                      children: <Widget>[
                        _SettingsCard(
                          title: 'STEADY ASSIST (LEVEL ${assist.steadyAssistLevel})',
                          subtitle: _assistDescription(assist.steadyAssistLevel),
                          child: Row(
                            children: <Widget>[
                              for (var lvl = 0; lvl <= 3; lvl++) ...<Widget>[
                                Expanded(
                                  child: PressableButton(
                                    key: Key('assist_level_$lvl'),
                                    label: lvl == 0 ? 'Off' : '$lvl',
                                    variant: assist.steadyAssistLevel == lvl
                                        ? PressableButtonVariant.secondary
                                        : PressableButtonVariant.neutral,
                                    compact: true,
                                    onPressed: () =>
                                        settings.setSteadyAssistLevel(lvl),
                                  ),
                                ),
                                if (lvl < 3) const SizedBox(width: AppSpacing.xs),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _SettingsCard(
                          title:
                              'SENSITIVITY (${assist.sensitivity.toStringAsFixed(2)}x)',
                          subtitle:
                              'Scales how strongly phone roll tilts Baraka\'s tray.',
                          child: Slider(
                            key: const Key('settings_sensitivity_slider'),
                            value: assist.sensitivity,
                            min: AssistConfig.minSensitivity,
                            max: AssistConfig.maxSensitivity,
                            onChanged: settings.setSensitivity,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _SettingsCard(
                          title: 'ACCESSIBILITY & HANDEDNESS',
                          child: Column(
                            children: <Widget>[
                              SwitchListTile(
                                key: const Key('settings_invert_switch'),
                                contentPadding: EdgeInsets.zero,
                                title: const Text(
                                  'Invert Roll',
                                  style: AppTypography.cardTitle,
                                ),
                                subtitle: const Text(
                                  'Flip left/right tray balance direction.',
                                  style: AppTypography.label,
                                ),
                                value: assist.invertRoll,
                                activeThumbColor: AppColors.coastalTeal,
                                onChanged: settings.setInvertRoll,
                              ),
                              const Divider(color: AppColors.outlineMuted),
                              SwitchListTile(
                                key: const Key('settings_left_hand_switch'),
                                contentPadding: EdgeInsets.zero,
                                title: const Text(
                                  'Left-Hand Mirror',
                                  style: AppTypography.cardTitle,
                                ),
                                subtitle: const Text(
                                  'Mirrors carry arm leverage and places Sip button on the left.',
                                  style: AppTypography.label,
                                ),
                                value: assist.leftHandMirror,
                                activeThumbColor: AppColors.coastalTeal,
                                onChanged: settings.setLeftHandMirror,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _SettingsCard(
                          title: 'HOLD CALIBRATION',
                          subtitle: cal.isCalibrated
                              ? 'Neutral Roll: $neutralRollDeg°  •  Neutral Pitch: $neutralPitchDeg°'
                              : 'Using default flat neutral hold (0.0°, 0.0°).',
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: PressableButton(
                                  key: const Key('open_calibration_button'),
                                  label: 'Calibrate Hold',
                                  icon: Icons.screen_rotation_rounded,
                                  variant: PressableButtonVariant.primary,
                                  compact: true,
                                  onPressed: () {
                                    Navigator.of(context).push<void>(
                                      MaterialPageRoute<void>(
                                        builder: (_) => CalibrationScreen(
                                          tiltSourceFactory:
                                              calibrationTiltSourceFactory,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              PressableButton(
                                key: const Key('reset_calibration_button'),
                                label: 'Reset',
                                variant: PressableButtonVariant.neutral,
                                compact: true,
                                onPressed: cal.isCalibrated
                                    ? settings.resetCalibration
                                    : null,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _assistDescription(int level) => switch (level) {
    0 => 'Pure manual balance — full bumps and full control.',
    1 => 'Gentle steadying (22% softer bumps, light auto-level).',
    2 => 'Helpful steadying (45% softer bumps, moderate auto-level).',
    _ => 'Maximum steadying (68% softer bumps, strong auto-level).',
  };
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.title,
    this.subtitle,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.cardWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: const BorderSide(color: AppColors.ink, width: 2.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(title, style: AppTypography.label),
            if (subtitle != null) ...<Widget>[
              const SizedBox(height: 4),
              Text(subtitle!, style: AppTypography.body),
            ],
            const SizedBox(height: AppSpacing.sm),
            child,
          ],
        ),
      ),
    );
  }
}
