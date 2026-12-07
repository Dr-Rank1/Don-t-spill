import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/game/stage_gallery_controller.dart';
import 'package:dont_spill/sim/character_state.dart';
import 'package:dont_spill/sim/liquid_spec.dart';
import 'package:dont_spill/sim/stage_camera.dart';
import 'package:dont_spill/sim/walk_cycle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WalkCycle & Footfall Impulse Sync', () {
    test('footfalls fire on phase strikes and scale magnitude with pace speed', () {
      final slowWalk = WalkCycle();
      final fastWalk = WalkCycle();
      const dt = 1.0 / 120.0;

      final slowEvents = <FootfallEvent>[];
      final fastEvents = <FootfallEvent>[];

      for (var i = 0; i < 600; i++) {
        final eSlow = slowWalk.step(dt: dt, paceMultiplier: 0.7);
        if (eSlow != null) {
          slowEvents.add(eSlow);
        }
        final eFast = fastWalk.step(dt: dt, paceMultiplier: 1.5);
        if (eFast != null) {
          fastEvents.add(eFast);
        }
      }

      expect(slowEvents.length, equals(slowWalk.state.stepCount));
      expect(fastEvents.length, equals(fastWalk.state.stepCount));
      expect(fastEvents.length, greaterThan(slowEvents.length));

      // Verify exact footfall phase alternation & strike phases (0.0 / 0.5).
      for (var i = 1; i < fastEvents.length; i++) {
        expect(fastEvents[i].isRightFoot, isNot(equals(fastEvents[i - 1].isRightFoot)));
        expect(
          fastEvents[i].walkPhase == 0.0 || fastEvents[i].walkPhase == 0.5,
          isTrue,
        );
      }

      expect(
        fastEvents.first.impulseMagnitude,
        greaterThan(slowEvents.first.impulseMagnitude * 2.0),
      );
    });
  });

  group('StageCamera dynamics', () {
    test('leads ahead of waiter, zooms in on high sloshEnergy, and pulls out at delivery', () {
      final cam = StageCamera();
      const dt = 1.0 / 60.0;

      // Walking briskly with calm drink -> camera leads ahead, zoom near 1.0.
      for (var i = 0; i < 60; i++) {
        cam.step(
          dt: dt,
          characterWorldX: 400.0,
          paceMultiplier: 1.4,
          sloshEnergy: 0.0,
          isDelivery: false,
        );
      }
      expect(cam.state.worldX, greaterThan(445.0));
      expect(cam.state.zoom, closeTo(1.0, 0.03));

      // High slosh tension -> zooms in past 1.08.
      for (var i = 0; i < 90; i++) {
        cam.step(
          dt: dt,
          characterWorldX: 500.0,
          paceMultiplier: 1.0,
          sloshEnergy: 0.95,
          isDelivery: false,
        );
      }
      expect(cam.state.zoom, greaterThan(1.08));

      // Delivery -> smoothly pulls out below 0.90.
      for (var i = 0; i < 90; i++) {
        cam.step(
          dt: dt,
          characterWorldX: 500.0,
          paceMultiplier: 0.0,
          sloshEnergy: 0.2,
          isDelivery: true,
        );
      }
      expect(cam.state.zoom, lessThan(0.90));
    });
  });

  group('CustomerReaction & WaiterExpression mapping', () {
    test('maps remaining fractions strictly to required customer reaction buckets', () {
      expect(CustomerReaction.fromRemainingFraction(0.98), equals(CustomerReaction.delighted));
      expect(CustomerReaction.fromRemainingFraction(0.95), equals(CustomerReaction.delighted));
      expect(CustomerReaction.fromRemainingFraction(0.85), equals(CustomerReaction.fine));
      expect(CustomerReaction.fromRemainingFraction(0.80), equals(CustomerReaction.fine));
      expect(CustomerReaction.fromRemainingFraction(0.65), equals(CustomerReaction.concerned));
      expect(CustomerReaction.fromRemainingFraction(0.49), equals(CustomerReaction.disappointed));
      expect(CustomerReaction.fromRemainingFraction(0.19), equals(CustomerReaction.furious));
      expect(CustomerReaction.fromRemainingFraction(0.00), equals(CustomerReaction.furious));
    });

    test('maps sloshEnergy and nearRimRatio to calm, strain, and oops', () {
      expect(
        WaiterExpression.fromTelemetry(sloshEnergy: 0.1, nearRimRatio: 0.5, remainingFraction: 1.0),
        equals(WaiterExpression.calm),
      );
      expect(
        WaiterExpression.fromTelemetry(sloshEnergy: 0.55, nearRimRatio: 0.78, remainingFraction: 0.9),
        equals(WaiterExpression.strain),
      );
      expect(
        WaiterExpression.fromTelemetry(sloshEnergy: 0.85, nearRimRatio: 0.96, remainingFraction: 0.8),
        equals(WaiterExpression.oops),
      );
    });
  });

  group('Hardcoded 30-second walk in World 1 with real sim', () {
    test('completes 30 s World 1 walk smoothly with synchronized footsteps and >= 90% fill', () {
      final controller = StageGalleryController(
        tiltSource: DebugTiltSource(),
        wakelockToggler: (_) async {},
        initialQualityTier: QualityTier.high,
      );

      controller.restartWorld1Walk30s();
      expect(controller.currentWorld.id, equals('mama_chai_stall'));
      expect(controller.drinkSpec.id, equals(LiquidSpec.chai.id));

      // Step the real HandModel + WalkCycle + LiquidSim + BotPlayer for full 30 seconds!
      controller.stepManualSeconds(StageConfig.world1WalkDurationSeconds);

      expect(controller.isAtDelivery, isTrue);
      expect(controller.walkElapsedSeconds, closeTo(30.0, 1e-6));
      expect(controller.walkState.stepCount, greaterThanOrEqualTo(45));
      expect(controller.walkState.worldDistancePx, greaterThan(3500.0));
      expect(controller.sim.remainingFraction, greaterThanOrEqualTo(0.90));
      for (final h in controller.sim.heights) {
        expect(h.isFinite && !h.isNaN && h >= 0.0, isTrue);
      }

      // Benchmark World 1 paint timings on all tiers cleanly without throwing.
      final bench = controller.runWorld1TierBenchmark(framesPerTier: 5);
      expect(bench.length, equals(QualityTier.values.length));
      for (final val in bench.values) {
        expect(val, greaterThan(0.0));
        expect(val.isFinite, isTrue);
      }

      controller.dispose();
    });
  });
}
