import 'dart:ui' as ui;

import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/render/glass_painter.dart';
import 'package:dont_spill/render/particles.dart';
import 'package:dont_spill/sim/liquid_sim.dart';
import 'package:dont_spill/sim/liquid_spec.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ParticleSystem', () {
    test('enforces pool caps across High (80), Medium (40), and Low (16)', () {
      for (final tier in QualityTier.values) {
        final particles = ParticleSystem(qualityTier: tier, seed: 11);
        final sim = LiquidSim.fromShape(
          shape: GlassShape.tallGlass,
          spec: LiquidSpec.soda,
          qualityTier: tier,
          initialFillFraction: 0.96,
        );

        expect(particles.pool.length, equals(80));
        expect(
          particles.activeCap,
          equals(RenderQualityConfig.maxParticlesForTier(tier)),
        );

        for (var i = 0; i < 360; i++) {
          sim.step(
            dt: 1.0 / 120.0,
            trayAngle: 0.45,
            glassAccelX: 8.0,
            glassAccelY: (i % 8 < 4) ? 20.0 : -20.0,
          );
          particles.step(
            dt: 1.0 / 120.0,
            sim: sim,
            spec: LiquidSpec.soda,
            trayAngle: 0.45,
            glassWidthPx: 80.0,
            rimHeightPx: 140.0,
            floorY: 40.0,
          );
          expect(particles.liveCount, lessThanOrEqualTo(particles.activeCap));
          expect(particles.liveCount, lessThanOrEqualTo(80));
        }
      }
    });

    test('spill droplets bounce once and splat into fading floor decals', () {
      final particles = ParticleSystem(qualityTier: QualityTier.high, seed: 5);
      final sim = LiquidSim.fromShape(
        shape: GlassShape.tumbler,
        spec: LiquidSpec.water,
        initialFillFraction: 0.96,
      );

      // Force a crisp spill to spawn at least one droplet.
      for (var i = 0; i < 60 && particles.liveCount == 0; i++) {
        sim.step(dt: 1.0 / 120.0, trayAngle: 0.55, glassAccelX: 6.0);
        particles.step(
          dt: 1.0 / 120.0,
          sim: sim,
          spec: LiquidSpec.water,
          trayAngle: 0.55,
          glassWidthPx: 90.0,
          rimHeightPx: 110.0,
          floorY: 30.0,
        );
      }

      expect(
        particles.pool.any((p) => p.active && p.kind == ParticleKind.droplet),
        isTrue,
      );

      var sawBounce = false;
      var sawSplat = false;

      // Advance with calm 50% fill sim so no new edge drips spawn while splats fade.
      final calmSim = LiquidSim.fromShape(
        shape: GlassShape.tumbler,
        spec: LiquidSpec.water,
        initialFillFraction: 0.50,
      );
      for (var step = 0; step < 300; step++) {
        particles.step(
          dt: 1.0 / 120.0,
          sim: calmSim,
          spec: LiquidSpec.water,
          trayAngle: 0.0,
          glassWidthPx: 90.0,
          rimHeightPx: 110.0,
          floorY: 30.0,
        );
        for (final p in particles.pool) {
          if (!p.active) {
            continue;
          }
          if (p.kind == ParticleKind.droplet && p.bouncesRemaining == 0) {
            sawBounce = true;
          }
          if (p.kind == ParticleKind.floorSplat) {
            sawSplat = true;
          }
        }
      }

      expect(sawBounce, isTrue);
      expect(sawSplat, isTrue);

      // Continue advancing until floor splat fades out cleanly.
      for (var step = 0; step < 300; step++) {
        particles.step(
          dt: 1.0 / 120.0,
          sim: calmSim,
          spec: LiquidSpec.water,
          trayAngle: 0.0,
          glassWidthPx: 90.0,
          rimHeightPx: 110.0,
          floorY: 30.0,
        );
      }
      expect(particles.liveCount, equals(0));
    });

    test('emits edge drips when liquid exceeds 90% of rim height', () {
      final particles = ParticleSystem(qualityTier: QualityTier.high, seed: 3);
      final sim = LiquidSim.fromShape(
        shape: GlassShape.tumbler,
        spec: LiquidSpec.water,
        initialFillFraction: 0.96,
      );
      expect(sim.nearRimRatio, greaterThan(0.90));

      for (var i = 0; i < 120; i++) {
        particles.step(
          dt: 1.0 / 120.0,
          sim: sim,
          spec: LiquidSpec.water,
          trayAngle: 0.0,
          glassWidthPx: 90.0,
          rimHeightPx: 110.0,
          floorY: 40.0,
        );
      }
      expect(particles.liveCount, greaterThan(0));
    });

    test('PuddlePainter paints without error when liquid has spilled', () {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      PuddlePainter.paint(
        canvas: canvas,
        floorCenter: const Offset(100, 180),
        totalSpilled: 0.002,
        rimVolume: 0.01,
        spec: LiquidSpec.chai,
      );
      final picture = recorder.endRecording();
      picture.dispose();
    });
  });
}
