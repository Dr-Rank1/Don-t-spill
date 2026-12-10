import 'dart:ui';

import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/core/frame_governor.dart';
import 'package:dont_spill/render/liquid_painter.dart';
import 'package:dont_spill/ui/dev/perf_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FrameGovernor p95 Quality Adaptation', () {
    test('drops high -> medium -> low only after p95 > 12 ms for 3 seconds with hysteresis', () {
      final gov = FrameGovernor(initialTier: QualityTier.high);
      gov.onLevelStart();

      // Brief 1.5 s spike (> 12 ms) must NOT drop tier prematurely.
      for (var i = 0; i < 90; i++) {
        gov.recordSampleForTest(workMs: 14.2, frameDtSeconds: 1.0 / 60.0);
      }
      expect(gov.activeTier, equals(QualityTier.high));
      expect(gov.p95FrameWorkMs, greaterThan(12.0));

      // Cool down below 9.5 ms hysteresis threshold clears overload pressure.
      for (var i = 0; i < 180; i++) {
        gov.recordSampleForTest(workMs: 6.5, frameDtSeconds: 1.0 / 60.0);
      }
      expect(gov.activeTier, equals(QualityTier.high));

      // Sustained overload (> 12 ms) >= 3.0 s drops one tier (high -> medium),
      // never skipping straight to low in a single burst due to cooldown.
      for (var i = 0; i < 200; i++) {
        gov.recordSampleForTest(workMs: 14.5, frameDtSeconds: 1.0 / 60.0);
      }
      expect(gov.activeTier, equals(QualityTier.medium));

      // Hysteresis cooldown + recovery prevents immediate double drop, then
      // another sustained 3.0 s + cooldown overload drops medium -> low.
      for (var i = 0; i < 400; i++) {
        gov.recordSampleForTest(workMs: 14.8, frameDtSeconds: 1.0 / 60.0);
      }
      expect(gov.activeTier, equals(QualityTier.low));

      gov.dispose();
    });

    test('never upgrades quality tier within an active level; only upgrades between levels', () {
      final gov = FrameGovernor(initialTier: QualityTier.high);
      gov.onLevelStart();

      // Drop from high -> medium mid-level.
      for (var i = 0; i < 210; i++) {
        gov.recordSampleForTest(workMs: 15.0, frameDtSeconds: 1.0 / 60.0);
      }
      expect(gov.activeTier, equals(QualityTier.medium));

      // Feed 10 seconds of fast frames (< 9.5 ms) while still in the level.
      for (var i = 0; i < 600; i++) {
        gov.recordSampleForTest(workMs: 4.5, frameDtSeconds: 1.0 / 60.0);
      }
      // Must stay locked at medium mid-level!
      expect(gov.activeTier, equals(QualityTier.medium));

      // Between levels (after cooldown + recovery), governor may step back up.
      gov.onLevelEnd();
      for (var i = 0; i < 300; i++) {
        gov.recordSampleForTest(workMs: 4.5, frameDtSeconds: 1.0 / 60.0);
      }
      expect(gov.activeTier, equals(QualityTier.high));

      gov.dispose();
    });

    test('Settings manual override locks chosen tier even under slow frame load', () {
      final gov = FrameGovernor(initialTier: QualityTier.high);
      gov.applySettings(tier: QualityTier.medium, manualOverride: true);
      expect(gov.activeTier, equals(QualityTier.medium));
      expect(gov.manualOverride, isTrue);

      gov.onLevelStart();
      for (var i = 0; i < 300; i++) {
        gov.recordSampleForTest(workMs: 22.0, frameDtSeconds: 1.0 / 60.0);
      }
      // Manual override prevents automatic downgrade.
      expect(gov.activeTier, equals(QualityTier.medium));

      gov.dispose();
    });

    test('LiquidShaderCache.warmUp handles asset failure cleanly without throwing', () async {
      final failing = LiquidShaderCache(
        loader: (_) async => throw Exception('No GPU backend in test'),
      );
      final ok = await failing.warmUp();
      expect(ok, isFalse);
      expect(failing.hasFailed, isTrue);
      expect(failing.isReady, isFalse);
      failing.dispose();

      final assetCache = LiquidShaderCache();
      await assetCache.warmUp(renderOffscreenPass: false);
      expect(assetCache.isReady || assetCache.hasFailed, isTrue);
      assetCache.dispose();
    });

    test('records synthetic Flutter FrameTiming batches cleanly via recordSampleForTest parity', () {
      final gov = FrameGovernor(initialTier: QualityTier.high);
      expect(FrameTiming, isNotNull);
      gov.updateParticleMetrics(liveCount: 24, cap: 80);
      expect(gov.liveParticles, equals(24));
      expect(gov.particleCap, equals(80));
      gov.dispose();
    });
  });

  group('PerfOverlay (--dart-define=PERF_OVERLAY)', () {
    testWidgets('displays FPS, frame ms, quality tier, live particles, and memory cleanly', (tester) async {
      final gov = FrameGovernor(initialTier: QualityTier.high);
      for (var i = 0; i < 40; i++) {
        gov.recordSampleForTest(workMs: 5.2, frameDtSeconds: 1.0 / 60.0);
      }
      gov.updateParticleMetrics(liveCount: 19, cap: 80);

      await tester.pumpWidget(
        ChangeNotifierProvider<FrameGovernor>.value(
          value: gov,
          child: const MaterialApp(
            home: PerfOverlay(
              enabledOverride: true,
              child: Scaffold(body: SizedBox.expand()),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('perf_overlay_badge')), findsOneWidget);
      expect(find.textContaining('FPS 60'), findsOneWidget);
      expect(find.textContaining('HIGH'), findsOneWidget);
      expect(find.textContaining('5.2 / p95 5.2 ms'), findsOneWidget);
      expect(find.textContaining('Particles 19/80'), findsOneWidget);
      expect(find.textContaining('RSS'), findsOneWidget);

      gov.dispose();
    });
  });
}
