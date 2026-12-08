import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/data/world_spec.dart';
import 'package:dont_spill/game/hello_glass_controller.dart';
import 'package:dont_spill/game/player_settings.dart';
import 'package:dont_spill/game/stage_gallery_controller.dart';
import 'package:dont_spill/main.dart';
import 'package:dont_spill/render/customer_painter.dart';
import 'package:dont_spill/render/stage_painter.dart';
import 'package:dont_spill/render/waiter_painter.dart';
import 'package:dont_spill/sim/character_state.dart';
import 'package:dont_spill/sim/walk_cycle.dart';
import 'package:dont_spill/ui/dev/stage_gallery_screen.dart';
import 'package:dont_spill/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<WorldSpec> cachedWorlds;
  setUpAll(() async {
    cachedWorlds = await WorldCatalog.loadAll();
  });

  group('Procedural Stage, Baraka & Customer Painters', () {
    testWidgets('WaiterPainter renders all 3 expressions and skins cleanly', (tester) async {
      const skin = WaiterOutfitSkin.coastalLamu;
      for (final expr in WaiterExpression.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(),
            home: Center(
              child: SizedBox(
                width: 240,
                height: 280,
                child: CustomPaint(
                  painter: WaiterPainter(
                    walk: const WalkCycleState(
                      walkPhase: 0.18,
                      worldDistancePx: 250.0,
                      stepCount: 4,
                      hipBobPx: -3.0,
                      squashX: 1.04,
                      squashY: 0.96,
                      footImpactPulse: 0.6,
                    ),
                    trayAngleRad: 0.12,
                    expression: expr,
                    skin: skin,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('CustomerPainter renders all 6 customer personalities across reaction states', (tester) async {
      for (final archetype in CustomerArchetype.values) {
        for (final reaction in CustomerReaction.values) {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.build(),
              home: Center(
                child: SizedBox(
                  width: 180,
                  height: 220,
                  child: CustomPaint(
                    painter: CustomerPainter(
                      archetype: archetype,
                      reaction: reaction,
                      timeSeconds: 1.0,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
        }
      }
      expect(tester.takeException(), isNull);
    });

    for (var i = 0; i < WorldCatalog.worldIds.length; i++) {
      final worldId = WorldCatalog.worldIds[i];
      testWidgets(
        'renders world ${i + 1} ($worldId) mid-walk with Baraka & glass golden',
        (tester) async {
          tester.view.physicalSize = const Size(412, 320);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final worlds = cachedWorlds;
          final ctrl = StageGalleryController(
            initialWorlds: worlds,
            tiltSource: DebugTiltSource(),
            wakelockToggler: (_) async {},
            initialQualityTier: QualityTier.medium,
          );

          ctrl.selectWorld(i);
          ctrl.stepManualSeconds(3.2);
          ctrl.triggerBump();
          ctrl.stepManualSeconds(0.18);

          final world = ctrl.currentWorld;
          final boundaryKey = GlobalKey();
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.build(),
              debugShowCheckedModeBanner: false,
              home: Scaffold(
                body: Center(
                  child: RepaintBoundary(
                    key: boundaryKey,
                    child: SizedBox(
                      width: 412.0,
                      height: 320.0,
                      child: CustomPaint(
                        painter: _CompositeStageGoldenPainter(
                          backdrop: StageBackdropPainter(world: world),
                          parallaxLayers: world.layers
                              .map(
                                (layer) => ParallaxLayerPainter(
                                  layer: layer,
                                  inkArgb: world.palette.inkArgb,
                                  cameraWorldX: ctrl.cameraState.worldX,
                                ),
                              )
                              .toList(growable: false),
                          ground: StageGroundPainter(
                            groundType: world.groundType,
                            palette: world.palette,
                            cameraWorldX: ctrl.cameraState.worldX,
                          ),
                          foreground: StageForegroundPainter(
                            walk: ctrl.walkState,
                            trayAngleRad: ctrl.renderTrayAngleRad,
                            expression: ctrl.effectiveExpression,
                            skin: WaiterOutfitSkin
                                .presets[i % WaiterOutfitSkin.presets.length],
                            glassShape: ctrl.glassShape,
                            liquidSpec: ctrl.drinkSpec,
                            heights: ctrl.renderHeights,
                            foam: ctrl.renderFoam,
                            sloshEnergy: ctrl.sim.sloshEnergy,
                            nearRimRatio: ctrl.sim.nearRimRatio,
                            totalSpilled: ctrl.sim.totalSpilled,
                            rimVolume: ctrl.sim.rimVolume,
                            timeSeconds: ctrl.timeSeconds,
                            qualityTier: ctrl.qualityTier,
                            liquidPainter: ctrl.liquidPainter,
                            particles: ctrl.particles,
                            customerArchetype: world.defaultCustomer,
                            customerReaction: CustomerReaction.delighted,
                            characterScreenOffsetX: 0.0,
                            customerDistancePx: 145.0,
                          ),
                          ambient: AmbientParticlePainter(
                            system: ctrl.ambientSystem,
                            type: world.ambientParticle,
                            palette: world.palette,
                            qualityTier: ctrl.qualityTier,
                            timeSeconds: ctrl.timeSeconds,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          await expectLater(
            find.byKey(boundaryKey),
            matchesGoldenFile('goldens/world_${world.worldNumber}_${world.id}.png'),
          );
          ctrl.dispose();
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }

    test('benchmarks World 1 frame paint timing on each QualityTier', () async {
      final worlds = cachedWorlds;
      final ctrl = StageGalleryController(
        initialWorlds: worlds,
        tiltSource: DebugTiltSource(),
        wakelockToggler: (_) async {},
        initialQualityTier: QualityTier.high,
      );

      ctrl.selectWorld(0);
      final bench = ctrl.runWorld1TierBenchmark(framesPerTier: 30);
      // Printed to verify recorded World 1 per-tier timing numbers cleanly.
      debugPrint(
        'WORLD1_TIER_TIMINGS high=${bench[QualityTier.high]!.toStringAsFixed(3)}ms '
        'medium=${bench[QualityTier.medium]!.toStringAsFixed(3)}ms '
        'low=${bench[QualityTier.low]!.toStringAsFixed(3)}ms',
      );
      expect(bench[QualityTier.high]!, lessThan(20.0));
      expect(bench[QualityTier.medium]!, lessThan(20.0));
      expect(bench[QualityTier.low]!, lessThan(20.0));
      ctrl.dispose();
    });

    testWidgets('StageGalleryScreen opens from Hello Glass, cycles 6 worlds, expressions, customers, and logs World 1 tier timings', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final worlds = cachedWorlds;
      late StageGalleryController stageController;

      await tester.pumpWidget(
        ChangeNotifierProvider<PlayerSettings>(
          create: (_) => PlayerSettings(),
          child: MaterialApp(
            theme: AppTheme.build(),
            home: StageGalleryScreen(
              controllerFactory: () {
                stageController = StageGalleryController(
                  initialWorlds: worlds,
                  tiltSource: DebugTiltSource(),
                  wakelockToggler: (_) async {},
                );
                return stageController;
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('stage_lab_title')), findsOneWidget);
      expect(find.byKey(const Key('stage_viewport_card')), findsOneWidget);

      // Cycle through all 6 worlds.
      for (final w in worlds) {
        final worldBtn = find.byKey(Key('stage_world_${w.id}'));
        await tester.ensureVisible(worldBtn);
        await tester.tap(worldBtn);
        await tester.pump();
        expect(stageController.currentWorld.id, equals(w.id));
      }

      // Switch Baraka expressions & customer personalities.
      final strainBtn = find.byKey(const Key('stage_expression_strain'));
      await tester.ensureVisible(strainBtn);
      await tester.tap(strainBtn);
      await tester.pump();
      expect(stageController.effectiveExpression, equals(WaiterExpression.strain));

      final brideBtn = find.byKey(const Key('stage_customer_divaBride'));
      await tester.ensureVisible(brideBtn);
      await tester.tap(brideBtn);
      await tester.pump();
      expect(stageController.customerArchetype, equals(CustomerArchetype.divaBride));

      // Verify World 1 tier benchmark results are populated for all 3 tiers.
      final bench = stageController.runWorld1TierBenchmark(framesPerTier: 12);
      expect(bench[QualityTier.high], isNotNull);
      expect(bench[QualityTier.medium], isNotNull);
      expect(bench[QualityTier.low], isNotNull);

      // Verify RepaintBoundary wraps stage backdrop, parallax layers, and ground.
      expect(find.byType(RepaintBoundary), findsAtLeastNWidgets(worlds.last.layers.length + 3));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('Hello Glass opens Stage Lab navigation flow cleanly', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        DontSpillApp(
          entryMode: AppEntryMode.homeDirect,
          controllerFactory: () => HelloGlassController(
            tiltSource: DebugTiltSource(),
            wakelockToggler: (_) async {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 40));

      await tester.tap(find.byKey(const Key('home_dev_labs_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('open_stage_lab_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byKey(const Key('stage_lab_title')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}

class _CompositeStageGoldenPainter extends CustomPainter {
  const _CompositeStageGoldenPainter({
    required this.backdrop,
    required this.parallaxLayers,
    required this.ground,
    required this.foreground,
    required this.ambient,
  });

  final StageBackdropPainter backdrop;
  final List<ParallaxLayerPainter> parallaxLayers;
  final StageGroundPainter ground;
  final StageForegroundPainter foreground;
  final AmbientParticlePainter ambient;

  @override
  void paint(Canvas canvas, Size size) {
    backdrop.paint(canvas, size);
    for (final layer in parallaxLayers) {
      layer.paint(canvas, size);
    }
    ground.paint(canvas, size);
    foreground.paint(canvas, size);
    ambient.paint(canvas, size);
  }

  @override
  bool shouldRepaint(covariant _CompositeStageGoldenPainter oldDelegate) => true;
}
