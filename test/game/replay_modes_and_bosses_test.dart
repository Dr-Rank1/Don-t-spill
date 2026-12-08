import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/data/level_spec.dart';
import 'package:dont_spill/data/save_store.dart';
import 'package:dont_spill/data/world_spec.dart';
import 'package:dont_spill/game/achievements.dart';
import 'package:dont_spill/game/hello_glass_controller.dart';
import 'package:dont_spill/game/level_generator.dart';
import 'package:dont_spill/game/level_runner.dart';
import 'package:dont_spill/game/marathon_generator.dart';
import 'package:dont_spill/game/player_progress.dart';
import 'package:dont_spill/game/player_settings.dart';
import 'package:dont_spill/game/replay_progress.dart';
import 'package:dont_spill/game/scoring.dart';
import 'package:dont_spill/main.dart';
import 'package:dont_spill/render/achievement_icon_painter.dart';
import 'package:dont_spill/sim/bot_player.dart';
import 'package:dont_spill/ui/daily_screen.dart';
import 'package:dont_spill/ui/relay_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<WorldSpec> worlds;
  late List<LevelSpec> levels;
  late Map<String, WorldSpec> worldMap;

  setUpAll(() async {
    worlds = await WorldCatalog.loadAll();
    levels = await LevelCatalog.loadAll();
    worldMap = {for (final w in worlds) w.id: w};
  });

  group('Daily Delivery UTC Seed, Determinism, Official vs Practice & Streak', () {
    test('daily seed uses canonical YYYYMMDD UTC date identical across timezones', () {
      // Same exact UTC instant represented in UTC-5 and UTC+3.
      final nairobiTime = DateTime.parse('2026-12-08T02:30:00+03:00'); // 23:30Z Dec 7
      final londonDec7 = DateTime.utc(2026, 12, 7, 23, 30);
      expect(
        LevelGenerator.dailySeedForDate(nairobiTime),
        equals(20261207),
      );
      expect(
        LevelGenerator.dailySeedForDate(londonDec7),
        equals(LevelGenerator.dailySeedForDate(nairobiTime)),
      );

      // Same UTC calendar day from Tokyo (+09) vs New York (-05) -> 20261208.
      final tokyoDec8 = DateTime.parse('2026-12-08T21:00:00+09:00'); // 12:00Z Dec 8
      final nycDec8 = DateTime.parse('2026-12-08T08:00:00-05:00'); // 13:00Z Dec 8
      final seedA = LevelGenerator.dailySeedForDate(tokyoDec8);
      final seedB = LevelGenerator.dailySeedForDate(nycDec8);
      expect(seedA, equals(20261208));
      expect(seedB, equals(20261208));

      final genA = LevelGenerator(
        world: 'matatu_ride',
        difficulty: 0.58,
        seed: seedA,
      ).generate(isDaily: true);
      final genB = LevelGenerator(
        world: 'matatu_ride',
        difficulty: 0.58,
        seed: seedB,
      ).generate(isDaily: true);

      expect(genA.events.length, equals(genB.events.length));
      for (var i = 0; i < genA.events.length; i++) {
        expect(genA.events[i].atMeters, equals(genB.events[i].atMeters));
        expect(genA.events[i].type, equals(genB.events[i].type));
        expect(genA.events[i].magnitude, equals(genB.events[i].magnitude));
      }
    });

    test('only first attempt per UTC day counts for official score & 7-day streak persists', () {
      final store = InMemorySaveStore();
      var currentUtc = DateTime.utc(2026, 12, 1, 9, 0);
      final replay = ReplayProgress(
        store: store,
        nowProvider: () => currentUtc,
      );
      final sampleLevel = levels.first;

      final officialScore = ScoringCalculator.compute(
        level: sampleLevel,
        remainingFraction: 0.94,
        spilledFraction: 0.02,
        averageSloshEnergy: 0.14,
        elapsedSeconds: 16.0,
        sneakySipCount: 0,
      );
      final practiceBetterScore = ScoringCalculator.compute(
        level: sampleLevel,
        remainingFraction: 0.99,
        spilledFraction: 0.001,
        averageSloshEnergy: 0.05,
        elapsedSeconds: 14.0,
        sneakySipCount: 0,
      );

      final r1 = replay.recordDailyRun(
        score: officialScore,
        drinkId: 'chai',
        cupId: 'tumbler',
        emojiSummary: '🟩🟩🟩🟩🟩 94%',
        bestStarsByLevel: const <String, int>{},
        utcDate: currentUtc,
      );
      expect(r1.isOfficialAttempt, isTrue);
      expect(r1.streak, equals(1));
      expect(r1.record.officialPercent, closeTo(0.94, 1e-6));

      // Second attempt on the exact same UTC day must be marked Practice only.
      final r2 = replay.recordDailyRun(
        score: practiceBetterScore,
        drinkId: 'chai',
        cupId: 'tumbler',
        emojiSummary: '🟩🟩🟩🟩🟩✨ 99%',
        bestStarsByLevel: const <String, int>{},
        utcDate: currentUtc,
      );
      expect(r2.isOfficialAttempt, isFalse);
      expect(r2.record.practiceRunsCount, equals(1));
      expect(r2.record.officialPercent, closeTo(0.94, 1e-6));

      // Complete 6 more consecutive UTC days -> streak hits 7 & unlocks Daily Streak of 7!
      for (var dayOffset = 1; dayOffset <= 6; dayOffset++) {
        currentUtc = DateTime.utc(2026, 12, 1 + dayOffset, 10, 0);
        replay.recordDailyRun(
          score: officialScore,
          drinkId: 'chai',
          cupId: 'tumbler',
          emojiSummary: '🟩🟩🟩🟩🟩 94%',
          bestStarsByLevel: const <String, int>{},
          utcDate: currentUtc,
        );
      }

      // Reload from SaveStore to prove local persistence survives fresh session.
      final restored = ReplayProgress(
        store: store,
        nowProvider: () => currentUtc,
      );
      expect(restored.dailyStreak, equals(7));
      expect(restored.isUnlocked(AchievementId.dailyFirst), isTrue);
      expect(restored.isUnlocked(AchievementId.dailyStreak7), isTrue);
    });
  });

  group('Endless Marathon Mode & Top 10 Persistence', () {
    test('marathon blocks sneaky sips, streams beyond 200 m checkpoints, computes score & keeps top 10', () {
      const gen = MarathonGenerator(
        worldId: 'mama_chai_stall',
        seed: 777,
        baseSpeed: 1.0,
      );
      final chunkA = gen.generateChunk(chunkIndex: 0);
      final chunkB = const MarathonGenerator(
        worldId: 'mama_chai_stall',
        seed: 777,
        baseSpeed: 1.0,
      ).generateChunk(chunkIndex: 0);
      expect(chunkA.length, equals(chunkB.length));
      for (var i = 0; i < chunkA.length; i++) {
        expect(chunkA[i].atMeters, equals(chunkB[i].atMeters));
        expect(chunkA[i].type, equals(chunkB[i].type));
      }

      final spec = gen.buildInitialSpec();
      final runner = LevelRunner(
        level: spec,
        world: worldMap[spec.worldId]!,
        tiltSource: DebugTiltSource(),
        wakelockToggler: (_) async {},
        autoStartBot: true,
        botSkill: BotSkill.expert,
        isMarathon: true,
        marathonSeed: 777,
      );

      // Sip attempt must NOT reduce fill in Marathon.
      final fillBeforeSip = runner.effectiveRemainingFraction;
      runner.setEmergencySipHeld(true);
      for (var i = 0; i < 60; i++) {
        runner.stepManualForTest(1.0 / 120.0);
      }
      expect(runner.trayState.sneakySipCount, equals(0));
      expect(
        runner.effectiveRemainingFraction,
        closeTo(fillBeforeSip, 1e-6),
      );
      runner.setEmergencySipHeld(false);

      // Simulate past 200 m & 400 m checkpoints (walk speed = 1.5 m/s -> ~280s).
      for (var step = 0; step < 120 * 300 && runner.distanceMeters < 415.0; step++) {
        runner.stepManualForTest(1.0 / 120.0);
      }
      expect(runner.distanceMeters, greaterThan(400.0));
      expect(runner.marathonCheckpointsReached, greaterThanOrEqualTo(2));

      final banked = runner.bankAndFinishMarathon();
      expect(banked.didSpillFail, isFalse);
      final expectedScore = MarathonScoreEntry.computeScore(
        distanceMeters: runner.distanceMeters,
        remainingFraction: runner.effectiveRemainingFraction,
      );
      expect(runner.marathonScore, equals(expectedScore));
      runner.dispose();

      // Top 10 persistence & descending sort check.
      final store = InMemorySaveStore();
      final replay = ReplayProgress(store: store);
      for (var i = 1; i <= 14; i++) {
        replay.recordMarathonRun(
          distanceMeters: i * 100.0,
          remainingFraction: 0.80,
          drinkId: 'chai',
          cupId: 'tumbler',
          bestStarsByLevel: const <String, int>{},
        );
      }
      final savedTop10 = ReplayProgress(store: store).marathonTop10;
      expect(savedTop10.length, equals(10));
      expect(savedTop10.first.score, equals(1400 * 80));
      expect(savedTop10.last.score, equals(500 * 80));
    });
  });

  group('All 6 Boss Levels + Tray of Three Multi-Cup Physics & Performance Gate', () {
    test('Expert bot beats every single boss (W1-W6 including Tray of Three)', () {
      const bossIds = <String>[
        'w1_l06',
        'w2_l06',
        'w3_l06',
        'w4_l06',
        'w5_l06',
        'w6_l06',
      ];
      for (final id in bossIds) {
        final boss = levels.firstWhere((l) => l.id == id);
        expect(boss.isBoss, isTrue, reason: '$id should be marked isBoss');
        final runner = LevelRunner(
          level: boss,
          world: worldMap[boss.worldId]!,
          tiltSource: DebugTiltSource(),
          wakelockToggler: (_) async {},
        );
        final score = runner.runHeadlessWithBot(skill: BotSkill.expert);
        expect(
          score.isCleared,
          isTrue,
          reason: '$id (${boss.title}) failed by Expert bot (${score.finalPercent})',
        );
        expect(
          score.stars,
          equals(3),
          reason: '$id (${boss.title}) earned ${score.stars}★ instead of 3★',
        );
        runner.dispose();
      }
    });

    test('w1_l06 escalates shove spacing cleanly', () {
      final w1Boss = levels.firstWhere((l) => l.id == 'w1_l06');
      final shoves = w1Boss.events
          .where((e) => e.type.jsonName == 'shove')
          .toList();
      expect(shoves.length, greaterThanOrEqualTo(6));
      final firstGap = shoves[1].atMeters - shoves[0].atMeters;
      final lastGap = shoves.last.atMeters - shoves[shoves.length - 2].atMeters;
      expect(lastGap, lessThan(firstGap));
    });

    test('Tray of Three runs 3x 16-col sims, rotational offset accel, <20% cup fail & 16->12 col gate', () {
      final w3Boss = levels.firstWhere((l) => l.id == 'w3_l06');
      expect(w3Boss.isTrayOfThree, isTrue);

      final runner = LevelRunner(
        level: w3Boss,
        world: worldMap[w3Boss.worldId]!,
        tiltSource: DebugTiltSource(),
        wakelockToggler: (_) async {},
      );
      expect(runner.activeCupCount, equals(3));
      for (final s in runner.cupSims) {
        expect(s.columns, equals(16));
      }

      // Tilt rapidly back & forth so tray angular acceleration kicks outer cups differentially.
      for (var i = 0; i < 40; i++) {
        runner.setDebugRoll(i.isEven ? 0.50 : -0.50);
        runner.stepManualForTest(1.0 / 120.0);
      }
      final leftMeanRightHalf = runner.cupSims[0].heights[15];
      final centerRightHalf = runner.cupSims[1].heights[15];
      final rightMeanRightHalf = runner.cupSims[2].heights[15];
      expect(
        (leftMeanRightHalf - rightMeanRightHalf).abs(),
        greaterThan(1e-5),
      );
      expect(
        (leftMeanRightHalf - centerRightHalf).abs(),
        greaterThan(1e-6),
      );

      // Auto-downgrade performance gate: > 10.5 ms frame work drops 16 -> 12 cols preserving volume.
      final preVols = runner.cupSims.map((s) => s.remainingFraction).toList();
      runner.simulateSlowFrameBudgetForTest(14.0, frames: 6);
      expect(runner.didPerformanceDowngrade, isTrue);
      for (var c = 0; c < 3; c++) {
        expect(runner.cupSims[c].columns, equals(12));
        expect(
          runner.cupSims[c].remainingFraction,
          closeTo(preVols[c], 0.015),
        );
      }

      // Dropping ANY single cup below 20% immediately fails the run.
      final lowHeights = List<double>.filled(
        runner.cupSims[0].columns,
        runner.cupSims[0].rimHeightMeters * 0.14,
      );
      runner.cupSims[0].setColumnHeightsForTest(lowHeights);
      runner.stepManualForTest(1.0 / 120.0);
      expect(runner.anyCupUnder20Fail, isTrue);
      expect(runner.status, equals(LevelRunStatus.finalDrop));
      for (var i = 0; i < 180 && runner.isPlaying; i++) {
        runner.stepManualForTest(1.0 / 120.0);
      }
      expect(runner.isSpillFail, isTrue);
      runner.dispose();
    });
  });

  group('All 20 Procedural Achievements & Shape Icons', () {
    test('defines 20 unique achievements, unlocks requested milestones, and paints every emblem cleanly', () {
      expect(AchievementCatalog.all.length, equals(20));
      final keys = AchievementCatalog.all.map((e) => e.storageKey).toSet();
      expect(keys.length, equals(20));

      final w1Stars = <String, int>{
        'w1_l01': 3,
        'w1_l02': 3,
        'w1_l03': 3,
        'w1_l04': 3,
        'w1_l05': 3,
        'w1_l06': 3,
      };
      final bossStars = <String, int>{
        ...w1Stars,
        'w2_l06': 3,
        'w3_l06': 3,
        'w4_l06': 3,
        'w5_l06': 3,
        'w6_l06': 3,
      };

      final sample = levels.first;
      final store = InMemorySaveStore();
      final replay = ReplayProgress(store: store);

      // 1. Zero spill + Milkshake cherry intact + Coaster absorbed + 10 sneaky sips + Monkey 100% + Tray 3 > 80%.
      final s1 = ScoringCalculator.compute(
        level: sample,
        remainingFraction: 0.996,
        spilledFraction: 0.001,
        averageSloshEnergy: 0.08,
        elapsedSeconds: 18.0,
        sneakySipCount: 10,
        coasterAbsorbedFraction: 0.02,
      );
      replay.recordCampaignRun(
        run: AchievementRunContext(
          score: s1,
          drinkId: 'milkshake',
          cupId: 'tumbler',
          survivedMonkeyAmbushAt100: true,
        ),
        bestStarsByLevel: bossStars,
      );

      final tray3Level = levels.firstWhere((l) => l.id == 'w3_l06');
      final tray3Score = ScoringCalculator.compute(
        level: tray3Level,
        remainingFraction: 0.89,
        spilledFraction: 0.05,
        averageSloshEnergy: 0.16,
        elapsedSeconds: 19.0,
        sneakySipCount: 0,
      );
      replay.recordCampaignRun(
        run: AchievementRunContext(
          score: tray3Score,
          drinkId: 'chai',
          cupId: 'tumbler',
          cupCount: 3,
          minCupRemainingFraction: 0.84,
        ),
        bestStarsByLevel: bossStars,
      );

      expect(replay.isUnlocked(AchievementId.firstDelivery), isTrue);
      expect(replay.isUnlocked(AchievementId.firstZeroSpill), isTrue);
      expect(replay.isUnlocked(AchievementId.w1ThreeStars), isTrue);
      expect(replay.isUnlocked(AchievementId.bossHunter), isTrue);
      expect(replay.isUnlocked(AchievementId.tenSneakySips), isTrue);
      expect(replay.isUnlocked(AchievementId.monkeyAmbush100), isTrue);
      expect(replay.isUnlocked(AchievementId.trayThreeAbove80), isTrue);
      expect(replay.isUnlocked(AchievementId.cherrySaver), isTrue);
      expect(replay.isUnlocked(AchievementId.coasterSave), isTrue);
      expect(replay.isUnlocked(AchievementId.orbitChampion), isTrue);

      // Render every procedural geometric emblem cleanly on Canvas.
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      for (final spec in AchievementCatalog.all) {
        AchievementIconPainter(
          emblem: spec.emblem,
          accentColor: Color(spec.accentHex),
          unlocked: true,
        ).paint(canvas, const Size(48, 48));
      }
      final picture = recorder.endRecording();
      picture.dispose();
    });
  });

  group('UI Reachability from Home + Daily Share PNG + Relay Podium', () {
    testWidgets('all replay modes reachable from Home on 360x800 without overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = InMemorySaveStore();
      await tester.pumpWidget(
        DontSpillApp(
          entryMode: AppEntryMode.homeDirect,
          autoInitServices: false,
          saveStore: store,
          tiltSourceFactory: () => DebugTiltSource(),
          controllerFactory: () => HelloGlassController(
            tiltSource: DebugTiltSource(),
            wakelockToggler: (_) async {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      for (final btnKey in const <String>[
        'home_daily_button',
        'home_marathon_button',
        'home_relay_button',
        'home_badges_button',
      ]) {
        expect(find.byKey(Key(btnKey)), findsOneWidget);
        expect(
          tester.getSize(find.byKey(Key(btnKey))).height,
          greaterThanOrEqualTo(48.0),
        );
      }

      // Open Marathon -> verify leaderboard card & start button -> go Back.
      await tester.tap(find.byKey(const Key('home_marathon_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('marathon_screen')), findsOneWidget);
      await tester.tap(find.byKey(const Key('marathon_back_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Open Achievements -> verify 20 cards render -> go Back.
      await tester.tap(find.byKey(const Key('home_badges_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('achievements_screen')), findsOneWidget);
      expect(find.byKey(const Key('achievements_count_badge')), findsOneWidget);
      await tester.tap(find.byKey(const Key('achievements_back_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Open Relay -> verify lobby -> go Back.
      await tester.tap(find.byKey(const Key('home_relay_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('relay_screen')), findsOneWidget);
      expect(find.byKey(const Key('relay_start_p1_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('relay_back_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Open Daily -> verify daily screen renders without overflow -> go Back.
      await tester.tap(find.byKey(const Key('home_daily_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('daily_screen')), findsOneWidget);
      await tester.tap(find.byKey(const Key('daily_back_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('Daily Screen renders Share Card & captures PNG bytes via RepaintBoundary', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = InMemorySaveStore();
      final fixedUtc = DateTime.utc(2026, 12, 8, 12, 0);
      final replay = ReplayProgress(
        store: store,
        nowProvider: () => fixedUtc,
      );
      replay.recordDailyRun(
        score: ScoringCalculator.compute(
          level: levels.first,
          remainingFraction: 0.92,
          spilledFraction: 0.03,
          averageSloshEnergy: 0.14,
          elapsedSeconds: 18.0,
          sneakySipCount: 0,
        ),
        drinkId: 'chai',
        cupId: 'tumbler',
        emojiSummary: '🥃 🟩🟩🟩🟩🟩 92% ⭐⭐⭐ 🔥1',
        bestStarsByLevel: const <String, int>{},
        utcDate: fixedUtc,
      );

      Uint8List? sharedPng;
      String? sharedText;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PlayerSettings>(
              create: (_) => PlayerSettings(),
            ),
            ChangeNotifierProvider<PlayerProgress>(
              create: (_) => PlayerProgress(),
            ),
            ChangeNotifierProvider<ReplayProgress>.value(value: replay),
          ],
          child: MaterialApp(
            home: DailyScreen(
              utcDateOverride: fixedUtc,
              shareOverride: (png, text) async {
                sharedPng = png;
                sharedText = text;
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('daily_share_card_widget')), findsOneWidget);
      expect(find.byKey(const Key('daily_share_glass_graphic')), findsOneWidget);
      expect(find.byKey(const Key('daily_share_emoji_line')), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('daily_share_button')));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();

      expect(sharedPng, isNotNull);
      // Verify standard PNG file header magic bytes `[0x89, P, N, G]`.
      expect(sharedPng!.sublist(0, 4), equals(<int>[137, 80, 78, 71]));
      expect(sharedText, contains('92%'));
    });

    testWidgets('Pass-and-Play Relay Podium compares P1 vs P2 side by side with funny caption', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sample = levels.first;
      final p1 = ScoringCalculator.compute(
        level: sample,
        remainingFraction: 0.91,
        spilledFraction: 0.04,
        averageSloshEnergy: 0.12,
        elapsedSeconds: 18.0,
        sneakySipCount: 0,
      );
      final p2 = ScoringCalculator.compute(
        level: sample,
        remainingFraction: 0.62,
        spilledFraction: 0.28,
        averageSloshEnergy: 0.35,
        elapsedSeconds: 20.0,
        sneakySipCount: 1,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PlayerSettings>(
              create: (_) => PlayerSettings(),
            ),
            ChangeNotifierProvider<PlayerProgress>(
              create: (_) => PlayerProgress(),
            ),
            ChangeNotifierProvider<ReplayProgress>(
              create: (_) => ReplayProgress(store: InMemorySaveStore()),
            ),
          ],
          child: MaterialApp(
            home: RelayScreen(
              initialPhase: RelayPhase.podium,
              initialP1Score: p1,
              initialP2Score: p2,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('relay_podium_view')), findsOneWidget);
      expect(find.byKey(const Key('relay_podium_p1')), findsOneWidget);
      expect(find.byKey(const Key('relay_podium_p2')), findsOneWidget);
      expect(find.byKey(const Key('relay_podium_caption')), findsOneWidget);
      expect(find.text('1st Place'), findsOneWidget);
      expect(find.text('2nd Place'), findsOneWidget);
      expect(find.text('91%'), findsOneWidget);
      expect(find.text('62%'), findsOneWidget);
    });
  });
}
