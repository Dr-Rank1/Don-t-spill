import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/config.dart';
import '../../game/render_gallery_controller.dart';
import '../../render/glass_painter.dart';
import '../../sim/liquid_spec.dart';
import '../../sim/tray_spec.dart';
import '../theme.dart';

/// Developer gallery displaying all 4 tray angles (`0`, `15`, `30`, `-30` deg),
/// drinks, glass shapes, quality tiers, shader fallback toggle, and paint timings.
class RenderGalleryScreen extends StatelessWidget {
  /// Creates the Render Lab screen with an optional controller factory for tests.
  const RenderGalleryScreen({super.key, this.controllerFactory});

  /// Optional controller factory used by widget tests.
  final RenderGalleryController Function()? controllerFactory;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<RenderGalleryController>(
      create: (_) {
        final ctrl = controllerFactory?.call() ?? RenderGalleryController();
        unawaited(ctrl.start());
        return ctrl;
      },
      child: const _RenderGalleryBody(),
    );
  }
}

class _RenderGalleryBody extends StatelessWidget {
  const _RenderGalleryBody();

  @override
  Widget build(BuildContext context) {
    final controller = context.read<RenderGalleryController>();

    return Scaffold(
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
                      _GalleryHeader(controller: controller),
                      const SizedBox(height: AppSpacing.xs),
                      _DrinkAndShapeSelectors(controller: controller),
                      const SizedBox(height: AppSpacing.xs),
                      _QualityTierBar(controller: controller),
                      const SizedBox(height: AppSpacing.xs),
                      Expanded(
                        child: _AnglePreviewGrid(controller: controller),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      _BenchmarkPanel(controller: controller),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _GalleryHeader extends StatelessWidget {
  const _GalleryHeader({required this.controller});

  final RenderGalleryController controller;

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
        const SizedBox(width: AppSpacing.sm),
        const Expanded(
          child: Text(
            'Render Lab',
            key: Key('render_lab_title'),
            style: AppTypography.displayTitle,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        PressableButton(
          key: const Key('render_shake_button'),
          label: 'Shake',
          icon: Icons.waves_rounded,
          variant: PressableButtonVariant.primary,
          compact: true,
          onPressed: controller.shakeAll,
        ),
        const SizedBox(width: AppSpacing.xs),
        PressableButton(
          key: const Key('render_reset_button'),
          label: 'Reset',
          variant: PressableButtonVariant.neutral,
          compact: true,
          onPressed: controller.resetAll,
        ),
      ],
    );
  }
}

class _DrinkAndShapeSelectors extends StatelessWidget {
  const _DrinkAndShapeSelectors({required this.controller});

  final RenderGalleryController controller;

  @override
  Widget build(BuildContext context) {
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
                  label: preset.name,
                  variant: controller.spec.id == preset.id
                      ? PressableButtonVariant.primary
                      : PressableButtonVariant.neutral,
                  compact: true,
                  onPressed: () => controller.selectSpec(preset),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              for (final shapeSpec in GlassShapeSpec.all) ...<Widget>[
                PressableButton(
                  label: shapeSpec.name,
                  variant: controller.shape == shapeSpec.shape
                      ? PressableButtonVariant.secondary
                      : PressableButtonVariant.neutral,
                  compact: true,
                  onPressed: () => controller.selectShape(shapeSpec.shape),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              for (final tray in TraySpec.presets) ...<Widget>[
                PressableButton(
                  key: Key('render_tray_${tray.id}'),
                  label: tray.name.replaceFirst(' Tray', ''),
                  variant: controller.tray.id == tray.id
                      ? PressableButtonVariant.secondary
                      : PressableButtonVariant.neutral,
                  compact: true,
                  onPressed: () => controller.selectTray(tray),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _QualityTierBar extends StatelessWidget {
  const _QualityTierBar({required this.controller});

  final RenderGalleryController controller;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (final tier in QualityTier.values) ...<Widget>[
            PressableButton(
              key: Key('tier_${tier.name}_button'),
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
            key: const Key('force_shader_fail_button'),
            label: controller.forceShaderFail
                ? 'Shader: Forced Fail'
                : (controller.isShaderActive
                      ? 'Tier B: Shader ON'
                      : 'Tier A: Fallback'),
            variant: controller.forceShaderFail
                ? PressableButtonVariant.danger
                : PressableButtonVariant.neutral,
            compact: true,
            onPressed: () => unawaited(controller.toggleForceShaderFail()),
          ),
        ],
      ),
    );
  }
}

class _AnglePreviewGrid extends StatelessWidget {
  const _AnglePreviewGrid({required this.controller});

  final RenderGalleryController controller;

  @override
  Widget build(BuildContext context) {
    final slots = controller.slots;
    return GridView.builder(
      itemCount: slots.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: AppSpacing.sm,
        mainAxisSpacing: AppSpacing.sm,
        childAspectRatio: 0.90,
      ),
      itemBuilder: (context, index) {
        final slot = slots[index];
        return _AngleCard(
          key: Key('angle_card_${slot.angleDeg}'),
          controller: controller,
          slot: slot,
        );
      },
    );
  }
}

class _AngleCard extends StatelessWidget {
  const _AngleCard({
    super.key,
    required this.controller,
    required this.slot,
  });

  final RenderGalleryController controller;
  final AnglePreviewSlot slot;

  @override
  Widget build(BuildContext context) {
    final remainPct = (slot.sim.remainingFraction * 100.0).toStringAsFixed(0);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.ink, width: 2.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  '${slot.angleDeg >= 0 ? '+' : ''}${slot.angleDeg}°',
                  style: AppTypography.cardTitle,
                ),
                Text(
                  '$remainPct% left',
                  style: AppTypography.telemetrySub.copyWith(fontSize: 11),
                ),
              ],
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(AppRadii.card - 3),
              ),
              child: CustomPaint(
                painter: _TimedDrinkScenePainter(
                  controller: controller,
                  slot: slot,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TimedDrinkScenePainter extends CustomPainter {
  _TimedDrinkScenePainter({
    required this.controller,
    required this.slot,
  }) : _inner = DrinkScenePainter(
         shape: controller.shape,
         spec: controller.spec,
         heights: slot.sim.heights,
         foam: slot.sim.foam,
         trayAngleRad: slot.angleRad,
         sloshEnergy: slot.sim.sloshEnergy,
         nearRimRatio: slot.sim.nearRimRatio,
         totalSpilled: slot.sim.totalSpilled,
         rimVolume: slot.sim.rimVolume,
         timeSeconds: controller.elapsedSeconds,
         qualityTier: controller.qualityTier,
         liquidPainter: slot.liquidPainter,
         tray: controller.tray,
         iceSim: slot.sim.iceSim,
         cherryAttached: slot.sim.cherryAttached,
         cherryXNorm: slot.sim.cherryXNorm,
         cherryYFrac: slot.sim.cherryYFrac,
         cherryAngleRad: slot.sim.cherryAngleRad,
         shaderCache: controller.shaderCache,
         particles: slot.particles,
         forceTierA: controller.forceShaderFail,
       ),
       super(repaint: controller);

  final RenderGalleryController controller;
  final AnglePreviewSlot slot;
  final DrinkScenePainter _inner;

  @override
  void paint(Canvas canvas, Size size) {
    final sw = Stopwatch()..start();
    _inner.paint(canvas, size);
    sw.stop();
    if (slot.angleDeg == 0) {
      controller.recordLivePaintStats(sw.elapsedMicroseconds, size);
    }
  }

  @override
  bool shouldRepaint(covariant _TimedDrinkScenePainter oldDelegate) => true;
}

class _BenchmarkPanel extends StatelessWidget {
  const _BenchmarkPanel({required this.controller});

  final RenderGalleryController controller;

  @override
  Widget build(BuildContext context) {
    final stats = controller.benchmarkResults;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs + 2,
      ),
      decoration: BoxDecoration(
        color: AppColors.warmSand,
        borderRadius: BorderRadius.circular(AppRadii.chip),
        border: Border.all(color: AppColors.ink, width: 2.0),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'PAINT TIME LOG (live ${controller.lastLivePaintMs.toStringAsFixed(2)} ms)',
                  style: AppTypography.label.copyWith(color: AppColors.ink),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              PressableButton(
                key: const Key('run_benchmark_button'),
                label: 'Re-Time',
                variant: PressableButtonVariant.neutral,
                compact: true,
                onPressed: () {
                  controller.runTierBenchmark();
                  controller.shakeAll();
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: <Widget>[
              for (final tier in QualityTier.values)
                Expanded(
                  child: _TierTimingCell(
                    tier: tier,
                    stat: stats[tier],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TierTimingCell extends StatelessWidget {
  const _TierTimingCell({required this.tier, required this.stat});

  final QualityTier tier;
  final TierPaintStats? stat;

  @override
  Widget build(BuildContext context) {
    final label = '${tier.name.toUpperCase()}${stat?.usedShader == true ? ' (B)' : ' (A)'}';
    final msText = stat == null
        ? '--'
        : '${stat!.avgMs.toStringAsFixed(2)}ms';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          style: AppTypography.label.copyWith(fontSize: 10),
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          msText,
          style: AppTypography.telemetrySub.copyWith(
            color: AppColors.ink,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}
