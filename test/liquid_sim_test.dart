import 'dart:math' as math;

import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/sim/liquid_sim.dart';
import 'package:dont_spill/sim/liquid_spec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LiquidSpec', () {
    test('seeds Water, Chai, Soda, and Honey Tea with valid parameters', () {
      expect(
        LiquidSpec.presets.map((s) => s.id),
        containsAll(<String>['water', 'chai', 'soda', 'honey_tea']),
      );
      for (final spec in LiquidSpec.presets) {
        expect(spec.density, greaterThan(0.0));
        expect(spec.damping, greaterThanOrEqualTo(0.0));
        expect(spec.foamGain, greaterThanOrEqualTo(0.0));
        expect(spec.foamDecay, greaterThanOrEqualTo(0.0));
        expect(spec.fizz, inInclusiveRange(0.0, 1.0));
        expect(spec.steam, inInclusiveRange(0.0, 1.0));
        expect(spec.colorStops, isNotEmpty);
        expect(spec.flavorText, isNotEmpty);
      }
      expect(LiquidSpec.soda.fizz, greaterThan(0.8));
      expect(LiquidSpec.honeyTea.damping, greaterThan(LiquidSpec.water.damping));
    });
  });

  group('LiquidSim physics', () {
    test('tilting right side down piles liquid to the right', () {
      final sim = LiquidSim(
        spec: LiquidSpec.water,
        initialFillFraction: 0.65,
      );

      for (var i = 0; i < 60; i++) {
        sim.step(dt: 1.0 / 120.0, trayAngle: 0.25);
      }

      expect(sim.heights[sim.columns - 1], greaterThan(sim.heights[0]));
    });

    test('accelerating glass forward (+x) pushes liquid backward (-x)', () {
      final sim = LiquidSim(
        spec: LiquidSpec.water,
        initialFillFraction: 0.65,
      );

      for (var i = 0; i < 60; i++) {
        sim.step(dt: 1.0 / 120.0, glassAccelX: 6.0);
      }

      expect(sim.heights[0], greaterThan(sim.heights[sim.columns - 1]));
    });

    test('conserves volume within 1e-6 when nothing spills', () {
      final sim = LiquidSim(
        spec: LiquidSpec.water,
        initialFillFraction: 0.60,
      );

      const dt = 1.0 / 120.0;
      for (var step = 0; step < 600; step++) {
        final t = step * dt;
        sim.step(
          dt: dt,
          trayAngle: 0.08 * math.sin(2.2 * t),
          glassAccelX: 0.15 * math.cos(2.7 * t),
        );
      }

      expect(sim.totalSpilled, equals(0.0));
      expect((sim.liquidVolume - sim.initialVolume).abs(), lessThan(1e-6));
      expect(sim.remainingFraction, closeTo(1.0, 1e-6));
    });

    test('exact mass balance holds when spilling occurs', () {
      final sim = LiquidSim(
        spec: LiquidSpec.water,
        initialFillFraction: 0.90,
      );

      for (var step = 0; step < 240; step++) {
        sim.step(dt: 1.0 / 120.0, trayAngle: 0.45, glassAccelX: 3.0);
      }

      expect(sim.totalSpilled, greaterThan(0.0));
      expect(
        (sim.liquidVolume + sim.totalSpilled - sim.initialVolume).abs(),
        lessThan(1e-9),
      );
    });

    test(
      'survives 60 s of seeded random input fuzz with no NaN or negative heights',
      () {
        final sim = LiquidSim(
          spec: LiquidSpec.soda,
          initialFillFraction: 0.85,
        );
        final rng = math.Random(42);
        const dt = 1.0 / 120.0;
        var prevSpilled = 0.0;

        for (var step = 0; step < 60 * 120; step++) {
          final trayAngle = (rng.nextDouble() * 2.0 - 1.0) * 1.1;
          final ax = (rng.nextDouble() * 2.0 - 1.0) * 20.0;
          final ay = (rng.nextDouble() * 2.0 - 1.0) * 25.0;
          final gScale = 0.02 + rng.nextDouble() * 2.0;

          sim.step(
            dt: dt,
            trayAngle: trayAngle,
            glassAccelX: ax,
            glassAccelY: ay,
            gScale: gScale,
          );

          expect(sim.totalSpilled.isFinite, isTrue);
          expect(sim.totalSpilled, greaterThanOrEqualTo(prevSpilled));
          prevSpilled = sim.totalSpilled;

          expect(sim.remainingFraction, inInclusiveRange(0.0, 1.0));
          expect(sim.sloshEnergy, inInclusiveRange(0.0, 1.0));
          expect(sim.nearRimRatio, inInclusiveRange(0.0, 1.0));

          for (var i = 0; i < sim.columns; i++) {
            expect(sim.heights[i].isFinite, isTrue);
            expect(sim.heights[i], greaterThanOrEqualTo(0.0));
            expect(sim.foam[i].isFinite, isTrue);
            expect(sim.foam[i], greaterThanOrEqualTo(0.0));
          }
          for (var k = 0; k <= sim.columns; k++) {
            expect(sim.velocities[k].isFinite, isTrue);
          }
        }
      },
    );

    test('steady tilt settles to equilibrium slope gx/|gy| within 5%', () {
      final sim = LiquidSim(
        spec: LiquidSpec.chai,
        initialFillFraction: 0.60,
        damping: 1.5,
      );
      const tilt = 0.16;
      const dt = 1.0 / 120.0;

      for (var step = 0; step < 12 * 120; step++) {
        sim.step(dt: dt, trayAngle: tilt);
      }

      expect(sim.totalSpilled, equals(0.0));
      final spanX = (sim.columns - 1) * sim.dx;
      final measuredSlope = (sim.heights[sim.columns - 1] - sim.heights[0]) / spanX;
      final expectedSlope = math.tan(tilt); // gx / |gy| = g*sin / (g*cos)
      final relError = (measuredSlope - expectedSlope).abs() / expectedSlope;

      expect(relError, lessThan(0.05));
    });

    test(
      'first-mode period at 85% fill with damping ~0 matches 2*pi/omega within +/-10% and 0.7-1.0s target',
      () {
        final sim = LiquidSim(
          spec: LiquidSpec.water,
          initialFillFraction: 0.85,
          damping: 0.0,
          viscosity: 0.0,
        );
        const gScale = LiquidSimConfig.defaultGScale;

        // Seed a small clean first-mode cosine perturbation around 85% depth.
        final baseH = sim.rimHeightMeters * 0.85;
        const amp = 0.004;
        final initial = List<double>.generate(sim.columns, (i) {
          final xNorm = (i + 0.5) / sim.columns;
          return baseH - amp * math.cos(math.pi * xNorm);
        });
        sim.setColumnHeightsForTest(initial);

        const dt = 1.0 / 120.0;
        final upwardCrossings = <double>[];
        var prevDiff = sim.heights[sim.columns - 1] - sim.heights[0];

        for (var step = 1; step <= 6 * 120; step++) {
          sim.step(dt: dt, gScale: gScale);
          final diff = sim.heights[sim.columns - 1] - sim.heights[0];
          if (prevDiff <= 0.0 && diff > 0.0) {
            final frac = -prevDiff / (diff - prevDiff);
            upwardCrossings.add((step - 1 + frac) * dt);
          }
          prevDiff = diff;
        }

        expect(upwardCrossings.length, greaterThanOrEqualTo(5));
        var periodSum = 0.0;
        for (var i = 1; i < upwardCrossings.length; i++) {
          periodSum += upwardCrossings[i] - upwardCrossings[i - 1];
        }
        final measuredPeriod = periodSum / (upwardCrossings.length - 1);
        final theoreticalPeriod = sim.theoreticalFirstModePeriodSeconds(
          gScale: gScale,
        );

        expect(theoreticalPeriod, inInclusiveRange(0.7, 1.0));
        expect(measuredPeriod, inInclusiveRange(0.7, 1.0));
        final relError =
            (measuredPeriod - theoreticalPeriod).abs() / theoreticalPeriod;
        expect(relError, lessThanOrEqualTo(0.10));
      },
    );

    test('determinism: identical seed and inputs produce identical state', () {
      final simA = LiquidSim(spec: LiquidSpec.soda, initialFillFraction: 0.88);
      final simB = LiquidSim(spec: LiquidSpec.soda, initialFillFraction: 0.88);
      final rngA = math.Random(1337);
      final rngB = math.Random(1337);
      const dt = 1.0 / 120.0;

      for (var step = 0; step < 600; step++) {
        final angleA = (rngA.nextDouble() - 0.5) * 0.8;
        final axA = (rngA.nextDouble() - 0.5) * 12.0;
        final ayA = (rngA.nextDouble() - 0.5) * 18.0;

        final angleB = (rngB.nextDouble() - 0.5) * 0.8;
        final axB = (rngB.nextDouble() - 0.5) * 12.0;
        final ayB = (rngB.nextDouble() - 0.5) * 18.0;

        simA.step(
          dt: dt,
          trayAngle: angleA,
          glassAccelX: axA,
          glassAccelY: ayA,
        );
        simB.step(
          dt: dt,
          trayAngle: angleB,
          glassAccelX: axB,
          glassAccelY: ayB,
        );
      }

      expect(simA.totalSpilled, equals(simB.totalSpilled));
      expect(simA.sloshEnergy, equals(simB.sloshEnergy));
      expect(simA.nearRimRatio, equals(simB.nearRimRatio));
      for (var i = 0; i < simA.columns; i++) {
        expect(simA.heights[i], equals(simB.heights[i]));
        expect(simA.foam[i], equals(simB.foam[i]));
      }
      for (var k = 0; k <= simA.columns; k++) {
        expect(simA.velocities[k], equals(simB.velocities[k]));
      }
    });

    test('fizzy drinks foam-over after hard vertical shakes without slosh', () {
      final soda = LiquidSim(
        spec: LiquidSpec.soda,
        initialFillFraction: 0.94,
      );
      const dt = 1.0 / 120.0;
      var spillEventsSeen = 0;
      var prevSpilled = 0.0;

      for (var step = 0; step < 300; step++) {
        // Pure vertical shake (zero trayAngle, zero horizontal accel).
        final ay = (step % 10 < 5) ? 24.0 : -24.0;
        soda.step(dt: dt, glassAccelY: ay);
        expect(soda.totalSpilled, greaterThanOrEqualTo(prevSpilled));
        prevSpilled = soda.totalSpilled;
        spillEventsSeen += soda.spillEventCount;
      }

      expect(soda.totalSpilled, greaterThan(0.0));
      expect(spillEventsSeen, greaterThan(0));
      expect(soda.remainingFraction, lessThan(1.0));
    });
  });
}
