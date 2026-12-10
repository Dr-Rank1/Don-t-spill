import 'dart:io' show ProcessInfo;
import 'dart:math' as math;

import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/core/frame_governor.dart';
import 'package:dont_spill/core/local_stats.dart';
import 'package:dont_spill/core/save_service.dart';
import 'package:dont_spill/core/save_storage_stub.dart';
import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/data/level_spec.dart';
import 'package:dont_spill/data/world_spec.dart';
import 'package:dont_spill/game/hello_glass_controller.dart';
import 'package:dont_spill/game/player_progress.dart';
import 'package:dont_spill/game/player_settings.dart';
import 'package:dont_spill/game/replay_progress.dart';
import 'package:dont_spill/monetization/ad_service.dart';
import 'package:dont_spill/render/liquid_painter.dart';
import 'package:dont_spill/ui/dev/perf_overlay.dart';
import 'package:dont_spill/ui/game_screen.dart';
import 'package:dont_spill/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _BenchmarkRow {
  const _BenchmarkRow({
    required this.worldId,
    required this.levelId,
    required this.tier,
    required this.pumpAvgMs,
    required this.pumpP95Ms,
    required this.pumpMaxMs,
    required this.rasterAvgMs,
    required this.rasterP95Ms,
    required this.tierBShaderReady,
    required this.liveParticles,
    required this.particleCap,
    required this.rssMb,
  });

  final String worldId;
  final String levelId;
  final QualityTier tier;
  final double pumpAvgMs;
  final double pumpP95Ms;
  final double pumpMaxMs;
  final double rasterAvgMs;
  final double rasterP95Ms;
  final bool tierBShaderReady;
  final int liveParticles;
  final int particleCap;
  final double? rssMb;
}

double _percentile(List<double> sorted, double p) {
  if (sorted.isEmpty) {
    return 0.0;
  }
  final idx = ((sorted.length - 1) * p).round().clamp(0, sorted.length - 1);
  return sorted[idx];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const worldBenchLevels = <(String, String)>[
    ('mama_chai_stall', 'w1_l06'),
    ('matatu_ride', 'w2_l06'),
    ('harambee_wedding', 'w3_l06'),
    ('lamu_dhow', 'w4_l06'),
    ('mara_sundowner', 'w5_l06'),
    ('orbit_cafe', 'w6_l06'),
  ];

  late List<WorldSpec> worlds;
  late List<LevelSpec> levels;
  late LiquidShaderCache shaderCache;

  setUpAll(() async {
    worlds = await WorldCatalog.loadAll();
    levels = await LevelCatalog.loadAll();
    shaderCache = LiquidShaderCache();
    await shaderCache.warmUp(renderOffscreenPass: true);
  });

  tearDownAll(() {
    shaderCache.dispose();
  });

  testWidgets(
    'Benchmarks all 6 worlds across high, medium, and low QualityTiers with PerfOverlay active',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final rows = <_BenchmarkRow>[];

      // Pre-warm Dart VM JIT across GameScreen + StageViewport before timing World 1.
      {
        final warmSettings = PlayerSettings(
          hasCompletedFirstLaunch: true,
          tutorialSkipped: true,
          qualityTier: QualityTier.high,
          manualQualityOverride: true,
        );
        final warmProgress = PlayerProgress()..setWorldAndLevelData(worlds, levels);
        final warmReplay = ReplayProgress();
        final warmStats = LocalStats();
        final warmSave = SaveService(storage: MemorySaveStorageBackend());
        final warmAds = AdService(analytics: warmStats);
        final warmGov = FrameGovernor(initialTier: QualityTier.high, manualOverride: true);
        final warmCtrl = HelloGlassController(
          tiltSource: DebugTiltSource(),
          wakelockToggler: (_) async {},
        );
        await tester.pumpWidget(
          MultiProvider(
            key: const ValueKey<String>('warmup_jit'),
            providers: [
              ChangeNotifierProvider<PlayerSettings>.value(value: warmSettings),
              ChangeNotifierProvider<PlayerProgress>.value(value: warmProgress),
              ChangeNotifierProvider<ReplayProgress>.value(value: warmReplay),
              ChangeNotifierProvider<LocalStats>.value(value: warmStats),
              Provider<AnalyticsService>.value(value: warmStats.asAnalyticsService()),
              Provider<SaveService>.value(value: warmSave),
              ChangeNotifierProvider<AdService>.value(value: warmAds),
              ChangeNotifierProvider<FrameGovernor>.value(value: warmGov),
              ChangeNotifierProvider<HelloGlassController>.value(value: warmCtrl),
              Provider<LiquidShaderCache>.value(value: shaderCache),
            ],
            child: PerfOverlay(
              enabledOverride: true,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AppTheme.build(),
                home: GameScreen(
                  initialLevelId: 'w1_l01',
                  levelsOverride: levels,
                  worldsOverride: worlds,
                  tiltSourceFactory: () => DebugTiltSource(),
                ),
              ),
            ),
          ),
        );
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        warmCtrl.dispose();
        warmGov.dispose();
        warmAds.dispose();
        warmSettings.dispose();
        warmProgress.dispose();
        warmReplay.dispose();
        warmStats.dispose();
      }

      for (final (worldId, levelId) in worldBenchLevels) {
        final spec = levels.firstWhere((l) => l.id == levelId);
        expect(spec.worldId, equals(worldId));

        for (final tier in QualityTier.values) {
          final settings = PlayerSettings(
            hasCompletedFirstLaunch: true,
            tutorialSkipped: true,
            qualityTier: tier,
            manualQualityOverride: true,
          );
          final progress = PlayerProgress()..setWorldAndLevelData(worlds, levels);
          final replay = ReplayProgress();
          final stats = LocalStats();
          final save = SaveService(storage: MemorySaveStorageBackend());
          final ads = AdService(analytics: stats);
          final governor = FrameGovernor(
            initialTier: tier,
            manualOverride: true,
          );
          final helloCtrl = HelloGlassController(
            tiltSource: DebugTiltSource(),
            wakelockToggler: (_) async {},
          );
          final boundaryKey = GlobalKey();

          await tester.pumpWidget(
            MultiProvider(
              key: ValueKey<String>('${worldId}_${tier.name}'),
              providers: [
                ChangeNotifierProvider<PlayerSettings>.value(value: settings),
                ChangeNotifierProvider<PlayerProgress>.value(value: progress),
                ChangeNotifierProvider<ReplayProgress>.value(value: replay),
                ChangeNotifierProvider<LocalStats>.value(value: stats),
                Provider<AnalyticsService>.value(value: stats.asAnalyticsService()),
                Provider<SaveService>.value(value: save),
                ChangeNotifierProvider<AdService>.value(value: ads),
                ChangeNotifierProvider<FrameGovernor>.value(value: governor),
                ChangeNotifierProvider<HelloGlassController>.value(value: helloCtrl),
                Provider<LiquidShaderCache>.value(value: shaderCache),
              ],
              child: PerfOverlay(
                enabledOverride: true,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: AppTheme.build(),
                  home: RepaintBoundary(
                    key: boundaryKey,
                    child: GameScreen(
                      initialLevelId: levelId,
                      levelsOverride: levels,
                      worldsOverride: worlds,
                      tiltSourceFactory: () => DebugTiltSource(),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.runAsync(() async {
            await Future<void>.delayed(const Duration(milliseconds: 40));
          });
          await tester.pump();

          // Engage Bot so Baraka walks & exercises parallax/particles/hazards.
          await tester.tap(find.byKey(const Key('game_bot_button')));
          await tester.pump();

          // Verify PerfOverlay badge rendered the pinned tier label cleanly.
          expect(find.byKey(const Key('perf_overlay_badge')), findsOneWidget);
          expect(
            find.textContaining('${tier.name.toUpperCase()} (MAN)'),
            findsOneWidget,
          );

          // Warmup frames to stabilize caches.
          for (var i = 0; i < 20; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }

          final pumpSamplesMs = <double>[];
          final rasterSamplesMs = <double>[];
          var maxLiveParticles = 0;
          final sw = Stopwatch();

          const measuredFrames = 90;
          for (var i = 0; i < measuredFrames; i++) {
            sw
              ..reset()
              ..start();
            await tester.pump(const Duration(milliseconds: 16));
            sw.stop();
            final pumpMs = sw.elapsedMicroseconds / 1000.0;
            pumpSamplesMs.add(pumpMs);

            maxLiveParticles = math.max(maxLiveParticles, governor.liveParticles);

            // Sample full-screen software rasterization every 3rd frame.
            if (i % 3 == 0) {
              final renderObj = boundaryKey.currentContext?.findRenderObject();
              if (renderObj is RenderRepaintBoundary) {
                sw
                  ..reset()
                  ..start();
                final img = renderObj.toImageSync(pixelRatio: 1.0);
                sw.stop();
                img.dispose();
                rasterSamplesMs.add(sw.elapsedMicroseconds / 1000.0);
              }
            }
          }

          final sortedPump = List<double>.of(pumpSamplesMs)..sort();
          final sortedRaster = List<double>.of(rasterSamplesMs)..sort();
          final pumpAvg =
              pumpSamplesMs.reduce((a, b) => a + b) / pumpSamplesMs.length;
          final rasterAvg = sortedRaster.isEmpty
              ? 0.0
              : sortedRaster.reduce((a, b) => a + b) / sortedRaster.length;

          rows.add(
            _BenchmarkRow(
              worldId: worldId,
              levelId: levelId,
              tier: tier,
              pumpAvgMs: pumpAvg,
              pumpP95Ms: _percentile(sortedPump, 0.95),
              pumpMaxMs: sortedPump.last,
              rasterAvgMs: rasterAvg,
              rasterP95Ms: _percentile(sortedRaster, 0.95),
              tierBShaderReady: shaderCache.isReady,
              liveParticles: maxLiveParticles,
              particleCap: governor.particleCap,
              rssMb: governor.currentRssMb ??
                  (ProcessInfo.currentRss / (1024.0 * 1024.0)),
            ),
          );

          // Cleanly dispose widget tree before next world/tier iteration.
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          helloCtrl.dispose();
          governor.dispose();
          ads.dispose();
          settings.dispose();
          progress.dispose();
          replay.dispose();
          stats.dispose();
        }
      }

      debugPrint(
        'BENCH_HEADER|world|level|tier|pump_avg_ms|pump_p95_ms|pump_max_ms|'
        'raster_avg_ms|raster_p95_ms|shader_tier_b|peak_particles|cap|rss_mb',
      );
      for (final row in rows) {
        debugPrint(
          'BENCH_ROW|${row.worldId}|${row.levelId}|${row.tier.name}|'
          '${row.pumpAvgMs.toStringAsFixed(2)}|'
          '${row.pumpP95Ms.toStringAsFixed(2)}|'
          '${row.pumpMaxMs.toStringAsFixed(2)}|'
          '${row.rasterAvgMs.toStringAsFixed(2)}|'
          '${row.rasterP95Ms.toStringAsFixed(2)}|'
          '${row.tierBShaderReady}|'
          '${row.liveParticles}|'
          '${row.particleCap}|'
          '${row.rssMb?.toStringAsFixed(1) ?? "N/A"}',
        );
      }

      expect(rows.length, equals(worldBenchLevels.length * QualityTier.values.length));
    },
  );
}
