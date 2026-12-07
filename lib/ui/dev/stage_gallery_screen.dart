import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/config.dart';
import '../../game/player_settings.dart';
import '../../game/stage_gallery_controller.dart';
import '../../render/customer_painter.dart';
import '../../render/stage_painter.dart';
import '../../sim/character_state.dart';
import '../theme.dart';

/// Developer gallery & simulation verifier for all 6 side-scrolling worlds,
/// Baraka's expressions/skins/walk cycle, all 6 customer personalities/reactions,
/// camera follow/tension zoom, and per-tier frame paint benchmarks.
class StageGalleryScreen extends StatelessWidget {
  /// Creates the Stage Lab screen with optional injected controller factory.
  const StageGalleryScreen({super.key, this.controllerFactory});

  final StageGalleryController Function()? controllerFactory;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<PlayerSettings>();

    return ChangeNotifierProvider<StageGalleryController>(
      create: (_) {
        final ctrl =
            controllerFactory?.call() ??
            StageGalleryController(
              initialCalibration: settings.calibration,
              initialAssist: settings.assist,
            );
        unawaited(ctrl.start());
        return ctrl;
      },
      child: _StageGalleryBody(settings: settings),
    );
  }
}

class _StageGalleryBody extends StatefulWidget {
  const _StageGalleryBody({required this.settings});

  final PlayerSettings settings;

  @override
  State<_StageGalleryBody> createState() => _StageGalleryBodyState();
}

class _StageGalleryBodyState extends State<_StageGalleryBody> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'StageLabKeys');

  @override
  void didUpdateWidget(covariant _StageGalleryBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    context.read<StageGalleryController>().updatePlayerSettings(
      calibration: widget.settings.calibration,
      assist: widget.settings.assist,
    );
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.read<StageGalleryController>();

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: controller.handleKeyEvent,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: UiConfig.maxPortraitStageWidth,
              ),
              child: AnimatedBuilder(
                animation: controller,
                builder: (context, _) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _StageHeader(controller: controller),
                        const SizedBox(height: AppSpacing.xs),
                        _WorldSelectorStrip(controller: controller),
                        const SizedBox(height: AppSpacing.xs),
                        Expanded(
                          flex: 5,
                          child: _StageCanvasCard(controller: controller),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        _TelemetryAndBenchStrip(controller: controller),
                        const SizedBox(height: AppSpacing.xs),
                        Expanded(
                          flex: 4,
                          child: _CharacterAndCustomerControls(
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
    );
  }
}

class _StageHeader extends StatelessWidget {
  const _StageHeader({required this.controller});

  final StageGalleryController controller;

  @override
  Widget build(BuildContext context) {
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
            'Stage Lab',
            key: Key('stage_lab_title'),
            style: AppTypography.displayTitle,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        PressableButton(
          key: const Key('stage_walk30_button'),
          label: '30s W1',
          icon: Icons.directions_walk_rounded,
          variant: controller.isScripted30sWalk
              ? PressableButtonVariant.secondary
              : PressableButtonVariant.primary,
          compact: true,
          onPressed: controller.restartWorld1Walk30s,
        ),
        const SizedBox(width: AppSpacing.xs),
        PressableButton(
          key: const Key('stage_bump_button'),
          label: 'Bump',
          variant: PressableButtonVariant.danger,
          compact: true,
          onPressed: controller.triggerBump,
        ),
      ],
    );
  }
}

class _WorldSelectorStrip extends StatelessWidget {
  const _WorldSelectorStrip({required this.controller});

  final StageGalleryController controller;

  @override
  Widget build(BuildContext context) {
    final worlds = controller.worlds;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (var i = 0; i < worlds.length; i++) ...<Widget>[
            PressableButton(
              key: Key('stage_world_${worlds[i].id}'),
              label: '${worlds[i].worldNumber}. ${worlds[i].name}',
              variant: controller.worldIndex == i
                  ? PressableButtonVariant.primary
                  : PressableButtonVariant.neutral,
              compact: true,
              onPressed: () => controller.selectWorld(i),
            ),
            if (i != worlds.length - 1) const SizedBox(width: AppSpacing.xs),
          ],
        ],
      ),
    );
  }
}

class _StageCanvasCard extends StatelessWidget {
  const _StageCanvasCard({required this.controller});

  final StageGalleryController controller;

  @override
  Widget build(BuildContext context) {
    final world = controller.currentWorld;
    final foregroundPainter = StageForegroundPainter(
      walk: controller.walkState,
      trayAngleRad: controller.renderTrayAngleRad,
      expression: controller.effectiveExpression,
      skin: controller.currentSkin,
      glassShape: controller.glassShape,
      liquidSpec: controller.drinkSpec,
      heights: controller.renderHeights,
      foam: controller.renderFoam,
      sloshEnergy: controller.sim.sloshEnergy,
      nearRimRatio: controller.sim.nearRimRatio,
      totalSpilled: controller.sim.totalSpilled,
      rimVolume: controller.sim.rimVolume,
      timeSeconds: controller.timeSeconds,
      qualityTier: controller.qualityTier,
      liquidPainter: controller.liquidPainter,
      shaderCache: controller.shaderCache,
      particles: controller.particles,
      customerArchetype: controller.customerArchetype,
      customerReaction: controller.effectiveReaction,
      characterScreenOffsetX: 0.0,
      customerDistancePx: controller.customerDistancePx,
    );

    return Container(
      key: const Key('stage_viewport_card'),
      decoration: BoxDecoration(
        color: Color(world.palette.skyTopArgb),
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.ink, width: 3.0),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          StageViewport(
            world: world,
            cameraWorldX: controller.cameraState.worldX,
            cameraZoom: controller.cameraState.zoom,
            qualityTier: controller.qualityTier,
            ambientSystem: controller.ambientSystem,
            timeSeconds: controller.timeSeconds,
            foregroundPainter: foregroundPainter,
          ),
          // Top stage status pill.
          Positioned(
            top: AppSpacing.xs + 2,
            left: AppSpacing.sm,
            right: AppSpacing.sm,
            child: Row(
              children: <Widget>[
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.cardWhite.withValues(alpha: 0.90),
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      border: Border.all(color: AppColors.ink, width: 1.8),
                    ),
                    child: Text(
                      'W${world.worldNumber}: ${world.name}',
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.label.copyWith(color: AppColors.ink),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.tealMist.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    border: Border.all(color: AppColors.ink, width: 1.8),
                  ),
                  child: Text(
                    '${controller.walkElapsedSeconds.toStringAsFixed(1)}s / 30s',
                    key: const Key('stage_walk_timer'),
                    style: AppTypography.label.copyWith(color: AppColors.ink),
                  ),
                ),
              ],
            ),
          ),
          // Bottom-right Customer Reaction bubble badge.
          Positioned(
            right: AppSpacing.sm,
            bottom: AppSpacing.xs + 2,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: AppColors.cardWhite.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(AppRadii.chip),
                border: Border.all(color: AppColors.ink, width: 2.0),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    width: 34,
                    height: 36,
                    child: CustomPaint(
                      painter: CustomerPainter(
                        archetype: controller.customerArchetype,
                        reaction: controller.effectiveReaction,
                        timeSeconds: controller.timeSeconds,
                        showTable: false,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        controller.customerArchetype.displayName,
                        style: AppTypography.label.copyWith(
                          color: AppColors.ink,
                          fontSize: 10,
                        ),
                      ),
                      Text(
                        controller.customerArchetype.reactionLine(
                          controller.effectiveReaction,
                        ),
                        style: AppTypography.body.copyWith(fontSize: 11),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TelemetryAndBenchStrip extends StatelessWidget {
  const _TelemetryAndBenchStrip({required this.controller});

  final StageGalleryController controller;

  @override
  Widget build(BuildContext context) {
    final bench = controller.tierBenchmarkMs;
    final fillPct = (controller.sim.remainingFraction * 100.0).toStringAsFixed(0);
    final zoomStr = controller.cameraState.zoom.toStringAsFixed(2);
    final trayDeg = (controller.renderTrayAngleRad * 180.0 / math.pi).toStringAsFixed(1);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs + 2,
      ),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(AppRadii.chip),
        border: Border.all(color: AppColors.ink, width: 2.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: AppSpacing.sm,
            runSpacing: 2,
            children: <Widget>[
              Text('Fill: $fillPct%', style: AppTypography.label),
              Text('Steps: ${controller.walkState.stepCount}', style: AppTypography.label),
              Text('Tray: $trayDeg°', style: AppTypography.label),
              Text('Zoom: ${zoomStr}x', style: AppTypography.label),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            'W1 Paint/Tier — High: ${bench[QualityTier.high]?.toStringAsFixed(2) ?? "-"} ms  |  '
            'Med: ${bench[QualityTier.medium]?.toStringAsFixed(2) ?? "-"} ms  |  '
            'Low: ${bench[QualityTier.low]?.toStringAsFixed(2) ?? "-"} ms',
            key: const Key('stage_bench_readout'),
            style: AppTypography.label.copyWith(color: AppColors.inkMuted, fontSize: 11),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _CharacterAndCustomerControls extends StatelessWidget {
  const _CharacterAndCustomerControls({required this.controller});

  final StageGalleryController controller;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.zero,
      children: <Widget>[
        // Row 1: Quality Tier + Skin + Bot Walk + Bench
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              for (final tier in QualityTier.values) ...<Widget>[
                PressableButton(
                  key: Key('stage_tier_${tier.name}'),
                  label: tier.name.toUpperCase(),
                  variant: controller.qualityTier == tier
                      ? PressableButtonVariant.secondary
                      : PressableButtonVariant.neutral,
                  compact: true,
                  onPressed: () => controller.selectQualityTier(tier),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              PressableButton(
                key: const Key('stage_skin_button'),
                label: 'Skin: ${controller.currentSkin.name}',
                variant: PressableButtonVariant.primary,
                compact: true,
                onPressed: controller.cycleSkin,
              ),
              const SizedBox(width: AppSpacing.xs),
              PressableButton(
                key: const Key('stage_bot_toggle'),
                label: controller.isBotWalkEnabled ? 'Bot Walk: ON' : 'Manual',
                variant: controller.isBotWalkEnabled
                    ? PressableButtonVariant.secondary
                    : PressableButtonVariant.neutral,
                compact: true,
                onPressed: controller.toggleBotWalk,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),

        // Row 2: Baraka Expression Overrides
        const Text('BARAKA EXPRESSION', style: AppTypography.label),
        const SizedBox(height: 3),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              PressableButton(
                key: const Key('stage_expression_auto'),
                label: 'Auto',
                variant: controller.expressionOverride == null
                    ? PressableButtonVariant.secondary
                    : PressableButtonVariant.neutral,
                compact: true,
                onPressed: () => controller.setExpressionOverride(null),
              ),
              const SizedBox(width: AppSpacing.xs),
              for (final expr in WaiterExpression.values) ...<Widget>[
                PressableButton(
                  key: Key('stage_expression_${expr.name}'),
                  label: expr.name[0].toUpperCase() + expr.name.substring(1),
                  variant: controller.expressionOverride == expr
                      ? PressableButtonVariant.primary
                      : PressableButtonVariant.neutral,
                  compact: true,
                  onPressed: () => controller.setExpressionOverride(expr),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),

        // Row 3: Customer Archetypes
        const Text('CUSTOMERS (6 PERSONALITIES)', style: AppTypography.label),
        const SizedBox(height: 3),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: <Widget>[
            for (final cust in CustomerArchetype.values)
              PressableButton(
                key: Key('stage_customer_${cust.name}'),
                label: cust.displayName,
                variant: controller.customerArchetype == cust
                    ? PressableButtonVariant.secondary
                    : PressableButtonVariant.neutral,
                compact: true,
                onPressed: () => controller.selectCustomer(cust),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),

        // Row 4: Customer Reaction States
        const Text('DELIVERY REACTION PREVIEW', style: AppTypography.label),
        const SizedBox(height: 3),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: <Widget>[
            PressableButton(
              key: const Key('stage_reaction_auto'),
              label: 'Live %',
              variant: controller.reactionOverride == null
                  ? PressableButtonVariant.secondary
                  : PressableButtonVariant.neutral,
              compact: true,
              onPressed: () => controller.setReactionOverride(null),
            ),
            for (final react in CustomerReaction.values)
              PressableButton(
                key: Key('stage_reaction_${react.name}'),
                label: react.label,
                variant: controller.reactionOverride == react
                    ? PressableButtonVariant.primary
                    : PressableButtonVariant.neutral,
                compact: true,
                onPressed: () => controller.setReactionOverride(react),
              ),
          ],
        ),

        if (controller.isDebugSource && !controller.isBotWalkEnabled) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: <Widget>[
              const Text('MANUAL ROLL:', style: AppTypography.label),
              Expanded(
                child: Slider(
                  value: controller.tiltSource.currentSample.rollRad.clamp(
                    -TiltConfig.maxDebugRollRad,
                    TiltConfig.maxDebugRollRad,
                  ),
                  min: -TiltConfig.maxDebugRollRad,
                  max: TiltConfig.maxDebugRollRad,
                  onChanged: controller.setDebugRoll,
                ),
              ),
              PressableButton(
                label: 'Reset',
                variant: PressableButtonVariant.neutral,
                compact: true,
                onPressed: controller.resetTilt,
              ),
            ],
          ),
        ],
      ],
    );
  }
}
