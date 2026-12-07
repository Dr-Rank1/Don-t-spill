import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../game/hello_glass_controller.dart';
import '../render/glass_painter.dart';
import 'dev/debug_tilt_controls.dart';
import 'dev/render_gallery_screen.dart';
import 'dev/sim_lab_screen.dart';
import 'dev/stage_gallery_screen.dart';
import 'game_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';

/// Initial calibration screen drawing a tilting glass outline and live telemetry.
class HelloGlassScreen extends StatefulWidget {
  /// Creates the Hello Glass screen.
  const HelloGlassScreen({super.key});

  @override
  State<HelloGlassScreen> createState() => _HelloGlassScreenState();
}

class _HelloGlassScreenState extends State<HelloGlassScreen> {
  final FocusNode _keyboardFocusNode = FocusNode(debugLabel: 'HelloGlassKeys');

  @override
  void dispose() {
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  Future<void> _openSimLab(
    BuildContext context,
    HelloGlassController controller,
  ) async {
    await controller.suspendForNavigation();
    if (!context.mounted) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const SimLabScreen()),
    );
    await controller.resumeFromNavigation();
  }

  Future<void> _openRenderLab(
    BuildContext context,
    HelloGlassController controller,
  ) async {
    await controller.suspendForNavigation();
    if (!context.mounted) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const RenderGalleryScreen()),
    );
    await controller.resumeFromNavigation();
  }

  Future<void> _openStageLab(
    BuildContext context,
    HelloGlassController controller,
  ) async {
    await controller.suspendForNavigation();
    if (!context.mounted) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const StageGalleryScreen()),
    );
    await controller.resumeFromNavigation();
  }

  Future<void> _openPlayGame(
    BuildContext context,
    HelloGlassController controller,
  ) async {
    await controller.suspendForNavigation();
    if (!context.mounted) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const GameScreen()),
    );
    await controller.resumeFromNavigation();
  }

  Future<void> _openSettings(
    BuildContext context,
    HelloGlassController controller,
  ) async {
    await controller.suspendForNavigation();
    if (!context.mounted) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
    );
    await controller.resumeFromNavigation();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.read<HelloGlassController>();
    final showSimLabButton = kDebugMode || controller.isDebugSource;

    return KeyboardListener(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: controller.handleKeyEvent,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          if (!_keyboardFocusNode.hasFocus) {
            _keyboardFocusNode.requestFocus();
          }
        },
        child: Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: UiConfig.maxPortraitStageWidth,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final useScrollableLayout = constraints.maxHeight < 640.0;

                    if (useScrollableLayout) {
                      return SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg,
                          vertical: AppSpacing.sm,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _HeaderBar(
                              controller: controller,
                              showDevButtons: showSimLabButton,
                              onPlayGame: () =>
                                  _openPlayGame(context, controller),
                              onOpenSimLab: () =>
                                  _openSimLab(context, controller),
                              onOpenRenderLab: () =>
                                  _openRenderLab(context, controller),
                              onOpenStageLab: () =>
                                  _openStageLab(context, controller),
                              onOpenSettings: () =>
                                  _openSettings(context, controller),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            _StatusBanner(controller: controller),
                            SizedBox(
                              height: 230,
                              child: CustomPaint(
                                key: const Key('hello_glass_canvas'),
                                painter: GlassOutlinePainter(
                                  controller: controller,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            _TelemetryStrip(controller: controller),
                            const SizedBox(height: AppSpacing.xs),
                            _BottomControlsArea(controller: controller),
                          ],
                        ),
                      );
                    }

                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                        vertical: AppSpacing.md,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          _HeaderBar(
                            controller: controller,
                            showDevButtons: showSimLabButton,
                            onPlayGame: () =>
                                _openPlayGame(context, controller),
                            onOpenSimLab: () =>
                                _openSimLab(context, controller),
                            onOpenRenderLab: () =>
                                _openRenderLab(context, controller),
                            onOpenStageLab: () =>
                                _openStageLab(context, controller),
                            onOpenSettings: () =>
                                _openSettings(context, controller),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          _StatusBanner(controller: controller),
                          Expanded(
                            child: CustomPaint(
                              key: const Key('hello_glass_canvas'),
                              painter: GlassOutlinePainter(
                                controller: controller,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          _TelemetryStrip(controller: controller),
                          const SizedBox(height: AppSpacing.sm),
                          _BottomControlsArea(controller: controller),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderBar extends StatelessWidget {
  const _HeaderBar({
    required this.controller,
    required this.showDevButtons,
    required this.onPlayGame,
    required this.onOpenSimLab,
    required this.onOpenRenderLab,
    required this.onOpenStageLab,
    required this.onOpenSettings,
  });

  final HelloGlassController controller;
  final bool showDevButtons;
  final VoidCallback onPlayGame;
  final VoidCallback onOpenSimLab;
  final VoidCallback onOpenRenderLab;
  final VoidCallback onOpenStageLab;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text(
                        AppConfig.appTitle,
                        style: AppTypography.displayTitle,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.sm,
                        runSpacing: 4,
                        children: <Widget>[
                          const Text('Hello Glass', style: AppTypography.body),
                          _SourceBadge(isDebug: controller.isDebugSource),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                PressableButton(
                  label: controller.isSlowMo ? '0.35x' : '1.0x',
                  icon: Icons.speed_rounded,
                  variant: controller.isSlowMo
                      ? PressableButtonVariant.secondary
                      : PressableButtonVariant.neutral,
                  compact: true,
                  semanticLabel: 'Toggle slow motion',
                  onPressed: controller.toggleSlowMo,
                ),
                const SizedBox(width: AppSpacing.xs),
                PressableButton(
                  label: controller.isPaused ? 'Play' : 'Pause',
                  icon: controller.isPaused
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded,
                  variant: controller.isPaused
                      ? PressableButtonVariant.primary
                      : PressableButtonVariant.neutral,
                  compact: true,
                  onPressed: controller.togglePause,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: <Widget>[
                PressableButton(
                  key: const Key('open_play_button'),
                  label: 'Play Game',
                  icon: Icons.play_circle_fill_rounded,
                  variant: PressableButtonVariant.secondary,
                  compact: true,
                  semanticLabel: 'Play Levels 1 to 12',
                  onPressed: onPlayGame,
                ),
                PressableButton(
                  key: const Key('open_settings_button'),
                  label: 'Settings',
                  icon: Icons.settings_rounded,
                  variant: PressableButtonVariant.neutral,
                  compact: true,
                  semanticLabel: 'Open Settings',
                  onPressed: onOpenSettings,
                ),
                if (showDevButtons) ...<Widget>[
                  PressableButton(
                    key: const Key('open_render_lab_button'),
                    label: 'Render Lab',
                    icon: Icons.palette_rounded,
                    variant: PressableButtonVariant.primary,
                    compact: true,
                    semanticLabel: 'Open Render Lab',
                    onPressed: onOpenRenderLab,
                  ),
                  PressableButton(
                    key: const Key('open_stage_lab_button'),
                    label: 'Stage Lab',
                    icon: Icons.landscape_rounded,
                    variant: PressableButtonVariant.primary,
                    compact: true,
                    semanticLabel: 'Open Stage Lab',
                    onPressed: onOpenStageLab,
                  ),
                  PressableButton(
                    key: const Key('open_sim_lab_button'),
                    label: 'Sim Lab',
                    icon: Icons.science_rounded,
                    variant: PressableButtonVariant.secondary,
                    compact: true,
                    semanticLabel: 'Open Sim Lab',
                    onPressed: onOpenSimLab,
                  ),
                ],
              ],
            ),
          ],
        );
      },
    );
  }
}

class _SourceBadge extends StatelessWidget {
  const _SourceBadge({required this.isDebug});

  final bool isDebug;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: isDebug ? AppColors.amberGlow : AppColors.tealMist,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(color: AppColors.ink, width: 1.5),
      ),
      child: Text(
        isDebug ? 'DEBUG TILT' : 'SENSOR TILT',
        style: AppTypography.label.copyWith(
          color: AppColors.ink,
          fontSize: 10,
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.controller});

  final HelloGlassController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final String message;
        final Color bg;
        if (controller.isPaused) {
          message = 'Paused — Wakelock released';
          bg = AppColors.warmSand;
        } else if (controller.renderRollRad.abs() >= TiltConfig.tiltCautionRad) {
          message = 'Eish! Steady that tray!';
          bg = AppColors.coralAlert.withValues(alpha: 0.2);
        } else {
          message = 'Safi! Tilt gently to balance';
          bg = AppColors.tealMist;
        }

        return Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs + 2,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(color: AppColors.ink, width: 2.0),
          ),
          child: Text(
            message,
            style: AppTypography.body,
            textAlign: TextAlign.center,
          ),
        );
      },
    );
  }
}

class _TelemetryStrip extends StatelessWidget {
  const _TelemetryStrip({required this.controller});

  final HelloGlassController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final rollRad = controller.renderRollRad;
        final pitchRad = controller.renderPitchRad;
        final rollDeg = rollRad * 57.29577951308232;
        final pitchDeg = pitchRad * 57.29577951308232;

        return Row(
          children: <Widget>[
            Expanded(
              child: _TelemetryCard(
                key: const Key('telemetry_roll_card'),
                title: 'ROLL (TRAY)',
                radValue: rollRad,
                degValue: rollDeg,
                accentColor: rollRad.abs() >= TiltConfig.tiltCautionRad
                    ? AppColors.coralAlert
                    : AppColors.coastalTeal,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _TelemetryCard(
                key: const Key('telemetry_pitch_card'),
                title: 'PITCH (PACE)',
                radValue: pitchRad,
                degValue: pitchDeg,
                accentColor: AppColors.chaiGold,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TelemetryCard extends StatelessWidget {
  const _TelemetryCard({
    super.key,
    required this.title,
    required this.radValue,
    required this.degValue,
    required this.accentColor,
  });

  final String title;
  final double radValue;
  final double degValue;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final radSign = radValue >= 0 ? '+' : '';
    final degSign = degValue >= 0 ? '+' : '';

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.ink, width: 2.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: accentColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.ink, width: 1.5),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  title,
                  style: AppTypography.label,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '$radSign${radValue.toStringAsFixed(2)} rad',
            style: AppTypography.telemetryValue,
          ),
          Text(
            '$degSign${degValue.toStringAsFixed(1)}°',
            style: AppTypography.telemetrySub,
          ),
        ],
      ),
    );
  }
}

class _BottomControlsArea extends StatelessWidget {
  const _BottomControlsArea({required this.controller});

  final HelloGlassController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final fallback = controller.fallbackMessage;
        if (!controller.isDebugSource) {
          return const _SensorPromptCard();
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (fallback != null) ...<Widget>[
              Container(
                key: const Key('sensor_fallback_banner'),
                margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs + 2,
                ),
                decoration: BoxDecoration(
                  color: AppColors.amberGlow.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(AppRadii.chip),
                  border: Border.all(color: AppColors.ink, width: 2.0),
                ),
                child: Text(
                  fallback,
                  style: AppTypography.label.copyWith(color: AppColors.ink),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
            DebugTiltControls(controller: controller),
          ],
        );
      },
    );
  }
}

class _SensorPromptCard extends StatelessWidget {
  const _SensorPromptCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.ink, width: 2.5),
      ),
      child: const Text(
        'Tilt your phone left/right to balance the tray (ROLL), and forward/back to control pace (PITCH).',
        style: AppTypography.body,
        textAlign: TextAlign.center,
      ),
    );
  }
}
