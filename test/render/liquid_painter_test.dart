import 'dart:ui' as ui;

import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/render/glass_painter.dart';
import 'package:dont_spill/render/liquid_painter.dart';
import 'package:dont_spill/sim/liquid_sim.dart';
import 'package:dont_spill/sim/liquid_spec.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LiquidShaderCache & Tier A fallback', () {
    test('silently falls back to Tier A when shader fails to load', () async {
      final cache = LiquidShaderCache(
        loader: (key) async => throw Exception('Simulated shader failure: $key'),
      );

      final loaded = await cache.load();
      expect(loaded, isFalse);
      expect(cache.hasFailed, isTrue);
      expect(cache.isReady, isFalse);
      expect(cache.shader, isNull);

      final sim = LiquidSim.fromShape(
        shape: GlassShape.tumbler,
        spec: LiquidSpec.water,
        qualityTier: QualityTier.high,
      );
      sim.step(dt: 1.0 / 120.0, trayAngle: 0.25);

      final painter = LiquidPainter();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);

      painter.paint(
        canvas: canvas,
        interiorBounds: const Rect.fromLTWH(-40, -100, 80, 100),
        heights: sim.heights,
        foam: sim.foam,
        spec: LiquidSpec.water,
        rimHeightMeters: sim.rimHeightMeters,
        sloshEnergy: sim.sloshEnergy,
        timeSeconds: 0.5,
        qualityTier: QualityTier.high,
        shaderCache: cache,
      );

      final picture = recorder.endRecording();
      picture.dispose();

      // Must succeed cleanly and confirm Tier A drew instead of Tier B shader.
      expect(painter.lastDrawUsedShader, isFalse);
      cache.dispose();
    });

    test('forceFailure disables shader cleanly', () {
      final cache = LiquidShaderCache();
      expect(cache.hasFailed, isFalse);
      cache.forceFailure();
      expect(cache.hasFailed, isTrue);
      expect(cache.isReady, isFalse);
      cache.dispose();
    });
  });

  group('QualityTier & GlassShape integration', () {
    test('QualityTier maps shader usage, columns, and particle caps', () {
      expect(RenderQualityConfig.usesShader(QualityTier.high), isTrue);
      expect(RenderQualityConfig.usesShader(QualityTier.medium), isFalse);
      expect(RenderQualityConfig.usesShader(QualityTier.low), isFalse);

      expect(RenderQualityConfig.maxParticlesForTier(QualityTier.high), equals(80));
      expect(RenderQualityConfig.maxParticlesForTier(QualityTier.medium), equals(40));
      expect(RenderQualityConfig.maxParticlesForTier(QualityTier.low), equals(16));

      expect(RenderQualityConfig.columnsForTier(QualityTier.high), equals(24));
      expect(RenderQualityConfig.columnsForTier(QualityTier.medium), equals(24));
      expect(RenderQualityConfig.columnsForTier(QualityTier.low), equals(16));
    });

    test('LiquidSim.fromShape derives interior width and rim height from shape', () {
      for (final shape in GlassShape.values) {
        final spec = GlassShapeSpec.forShape(shape);
        final simHigh = LiquidSim.fromShape(
          shape: shape,
          qualityTier: QualityTier.high,
        );
        final simLow = LiquidSim.fromShape(
          shape: shape,
          qualityTier: QualityTier.low,
        );

        expect(simHigh.widthMeters, equals(spec.interiorWidthMeters));
        expect(simHigh.rimHeightMeters, equals(spec.rimHeightMeters));
        expect(simHigh.columns, equals(24));
        expect(simLow.columns, equals(16));
      }
    });
  });
}
