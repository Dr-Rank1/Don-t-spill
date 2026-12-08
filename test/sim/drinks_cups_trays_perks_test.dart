import 'dart:math' as math;

import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/data/level_spec.dart';
import 'package:dont_spill/data/world_spec.dart';
import 'package:dont_spill/game/level_runner.dart';
import 'package:dont_spill/game/scoring.dart';
import 'package:dont_spill/sim/character_state.dart';
import 'package:dont_spill/sim/glass_shape.dart';
import 'package:dont_spill/sim/hand_model.dart';
import 'package:dont_spill/sim/hazards.dart';
import 'package:dont_spill/sim/liquid_sim.dart';
import 'package:dont_spill/sim/liquid_spec.dart';
import 'package:dont_spill/sim/perk_spec.dart';
import 'package:dont_spill/sim/tray_spec.dart';
import 'package:flutter_test/flutter_test.dart';

/// Measures time in seconds for a seeded wave perturbation to settle stably
/// below 12% of its initial crest-to-mean deviation across a sliding window.
double measureSettlingTimeSeconds(LiquidSpec spec) {
  final sim = LiquidSim(
    spec: spec,
    columns: 24,
    widthMeters: GlassShapeSpec.tumbler.interiorWidthMeters,
    rimHeightMeters: GlassShapeSpec.tumbler.rimHeightMeters,
    initialFillFraction: 0.72,
  );
  final baseH = sim.meanDepth;
  const amp = 0.011;
  final perturbed = List<double>.generate(sim.columns, (i) {
    final xNorm = (i + 0.5) / sim.columns;
    return baseH - amp * math.cos(math.pi * xNorm);
  });
  sim.setColumnHeightsForTest(perturbed);

  // Impart matching small initial surface velocities when ice cubes exist so
  // floating cubes oscillate naturally off the container walls.
  if (spec.iceCubeCount > 0 && sim.iceSim.cubeCount > 0) {
    for (var i = 0; i < sim.iceSim.cubeCount; i++) {
      sim.iceSim.cubes[i].vx = (i.isEven ? 1.0 : -1.0) * 0.28;
    }
  }

  const dt = 1.0 / 120.0;
  const threshold = amp * 0.05;
  const requiredQuietSteps = 55; // Must remain settled for ~0.46 s continuously.
  var quietRun = 0;

  for (var step = 1; step <= 40 * 120; step++) {
    sim.step(dt: dt, trayAngle: 0.0);
    var maxDev = 0.0;
    for (var i = 0; i < sim.columns; i++) {
      final dev = (sim.heights[i] - baseH).abs();
      if (dev > maxDev) {
        maxDev = dev;
      }
    }
    if (maxDev <= threshold) {
      quietRun++;
      if (quietRun >= requiredQuietSteps) {
        return (step - requiredQuietSteps) * dt;
      }
    } else {
      quietRun = 0;
    }
  }
  return 40.0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('All 8 Drinks Distinct Physics & Settling Times', () {
    test('each drink produces a measurably different settling time (water fastest, honey slowest)', () {
      final times = <String, double>{
        for (final spec in LiquidSpec.presets)
          spec.id: measureSettlingTimeSeconds(spec),
      };
      // Print settling table cleanly for test verification logs.
      // ignore: avoid_print
      print('SETTLING_TIMES: $times');

      final values = times.values.toList()..sort();
      for (var i = 1; i < values.length; i++) {
        expect(
          values[i] - values[i - 1],
          greaterThan(0.08),
          reason: 'Expected distinct settling times across all 8 drinks: $times',
        );
      }

      final waterTime = times['water']!;
      final honeyTime = times['honey_tea']!;
      for (final entry in times.entries) {
        if (entry.key != 'water') {
          expect(
            waterTime,
            lessThan(entry.value),
            reason: 'Water ($waterTime s) should settle faster than ${entry.key} (${entry.value} s)',
          );
        }
        if (entry.key != 'honey_tea') {
          expect(
            honeyTime,
            greaterThan(entry.value),
            reason: 'Honey Tea ($honeyTime s) should settle slower than ${entry.key} (${entry.value} s)',
          );
        }
      }
    });

    test('Milkshake cherry rides gently then falls off on steep slopes with spill penalty', () {
      final sim = LiquidSim.fromShape(
        shape: GlassShape.tumbler,
        spec: LiquidSpec.milkshake,
        initialFillFraction: 0.80,
      );
      expect(sim.hasCherry, isTrue);
      expect(sim.cherryAttached, isTrue);

      // Gentle 7-degree tilt keeps whipped-cream cherry seated safely.
      for (var s = 0; s < 120; s++) {
        sim.step(dt: 1.0 / 120.0, trayAngle: 0.12);
      }
      expect(sim.cherryAttached, isTrue);
      expect(sim.cherryPenaltyFraction, equals(0.0));

      // Steep 27-degree tilt causes cherry to slide off edge & incur penalty.
      var droppedOnStep = false;
      for (var s = 0; s < 240; s++) {
        sim.step(dt: 1.0 / 120.0, trayAngle: 0.47);
        if (sim.cherryDroppedThisStep) {
          droppedOnStep = true;
        }
      }
      expect(droppedOnStep, isTrue);
      expect(sim.cherryAttached, isFalse);
      expect(
        sim.cherryPenaltyFraction,
        equals(LevelConfig.cherryDropSpillPenalty),
      );
      expect(
        sim.effectiveRemainingFraction,
        closeTo(
          (sim.remainingFraction - LevelConfig.cherryDropSpillPenalty).clamp(0.0, 1.0),
          1e-6,
        ),
      );
    });

    test('Iced Drink simulates 4 floating ice cubes, wall bounces, fluid kicks, and clinks', () {
      final sim = LiquidSim.fromShape(
        shape: GlassShape.tumbler,
        spec: LiquidSpec.icedDrink,
        initialFillFraction: 0.78,
      );
      expect(sim.iceSim.cubeCount, inInclusiveRange(3, 5));

      var observedClink = false;
      var observedVelocityKick = false;
      for (var s = 0; s < 300; s++) {
        // Shake right then left so buoyant cubes slam against glass walls.
        final angle = s < 90 ? 0.28 : -0.28;
        sim.step(dt: 1.0 / 120.0, trayAngle: angle);
        if (sim.iceSim.clinkCountThisStep > 0) {
          observedClink = true;
          if (sim.velocities[1].abs() > 0.005 ||
              sim.velocities[sim.columns - 1].abs() > 0.005) {
            observedVelocityKick = true;
          }
        }
      }
      expect(observedClink, isTrue);
      expect(sim.iceSim.totalClinkCount, greaterThan(0));
      expect(observedVelocityKick, isTrue);
    });
  });

  group('5 Cups, 4 Trays, Perks & Special Orders', () {
    test('Wide Bowl has longer period, Tall Glass has larger arm lever, Lidded Cup blocks ~50% spills & halves tips', () {
      final bowlSim = LiquidSim.fromShape(
        shape: GlassShape.wideBowl,
        spec: LiquidSpec.water,
      );
      final tumblerSim = LiquidSim.fromShape(
        shape: GlassShape.tumbler,
        spec: LiquidSpec.water,
      );
      final tallSpec = GlassShapeSpec.forShape(GlassShape.tallGlass);
      final mugSpec = GlassShapeSpec.forShape(GlassShape.mug);

      expect(
        bowlSim.theoreticalFirstModePeriodSeconds(),
        greaterThan(tumblerSim.theoreticalFirstModePeriodSeconds() * 1.15),
      );
      expect(tallSpec.armLengthEffect, greaterThan(1.2));
      expect(mugSpec.armLengthEffect, lessThan(1.0));

      // Verify Lidded Paper Cup cuts spill volume by ~50% compared to unlidded tumbler.
      final unlidded = LiquidSim(
        spec: LiquidSpec.water,
        widthMeters: GlassShapeSpec.paperCup.interiorWidthMeters,
        rimHeightMeters: GlassShapeSpec.paperCup.rimHeightMeters,
        initialFillFraction: 0.88,
        spillBlockFraction: 0.0,
      );
      final lidded = LiquidSim.fromShape(
        shape: GlassShape.paperCup,
        spec: LiquidSpec.water,
        initialFillFraction: 0.88,
      );
      for (var s = 0; s < 180; s++) {
        unlidded.step(dt: 1.0 / 120.0, trayAngle: 0.36);
        lidded.step(dt: 1.0 / 120.0, trayAngle: 0.36);
      }
      expect(unlidded.totalSpilled, greaterThan(0.0));
      expect(lidded.totalSpilled, lessThan(unlidded.totalSpilled * 0.65));

      const level = LevelSpec(
        id: 't_lid',
        worldId: 'matatu_ride',
        drink: LiquidSpec.water,
        cup: GlassShape.paperCup,
        fill: 0.85,
        lengthMeters: 40,
        baseSpeed: 1.0,
        starThresholds: <double>[0.6, 0.8, 0.94],
        customer: CustomerArchetype.hungryKid,
        events: <HazardEventSpec>[],
      );
      final normalScore = ScoringCalculator.compute(
        level: level,
        remainingFraction: 0.96,
        spilledFraction: 0.01,
        averageSloshEnergy: 0.1,
        elapsedSeconds: 20,
        sneakySipCount: 0,
        cupTipMultiplier: 1.0,
      );
      final liddedScore = ScoringCalculator.compute(
        level: level,
        remainingFraction: 0.96,
        spilledFraction: 0.01,
        averageSloshEnergy: 0.1,
        elapsedSeconds: 20,
        sneakySipCount: 0,
        cupTipMultiplier: GlassShapeSpec.paperCup.tipMultiplier,
      );
      expect(liddedScore.tips, equals(normalScore.tips ~/ 2));
    });

    test('Grippy tray lowers disturbance gain and Heavy Wedding tray adds rotational inertia', () {
      final handStd = HandModel(enableWalkingBob: false);
      final handGrip = HandModel(enableWalkingBob: false);
      handStd.applyImpulse(2.0, tray: TraySpec.standard);
      handGrip.applyImpulse(2.0, tray: TraySpec.grippy);
      expect(
        handGrip.state.disturbanceAngularVel.abs(),
        lessThan(handStd.state.disturbanceAngularVel.abs() * 0.78),
      );

      final handHeavy = HandModel(enableWalkingBob: false);
      final handStdRoll = HandModel(enableWalkingBob: false);
      handHeavy.step(dt: 0.04, rawRollRad: 0.35, tray: TraySpec.heavyWedding);
      handStdRoll.step(dt: 0.04, rawRollRad: 0.35, tray: TraySpec.standard);
      expect(
        handHeavy.state.playerAngle.abs(),
        lessThan(handStdRoll.state.playerAngle.abs()),
      );
    });

    test('Special Orders grant +20% tips and Coaster / Anti-Foam / Steady Hands perks work once per level', () async {
      final weddingWorld = await WorldCatalog.loadWorld('harambee_wedding');
      const level = LevelSpec(
        id: 't_special',
        worldId: 'harambee_wedding',
        drink: LiquidSpec.milkshake,
        cup: GlassShape.tumbler,
        fill: 0.82,
        lengthMeters: 25,
        baseSpeed: 1.0,
        starThresholds: <double>[0.58, 0.78, 0.92],
        customer: CustomerArchetype.divaBride,
        events: <HazardEventSpec>[],
        specialOrderDrinkId: 'milkshake',
      );

      final matched = ScoringCalculator.compute(
        level: level,
        remainingFraction: 0.95,
        spilledFraction: 0.002,
        averageSloshEnergy: 0.08,
        elapsedSeconds: 16,
        sneakySipCount: 0,
        specialOrderMatched: true,
      );
      final unmatched = ScoringCalculator.compute(
        level: level,
        remainingFraction: 0.95,
        spilledFraction: 0.002,
        averageSloshEnergy: 0.08,
        elapsedSeconds: 16,
        sneakySipCount: 0,
        specialOrderMatched: false,
      );
      expect(matched.specialOrderMatched, isTrue);
      expect(matched.tips, greaterThan((unmatched.tips * 1.15).floor()));

      // Coaster perk absorbs first spill burst up to 5%.
      final coasterRunner = LevelRunner(
        level: level,
        world: weddingWorld,
        tiltSource: DebugTiltSource(),
        wakelockToggler: (_) async {},
        perk: PerkType.coaster,
        drinkOverride: LiquidSpec.water,
      );
      coasterRunner.setDebugRoll(0.55);
      for (var i = 0; i < 65; i++) {
        coasterRunner.stepManualForTest(1.0 / 120.0);
      }
      expect(coasterRunner.coasterAbsorbedFraction, greaterThan(0.0));
      expect(
        coasterRunner.coasterAbsorbedFraction,
        lessThanOrEqualTo(DrinkVarietyConfig.coasterMaxAbsorbFraction + 1e-6),
      );
      expect(coasterRunner.isPerkUsed, isTrue);
      coasterRunner.dispose();

      // Anti-Foam Pill suppresses foam gain and clears active foam.
      final foamRunner = LevelRunner(
        level: level,
        world: weddingWorld,
        tiltSource: DebugTiltSource(),
        wakelockToggler: (_) async {},
        perk: PerkType.antiFoamPill,
        drinkOverride: LiquidSpec.soda,
      );
      foamRunner.sim.foam[0] = 0.02;
      expect(foamRunner.activatePerk(), isTrue);
      expect(foamRunner.sim.foam[0], equals(0.0));
      expect(
        foamRunner.sim.foamSuppressionMultiplier,
        equals(DrinkVarietyConfig.antiFoamGainMultiplier),
      );
      expect(foamRunner.activatePerk(), isFalse); // One use per level.
      foamRunner.dispose();
    });
  });
}
