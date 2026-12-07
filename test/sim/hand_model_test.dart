import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/sim/bot_player.dart';
import 'package:dont_spill/sim/glass_shape.dart';
import 'package:dont_spill/sim/hand_model.dart';
import 'package:dont_spill/sim/liquid_sim.dart';
import 'package:dont_spill/sim/liquid_spec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HandModel', () {
    test('second-order spring settles within 0.5 s of a step input', () {
      final hand = HandModel(enableWalkingBob: false);
      const target = 0.35; // ~20 deg
      // Invert deadzone offset so mapped target equals exact step target.
      const rawInput = target + HandConfig.rollDeadZoneRad;
      const dt = 1.0 / 120.0;

      for (var i = 0; i < 60; i++) {
        hand.step(dt: dt, rawRollRad: rawInput);
      }

      expect(hand.state.playerAngle, closeTo(target, 0.015));
      expect(hand.state.playerAngularVel.abs(), lessThan(0.15));
    });

    test('applies 1.5 deg dead zone and +/-40 deg clamp', () {
      expect(HandModel.mapPlayerRollTarget(0.02), equals(0.0));
      expect(HandModel.mapPlayerRollTarget(-0.02), equals(0.0));

      final clampedPos = HandModel.mapPlayerRollTarget(1.5);
      final clampedNeg = HandModel.mapPlayerRollTarget(-1.5);
      expect(clampedPos, closeTo(HandConfig.maxPlayerAngleRad, 1e-6));
      expect(clampedNeg, closeTo(-HandConfig.maxPlayerAngleRad, 1e-6));
    });

    test('total tray angle equals playerAngle + disturbanceAngle and player can cancel it', () {
      final hand = HandModel(enableWalkingBob: false);
      hand.setContinuous(6.0);
      const dt = 1.0 / 120.0;

      for (var i = 0; i < 240; i++) {
        hand.step(dt: dt, rawRollRad: 0.0);
      }
      final distAngle = hand.state.disturbanceAngle;
      expect(distAngle, greaterThan(0.10));
      expect(
        hand.state.angle,
        closeTo(hand.state.playerAngle + hand.state.disturbanceAngle, 1e-9),
      );

      // Counter-tilt exactly by -distAngle (bypassing dead zone to test equilibrium).
      for (var i = 0; i < 120; i++) {
        hand.step(
          dt: dt,
          rawRollRad: -distAngle,
          bypassDeadZoneAndAssist: true,
        );
      }
      expect(hand.state.angle.abs(), lessThan(0.01));
    });

    test('pace changes respect +/-5 deg neutral zone and push liquid backward when hurrying', () {
      final hand = HandModel(enableWalkingBob: false);
      final sim = LiquidSim.fromShape(
        shape: GlassShape.tumbler,
        spec: LiquidSpec.water,
        initialFillFraction: 0.70,
      );
      const dt = 1.0 / 120.0;

      // Inside +/-5 deg neutral zone keeps 1.0x pace and zero paceAccelX.
      for (var i = 0; i < 30; i++) {
        final s = hand.step(dt: dt, rawRollRad: 0.0, rawPitchRad: 0.06);
        expect(s.paceMultiplier, closeTo(1.0, 1e-6));
        expect(s.paceAccelX, closeTo(0.0, 1e-6));
      }

      // Lean forward (+0.5 rad) to hurry toward 1.6x -> positive paceAccelX -> liquid piles left (backward).
      var maxPaceAccel = 0.0;
      for (var i = 0; i < 45; i++) {
        final s = hand.step(dt: dt, rawRollRad: 0.0, rawPitchRad: 0.55);
        if (s.paceAccelX > maxPaceAccel) {
          maxPaceAccel = s.paceAccelX;
        }
        sim.step(
          dt: dt,
          trayAngle: s.angle,
          glassAccelX: s.glassAccelX,
          glassAccelY: s.glassAccelY,
        );
      }
      expect(hand.state.paceMultiplier, greaterThan(1.35));
      expect(maxPaceAccel, greaterThan(0.5));
      expect(sim.heights[0], greaterThan(sim.heights[sim.columns - 1]));

      // Now brake / lean back (-0.5 rad) -> pace drops toward 0.6x with negative paceAccelX.
      var minPaceAccel = 0.0;
      for (var i = 0; i < 45; i++) {
        final s = hand.step(dt: dt, rawRollRad: 0.0, rawPitchRad: -0.55);
        if (s.paceAccelX < minPaceAccel) {
          minPaceAccel = s.paceAccelX;
        }
      }
      expect(hand.state.paceMultiplier, lessThan(0.95));
      expect(minPaceAccel, lessThan(-0.5));
    });

    test('applies calibration offsets, Steady Assist, invert, and left-hand mirror', () {
      const cal = CalibrationData(
        neutralRollRad: 0.15,
        neutralPitchRad: 0.55,
        isCalibrated: true,
      );
      final hand = HandModel(enableWalkingBob: false);
      const dt = 1.0 / 120.0;

      // Holding exactly at calibrated neutral pose produces zero target roll and 1.0x pace.
      for (var i = 0; i < 30; i++) {
        final s = hand.step(
          dt: dt,
          rawRollRad: 0.15,
          rawPitchRad: 0.55,
          isDebugSource: false,
          calibration: cal,
        );
        expect(s.playerAngle, closeTo(0.0, 1e-6));
        expect(s.paceMultiplier, closeTo(1.0, 1e-6));
      }

      // On physical sensor, pitching forward lowers elevation (0.30 < 0.55) -> hurry pace > 1.0x.
      for (var i = 0; i < 75; i++) {
        hand.step(
          dt: dt,
          rawRollRad: 0.15,
          rawPitchRad: 0.30,
          isDebugSource: false,
          calibration: cal,
        );
      }
      expect(hand.state.paceMultiplier, greaterThan(1.2));

      // Steady Assist level 3 reduces disturbance angle vs level 0.
      final handNoAssist = HandModel(enableWalkingBob: false);
      final handAssist3 = HandModel(enableWalkingBob: false);
      const assist0 = AssistSettings(steadyAssistLevel: 0);
      const assist3 = AssistSettings(steadyAssistLevel: 3);
      handNoAssist.applyImpulse(2.0, assist: assist0);
      handAssist3.applyImpulse(2.0, assist: assist3);
      for (var i = 0; i < 40; i++) {
        handNoAssist.step(dt: dt, rawRollRad: 0.0, assist: assist0);
        handAssist3.step(dt: dt, rawRollRad: 0.0, assist: assist3);
      }
      expect(
        handAssist3.state.angle.abs(),
        lessThan(handNoAssist.state.angle.abs() * 0.5),
      );
    });

    test('emergency sip drains ~6%/s down to 20% floor and tracks sneaky sips', () {
      final hand = HandModel(enableWalkingBob: false);
      final sim = LiquidSim.fromShape(
        shape: GlassShape.tumbler,
        spec: LiquidSpec.chai,
        initialFillFraction: 0.80,
      );
      const dt = 1.0 / 120.0;

      // Hold sip for 2.0 seconds -> should drain ~12% of initial volume (1.0 -> ~0.88) and count 1 sip.
      SipEvent? firstEvent;
      for (var i = 0; i < 240; i++) {
        hand.step(
          dt: dt,
          rawRollRad: 0.0,
          emergencySipHeld: true,
          liquidSim: sim,
        );
        firstEvent ??= hand.lastSipEvent;
      }

      expect(firstEvent, isNotNull);
      expect(firstEvent!.sipIndex, equals(1));
      expect(sim.remainingFraction, closeTo(0.88, 0.015));
      expect(hand.state.sneakySipCount, equals(1));
      expect(sim.totalSpilled, equals(0.0)); // Sip doesn't spill onto floor puddle!

      // Release and hold again for 20 s -> stops cleanly at 20% floor, counts 2nd sip.
      hand.step(
        dt: dt,
        rawRollRad: 0.0,
        emergencySipHeld: false,
        liquidSim: sim,
      );
      for (var i = 0; i < 2400; i++) {
        hand.step(
          dt: dt,
          rawRollRad: 0.0,
          emergencySipHeld: true,
          liquidSim: sim,
        );
      }
      expect(sim.remainingFraction, closeTo(0.20, 1e-4));
      expect(hand.state.sneakySipCount, equals(2));
    });
  });

  group('BotPlayer', () {
    double simulateFlatCourseWithOneBump(BotSkill skill) {
      final hand = HandModel(enableWalkingBob: false);
      final sim = LiquidSim.fromShape(
        shape: GlassShape.tumbler,
        spec: LiquidSpec.water,
        initialFillFraction: 0.85,
      );
      final bot = BotPlayer(skill: skill, seed: 2026);
      const dt = 1.0 / 120.0;

      // 8-second flat course with a telegraphed bump at t = 1.5 s.
      for (var stepIdx = 0; stepIdx < 8 * 120; stepIdx++) {
        final t = stepIdx * dt;
        // Telegraph upcoming bump just before & across peak (~0.19 rad peak tilt).
        final upcoming = (t >= 1.38 && t < 1.64) ? 0.19 : 0.0;
        if (stepIdx == (1.5 * 120).round()) {
          hand.applyImpulse(2.3);
          hand.applyVerticalJolt(16.0);
        }

        final botCmd = bot.step(
          dt: dt,
          trayState: hand.state,
          upcomingDisturbanceAngle: upcoming,
        );
        final tray = hand.step(
          dt: dt,
          rawRollRad: botCmd,
          bypassDeadZoneAndAssist: true,
        );
        sim.step(
          dt: dt,
          trayAngle: tray.angle,
          glassAccelX: tray.glassAccelX,
          glassAccelY: tray.glassAccelY,
        );
      }
      return sim.remainingFraction;
    }

    test('expert bot keeps >= 95% and novice bot keeps >= 60% on flat course with one bump', () {
      final expertRemaining = simulateFlatCourseWithOneBump(BotSkill.expert);
      final noviceRemaining = simulateFlatCourseWithOneBump(BotSkill.novice);

      expect(expertRemaining, greaterThanOrEqualTo(0.95));
      expect(noviceRemaining, greaterThanOrEqualTo(0.60));
      expect(expertRemaining, greaterThan(noviceRemaining));
    });
  });
}
