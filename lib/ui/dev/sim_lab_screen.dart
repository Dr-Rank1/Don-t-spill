import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/config.dart';
import '../../game/player_settings.dart';
import '../../game/sim_lab_controller.dart';
import '../../render/sim_lab_painter.dart';
import '../../sim/bot_player.dart';
import '../../sim/glass_shape.dart';
import '../../sim/hand_model.dart';
import '../../sim/liquid_spec.dart';
import '../../sim/tray_spec.dart';
import '../theme.dart';

/// Developer physics tuning workbench displaying the 1D height-field polyline,
/// live tray-angle gauge, Bot Play toggle, Emergency Sip hold button,
/// impulse triggers, tilt controls, and all simulation sliders.
class SimLabScreen extends StatefulWidget {
  /// Creates the Sim Lab screen, accepting an optional controller factory for tests.
  const SimLabScreen({super.key, this.controllerFactory});

  /// Optional controller factory used by widget tests.
  final SimLabController Function()? controllerFactory;

  @override
  State<SimLabScreen> createState() => _SimLabScreenState();
}

class _SimLabScreenState extends State<SimLabScreen> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'SimLabKeys');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<PlayerSettings?>();

    return ChangeNotifierProvider<SimLabController>(
      create: (_) {
        final ctrl =
            widget.controllerFactory?.call() ??
            SimLabController(
              initialCalibration:
                  settings?.calibration ?? CalibrationData.identity,
              initialAssist: settings?.assist ?? const AssistSettings(),
            );
        unawaited(ctrl.start());
        return ctrl;
      },
      child: Builder(
        builder: (context) {
          final controller = context.read<SimLabController>();
          if (settings != null) {
            controller.syncPlayerSettings(
              calibration: settings.calibration,
              assist: settings.assist,
            );
          }

          return KeyboardListener(
            focusNode: _focusNode,
            autofocus: true,
            onKeyEvent: controller.handleKeyEvent,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () {
                if (!_focusNode.hasFocus) {
                  _focusNode.requestFocus();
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
                          final canvasHeight = constraints.maxHeight < 640.0
                              ? 150.0
                              : 205.0;
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: AppSpacing.sm,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                _SimLabHeader(controller: controller),
                                const SizedBox(height: AppSpacing.xs),
                                _DrinkAndBotBar(controller: controller),
                                const SizedBox(height: AppSpacing.xs),
                                SizedBox(
                                  height: canvasHeight,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: AppColors.cardWhite,
                                      borderRadius: BorderRadius.circular(
                                        AppRadii.card,
                                      ),
                                      border: Border.all(
                                        color: AppColors.ink,
                                        width: 2.5,
                                      ),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        AppRadii.card - 2,
                                      ),
                                      child: CustomPaint(
                                        key: const Key('sim_lab_canvas'),
                                        painter: SimLabPainter(
                                          controller: controller,
                                        ),
                                        child: const SizedBox.expand(),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                _MetricsBar(controller: controller),
                                const SizedBox(height: AppSpacing.xs),
                                _ImpulseButtonsRow(controller: controller),
                                const SizedBox(height: AppSpacing.xs),
                                Expanded(
                                  child: _TunerSlidersPanel(
                                    controller: controller,
                                  ),
                                ),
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
        },
      ),
    );
  }
}

class _SimLabHeader extends StatelessWidget {
  const _SimLabHeader({required this.controller});

  final SimLabController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Row(
          children: <Widget>[
            PressableButton(
              label: 'Back',
              icon: Icons.arrow_back_rounded,
              variant: PressableButtonVariant.neutral,
              compact: true,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: AppSpacing.xs),
            const Expanded(
              child: Text(
                'Sim Lab',
                key: Key('sim_lab_title'),
                style: AppTypography.displayTitle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            PressableButton(
              label: controller.isSlowMo ? '0.35x' : '1.0x',
              variant: controller.isSlowMo
                  ? PressableButtonVariant.secondary
                  : PressableButtonVariant.neutral,
              compact: true,
              onPressed: controller.toggleSlowMo,
            ),
            const SizedBox(width: AppSpacing.xs),
            PressableButton(
              label: controller.isPaused ? 'Play' : 'Pause',
              variant: controller.isPaused
                  ? PressableButtonVariant.primary
                  : PressableButtonVariant.neutral,
              compact: true,
              onPressed: controller.togglePause,
            ),
          ],
        );
      },
    );
  }
}

class _DrinkAndBotBar extends StatelessWidget {
  const _DrinkAndBotBar({required this.controller});

  final SimLabController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  for (final preset in LiquidSpec.presets) ...<Widget>[
                    PressableButton(
                      key: Key('sim_drink_${preset.id}'),
                      label: preset.name,
                      variant: controller.spec.id == preset.id
                          ? PressableButtonVariant.primary
                          : PressableButtonVariant.neutral,
                      compact: true,
                      onPressed: () => controller.selectSpec(preset),
                    ),
                    if (preset != LiquidSpec.presets.last)
                      const SizedBox(width: AppSpacing.xs),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 4),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  for (final cup in GlassShapeSpec.all) ...<Widget>[
                    PressableButton(
                      key: Key('sim_cup_${cup.id}'),
                      label: cup.name,
                      variant: controller.cupShape == cup.shape
                          ? PressableButtonVariant.secondary
                          : PressableButtonVariant.neutral,
                      compact: true,
                      onPressed: () => controller.selectCup(cup.shape),
                    ),
                    if (cup != GlassShapeSpec.all.last)
                      const SizedBox(width: AppSpacing.xs),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 4),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  for (final tray in TraySpec.presets) ...<Widget>[
                    PressableButton(
                      key: Key('sim_tray_${tray.id}'),
                      label: tray.name.replaceFirst(' Tray', ''),
                      variant: controller.traySpec.id == tray.id
                          ? PressableButtonVariant.secondary
                          : PressableButtonVariant.neutral,
                      compact: true,
                      onPressed: () => controller.selectTray(tray),
                    ),
                    if (tray != TraySpec.presets.last)
                      const SizedBox(width: AppSpacing.xs),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: <Widget>[
                Expanded(
                  child: PressableButton(
                    label: 'Refill',
                    icon: Icons.refresh_rounded,
                    variant: PressableButtonVariant.secondary,
                    compact: true,
                    onPressed: controller.resetLiquid,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: PressableButton(
                    key: const Key('bot_play_button'),
                    label: controller.botPlayEnabled ? 'Bot: ON' : 'Bot Play',
                    icon: Icons.smart_toy_rounded,
                    variant: controller.botPlayEnabled
                        ? PressableButtonVariant.secondary
                        : PressableButtonVariant.neutral,
                    compact: true,
                    onPressed: controller.toggleBotPlay,
                  ),
                ),
              ],
            ),
            if (controller.botPlayEnabled) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: <Widget>[
                  const Text('BOT SKILL:', style: AppTypography.label),
                  const SizedBox(width: AppSpacing.xs),
                  for (final skill in BotSkill.values) ...<Widget>[
                    Expanded(
                      child: PressableButton(
                        key: Key('bot_skill_${skill.name}'),
                        label:
                            skill.name[0].toUpperCase() +
                            skill.name.substring(1),
                        variant: controller.botSkill == skill
                            ? PressableButtonVariant.secondary
                            : PressableButtonVariant.neutral,
                        compact: true,
                        onPressed: () => controller.setBotSkill(skill),
                      ),
                    ),
                    if (skill != BotSkill.expert)
                      const SizedBox(width: AppSpacing.xs),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _MetricsBar extends StatelessWidget {
  const _MetricsBar({required this.controller});

  final SimLabController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final sim = controller.sim;
        final tray = controller.trayState;
        final remainPct = (sim.remainingFraction * 100.0).toStringAsFixed(1);
        final trayDeg = (tray.angle * 180.0 / math.pi).toStringAsFixed(1);
        final paceStr = tray.paceMultiplier.toStringAsFixed(2);
        final periodStr = controller.theoreticalPeriodSeconds.toStringAsFixed(
          2,
        );

        return Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs + 2,
          ),
          decoration: BoxDecoration(
            color: AppColors.warmSand,
            borderRadius: BorderRadius.circular(AppRadii.chip),
            border: Border.all(color: AppColors.ink, width: 2.0),
          ),
          child: Row(
            children: <Widget>[
              _MetricCell(
                key: const Key('sim_metric_remaining'),
                label: 'LEFT',
                value: '$remainPct%',
              ),
              _MetricCell(
                key: const Key('sim_metric_tray_angle'),
                label: 'TRAY°',
                value: '${tray.angle >= 0 ? '+' : ''}$trayDeg°',
              ),
              _MetricCell(
                key: const Key('sim_metric_pace'),
                label: 'PACE',
                value: '${paceStr}x',
              ),
              _MetricCell(
                key: const Key('sim_metric_sips'),
                label: 'SIPS',
                value: '${tray.sneakySipCount}',
              ),
              _MetricCell(
                key: const Key('sim_metric_period'),
                label: 'T (TH)',
                value: '${periodStr}s',
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MetricCell extends StatelessWidget {
  const _MetricCell({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: AppTypography.label.copyWith(fontSize: 10),
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            value,
            style: AppTypography.telemetrySub.copyWith(
              color: AppColors.ink,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _ImpulseButtonsRow extends StatelessWidget {
  const _ImpulseButtonsRow({required this.controller});

  final SimLabController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final sipAllowed =
            controller.sim.remainingFraction > AssistConfig.emergencySipMinFill;
        final sipButton = _EmergencySipHoldButton(
          key: const Key('sim_emergency_sip_button'),
          enabled: sipAllowed,
          active: controller.emergencySipHeld,
          onHoldChanged: controller.setEmergencySipHeld,
        );

        final actionButtons = <Widget>[
          Expanded(
            child: PressableButton(
              key: const Key('sim_bump_button'),
              label: 'Bump (Y)',
              icon: Icons.vertical_align_top_rounded,
              variant: PressableButtonVariant.primary,
              compact: true,
              onPressed: controller.triggerBump,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: PressableButton(
              key: const Key('sim_shove_button'),
              label: 'Shove (X)',
              icon: Icons.swap_horiz_rounded,
              variant: PressableButtonVariant.danger,
              compact: true,
              onPressed: controller.triggerShove,
            ),
          ),
        ];

        final leftMirrored = controller.assist.leftHandMirror;
        return Row(
          children: leftMirrored
              ? <Widget>[
                  sipButton,
                  const SizedBox(width: AppSpacing.xs),
                  ...actionButtons,
                ]
              : <Widget>[
                  ...actionButtons,
                  const SizedBox(width: AppSpacing.xs),
                  sipButton,
                ],
        );
      },
    );
  }
}

class _EmergencySipHoldButton extends StatelessWidget {
  const _EmergencySipHoldButton({
    super.key,
    required this.enabled,
    required this.active,
    required this.onHoldChanged,
  });

  final bool enabled;
  final bool active;
  final ValueChanged<bool> onHoldChanged;

  @override
  Widget build(BuildContext context) {
    final bg = !enabled
        ? AppColors.warmSand
        : (active ? AppColors.coastalTeal : AppColors.amberGlow);
    final fg = !enabled
        ? AppColors.inkMuted
        : (active ? AppColors.cardWhite : AppColors.ink);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => onHoldChanged(true) : null,
      onTapUp: (_) => onHoldChanged(false),
      onTapCancel: () => onHoldChanged(false),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadii.button),
          border: Border.all(color: AppColors.ink, width: 2.5),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: enabled ? AppColors.chaiGoldDark : AppColors.outlineMuted,
              offset: Offset(0, active ? 1.0 : UiConfig.buttonLipDepth),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm + 2,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.local_cafe_rounded, size: 15, color: fg),
              const SizedBox(width: 4),
              Text(
                active ? 'Sipping...' : 'Hold Sip',
                style: AppTypography.button.copyWith(color: fg, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TunerSlidersPanel extends StatelessWidget {
  const _TunerSlidersPanel({required this.controller});

  final SimLabController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final fallbackMsg = controller.fallbackMessage;
        return Container(
          decoration: BoxDecoration(
            color: AppColors.cardWhite,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: AppColors.ink, width: 2.5),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadii.card - 2),
            child: ListView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              children: <Widget>[
                if (fallbackMsg != null) ...<Widget>[
                  Container(
                    key: const Key('sim_fallback_banner'),
                    margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.amberGlow.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(AppRadii.chip),
                      border: Border.all(color: AppColors.ink, width: 1.5),
                    ),
                    child: Text(
                      fallbackMsg,
                      style: AppTypography.label.copyWith(color: AppColors.ink),
                    ),
                  ),
                ],
                Text(
                  controller.spec.flavorText,
                  style: AppTypography.label.copyWith(color: AppColors.ink),
                ),
                const SizedBox(height: AppSpacing.xs),
                if (controller.isDebugSource) ...<Widget>[
                  _ParamSlider(
                    sliderKey: const Key('sim_roll_slider'),
                    label: 'Player Roll (A/D or ←/→)',
                    valueText:
                        '${controller.rawRollRad.toStringAsFixed(2)} rad',
                    value: controller.rawRollRad,
                    min: -TiltConfig.maxDebugRollRad,
                    max: TiltConfig.maxDebugRollRad,
                    onChanged: controller.setDebugRoll,
                  ),
                  _ParamSlider(
                    sliderKey: const Key('sim_pitch_slider'),
                    label: 'Walk Pitch (W/S or ↑/↓)',
                    valueText:
                        '${controller.rawPitchRad.toStringAsFixed(2)} rad',
                    value: controller.rawPitchRad,
                    min: -TiltConfig.maxDebugPitchRad,
                    max: TiltConfig.maxDebugPitchRad,
                    onChanged: controller.setDebugPitch,
                  ),
                ],
                _ParamSlider(
                  sliderKey: const Key('sim_wind_slider'),
                  label: 'Wind Torque (Disturbance)',
                  valueText:
                      '${controller.windTorque.toStringAsFixed(1)} rad/s²',
                  value: controller.windTorque,
                  min: -18.0,
                  max: 18.0,
                  onChanged: controller.setWindTorque,
                ),
                _ParamSlider(
                  sliderKey: const Key('sim_gscale_slider'),
                  label: 'Gravity Scale (gScale)',
                  valueText: controller.gScale.toStringAsFixed(2),
                  value: controller.gScale,
                  min: 0.02,
                  max: 1.00,
                  onChanged: controller.setGScale,
                ),
                _ParamSlider(
                  sliderKey: const Key('sim_fill_slider'),
                  label: 'Initial Fill',
                  valueText:
                      '${(controller.initialFillFraction * 100).round()}%',
                  value: controller.initialFillFraction,
                  min: 0.10,
                  max: 0.98,
                  onChanged: controller.setInitialFillFraction,
                ),
                _ParamSlider(
                  sliderKey: const Key('sim_columns_slider'),
                  label: 'Columns (N)',
                  valueText: '${controller.columns}',
                  value: controller.columns.toDouble(),
                  min: LiquidSimConfig.minColumns.toDouble(),
                  max: LiquidSimConfig.maxColumns.toDouble(),
                  divisions:
                      LiquidSimConfig.maxColumns - LiquidSimConfig.minColumns,
                  onChanged: (v) => controller.setColumns(v.round()),
                ),
                _ParamSlider(
                  sliderKey: const Key('sim_damping_slider'),
                  label: 'Damping',
                  valueText: controller.damping.toStringAsFixed(2),
                  value: controller.damping,
                  min: 0.0,
                  max: 3.0,
                  onChanged: controller.setDamping,
                ),
                _ParamSlider(
                  sliderKey: const Key('sim_viscosity_slider'),
                  label: 'Viscosity',
                  valueText: controller.viscosity.toStringAsFixed(5),
                  value: controller.viscosity,
                  min: 0.0,
                  max: 0.0020,
                  onChanged: controller.setViscosity,
                ),
                _ParamSlider(
                  sliderKey: const Key('sim_foam_gain_slider'),
                  label: 'Foam Gain',
                  valueText: controller.foamGain.toStringAsFixed(2),
                  value: controller.foamGain,
                  min: 0.0,
                  max: 2.5,
                  onChanged: controller.setFoamGain,
                ),
                _ParamSlider(
                  sliderKey: const Key('sim_foam_decay_slider'),
                  label: 'Foam Decay',
                  valueText: controller.foamDecay.toStringAsFixed(2),
                  value: controller.foamDecay,
                  min: 0.05,
                  max: 3.0,
                  onChanged: controller.setFoamDecay,
                ),
                _ParamSlider(
                  sliderKey: const Key('sim_fizz_slider'),
                  label: 'Fizz',
                  valueText: controller.fizz.toStringAsFixed(2),
                  value: controller.fizz,
                  min: 0.0,
                  max: 1.0,
                  onChanged: controller.setFizz,
                ),
                _ParamSlider(
                  sliderKey: const Key('sim_width_slider'),
                  label: 'Glass Width (L)',
                  valueText:
                      '${(controller.widthMeters * 100).toStringAsFixed(1)} cm',
                  value: controller.widthMeters,
                  min: 0.05,
                  max: 0.16,
                  onChanged: controller.setWidthMeters,
                ),
                _ParamSlider(
                  sliderKey: const Key('sim_rim_height_slider'),
                  label: 'Rim Height',
                  valueText:
                      '${(controller.rimHeightMeters * 100).toStringAsFixed(1)} cm',
                  value: controller.rimHeightMeters,
                  min: 0.08,
                  max: 0.20,
                  onChanged: controller.setRimHeightMeters,
                ),
                _ParamSlider(
                  sliderKey: const Key('sim_bump_accel_slider'),
                  label: 'Bump Y-Jolt',
                  valueText:
                      '${controller.bumpAccelMagnitude.toStringAsFixed(1)} m/s²',
                  value: controller.bumpAccelMagnitude,
                  min: 2.0,
                  max: 40.0,
                  onChanged: controller.setBumpAccelMagnitude,
                ),
                _ParamSlider(
                  sliderKey: const Key('sim_shove_accel_slider'),
                  label: 'Shove X-Impulse',
                  valueText:
                      '${controller.shoveAccelMagnitude.toStringAsFixed(1)} m/s²',
                  value: controller.shoveAccelMagnitude,
                  min: 1.0,
                  max: 25.0,
                  onChanged: controller.setShoveAccelMagnitude,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ParamSlider extends StatelessWidget {
  const _ParamSlider({
    required this.sliderKey,
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
  });

  final Key sliderKey;
  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final int? divisions;

  @override
  Widget build(BuildContext context) {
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
            Text(valueText, style: AppTypography.telemetrySub),
          ],
        ),
        SizedBox(
          height: 28,
          child: Slider(
            key: sliderKey,
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
