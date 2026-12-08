import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/game/hello_glass_controller.dart';
import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/main.dart';
import 'package:dont_spill/render/glass_painter.dart';
import 'package:dont_spill/render/liquid_painter.dart';
import 'package:dont_spill/render/particles.dart';
import 'package:dont_spill/sim/liquid_sim.dart';
import 'package:dont_spill/sim/liquid_spec.dart';
import 'package:dont_spill/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GlassPainter golden tests (4 shapes x 3 fill levels)', () {
    const fillLevels = <double>[0.25, 0.55, 0.85];
    final drinkByShape = <GlassShape, LiquidSpec>{
      GlassShape.tumbler: LiquidSpec.water,
      GlassShape.mug: LiquidSpec.chai,
      GlassShape.tallGlass: LiquidSpec.soda,
      GlassShape.wideBowl: LiquidSpec.mangoJuice,
      GlassShape.paperCup: LiquidSpec.honeyTea,
    };

    for (final shape in GlassShape.values) {
      for (final fill in fillLevels) {
        final fillPct = (fill * 100).round();
        testWidgets(
          'matches golden for ${shape.name} at $fillPct% fill',
          (tester) async {
            tester.view.physicalSize = const Size(240, 300);
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

            final spec = drinkByShape[shape]!;
            final sim = LiquidSim.fromShape(
              shape: shape,
              spec: spec,
              qualityTier: QualityTier.medium,
              initialFillFraction: fill,
            );
            // Slight realistic tilt on 85% fill for crisp meniscus readability.
            final angle = fill >= 0.80 ? 0.14 : 0.0;
            for (var s = 0; s < 60; s++) {
              sim.step(dt: 1.0 / 120.0, trayAngle: angle);
            }

            final particles = ParticleSystem(
              qualityTier: QualityTier.medium,
              seed: 9,
            );
            for (var s = 0; s < 40; s++) {
              particles.step(
                dt: 1.0 / 120.0,
                sim: sim,
                spec: spec,
                trayAngle: angle,
                glassWidthPx: 90.0,
                rimHeightPx: 140.0,
                floorY: 45.0,
              );
            }

            final key = GlobalKey();
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.build(),
                debugShowCheckedModeBanner: false,
                home: Scaffold(
                  backgroundColor: AppColors.sunlitCream,
                  body: RepaintBoundary(
                    key: key,
                    child: Container(
                      width: 240,
                      height: 300,
                      color: AppColors.sunlitCream,
                      child: CustomPaint(
                        painter: DrinkScenePainter(
                          shape: shape,
                          spec: spec,
                          heights: sim.heights,
                          foam: sim.foam,
                          trayAngleRad: angle,
                          sloshEnergy: sim.sloshEnergy,
                          nearRimRatio: sim.nearRimRatio,
                          totalSpilled: sim.totalSpilled,
                          rimVolume: sim.rimVolume,
                          timeSeconds: 0.5,
                          qualityTier: QualityTier.medium,
                          liquidPainter: LiquidPainter(),
                          particles: particles,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();

            await expectLater(
              find.byKey(key),
              matchesGoldenFile('goldens/${shape.name}_$fillPct.png'),
            );
          },
        );
      }
    }
  });

  group('RenderGalleryScreen navigation & controls', () {
    testWidgets(
      'opens Render Lab from Hello Glass and renders 0/15/30/-30 angles and tiers',
      (tester) async {
        tester.view.physicalSize = const Size(412, 892);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final debugTilt = DebugTiltSource();
        await tester.pumpWidget(
          DontSpillApp(
            entryMode: AppEntryMode.homeDirect,
            controllerFactory: () => HelloGlassController(
              tiltSource: debugTilt,
              wakelockToggler: (_) async {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(find.byKey(const Key('home_dev_labs_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byKey(const Key('open_render_lab_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byKey(const Key('render_lab_title')), findsOneWidget);
        expect(find.byKey(const Key('angle_card_0')), findsOneWidget);
        expect(find.byKey(const Key('angle_card_15')), findsOneWidget);
        expect(find.byKey(const Key('angle_card_30')), findsOneWidget);
        expect(find.byKey(const Key('angle_card_-30')), findsOneWidget);

        // Switch drinks, shapes, and quality tiers cleanly.
        await tester.tap(find.text('Chai'));
        await tester.pump();
        await tester.tap(find.text('Mug'));
        await tester.pump();
        await tester.tap(find.byKey(const Key('tier_low_button')));
        await tester.pump();

        // Force shader fail fallback toggle works cleanly.
        await tester.tap(find.byKey(const Key('force_shader_fail_button')));
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Shader: Forced Fail'), findsOneWidget);

        await tester.tap(find.text('Back'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const Key('home_screen')), findsOneWidget);
      },
    );
  });
}
