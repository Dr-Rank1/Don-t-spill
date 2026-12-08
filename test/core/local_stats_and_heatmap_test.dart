import 'package:dont_spill/core/local_stats.dart';
import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/data/level_spec.dart';
import 'package:dont_spill/data/world_spec.dart';
import 'package:dont_spill/game/level_runner.dart';
import 'package:dont_spill/game/player_progress.dart';
import 'package:dont_spill/ui/dev/heatmap_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalStats Analytics & HeatmapScreen', () {
    test('records attempts, fail x-position, final %, steadiness, and first spill hazard cleanly', () async {
      final level = await LevelCatalog.loadLevel('w1_l03');
      final world = await WorldCatalog.loadWorld('mama_chai_stall');
      final stats = LocalStats();

      final runner = LevelRunner(
        level: level,
        world: world,
        tiltSource: DebugTiltSource(),
        wakelockToggler: (_) async {},
        analytics: stats,
      );

      // Tilting steeply first produces real spills and first-spill hazard
      // attribution; draining to low level triggers deterministic spill fail.
      runner.setDebugRoll(0.65);
      for (var step = 0; step < 120 * 6 && runner.isPlaying; step++) {
        runner.stepManualForTest(1.0 / 120.0);
      }
      runner.sim.setColumnHeightsForTest(
        List<double>.filled(
          runner.sim.columns,
          runner.sim.rimHeightMeters * 0.01,
        ),
      );
      for (
        var step = 0;
        step < 120 * 5 &&
            runner.status != LevelRunStatus.spilledFail &&
            runner.status != LevelRunStatus.delivered;
        step++
      ) {
        runner.stepManualForTest(1.0 / 120.0);
      }

      final recorded = stats.statsFor('w1_l03');
      expect(recorded.attempts, greaterThanOrEqualTo(1));
      expect(recorded.fails, equals(1));
      expect(recorded.failXPositions, isNotEmpty);
      expect(recorded.firstSpillHazards, isNotEmpty);
      expect(recorded.spillBins.reduce((a, b) => a + b), greaterThan(0));
      runner.dispose();
    });

    testWidgets('HeatmapScreen renders per-level spill bars on 360x800 without overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final stats = LocalStats()
        ..logLevelAttemptStart(levelId: 'w1_l03')
        ..logSpillEvent(
          levelId: 'w1_l03',
          normalizedCourseX: 0.45,
          hazardType: 'pothole',
        )
        ..logLevelEnded(
          levelId: 'w1_l03',
          finalPercent: 0.72,
          steadiness: 0.65,
          didSpillFail: true,
          failXNorm: 0.62,
          firstSpillHazard: 'pothole',
        );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LocalStats>.value(value: stats),
            ChangeNotifierProvider<PlayerProgress>(create: (_) => PlayerProgress()),
          ],
          child: const MaterialApp(home: HeatmapScreen()),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('heatmap_screen')), findsOneWidget);
      expect(find.byKey(const Key('heatmap_row_w1_l03')), findsOneWidget);
      expect(find.textContaining('pothole'), findsOneWidget);
    });
  });
}
