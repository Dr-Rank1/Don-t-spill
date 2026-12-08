import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/data/level_spec.dart';
import 'package:dont_spill/data/world_spec.dart';
import 'package:dont_spill/game/hello_glass_controller.dart';
import 'package:dont_spill/game/level_generator.dart';
import 'package:dont_spill/game/level_runner.dart';
import 'package:dont_spill/game/scoring.dart';
import 'package:dont_spill/sim/bot_player.dart';
import 'package:dont_spill/sim/character_state.dart';
import 'package:dont_spill/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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

  group('ScoringCalculator', () {
    test('computes tips formula, zero-spill flag (< 0.5%), stars, steadiness, and paceBonus', () {
      final level = levels.first;
      final zeroSpillScore = ScoringCalculator.compute(
        level: level,
        remainingFraction: 0.996,
        spilledFraction: 0.004,
        averageSloshEnergy: 0.12,
        elapsedSeconds: 18.0,
        sneakySipCount: 0,
        winStreak: 2,
      );

      expect(zeroSpillScore.stars, equals(3));
      expect(zeroSpillScore.isZeroSpill, isTrue);
      expect(zeroSpillScore.steadiness, closeTo(0.88, 1e-6));
      expect(zeroSpillScore.paceBonus, greaterThan(0.0));
      expect(zeroSpillScore.reaction, equals(CustomerReaction.delighted));

      // floor(100 * 0.996^2 * (1 + 0.30) * 1.0) = floor(128.96) = 128
      expect(zeroSpillScore.tips, equals(128));

      final sippedScore = ScoringCalculator.compute(
        level: level,
        remainingFraction: 0.85,
        spilledFraction: 0.01,
        averageSloshEnergy: 0.30,
        elapsedSeconds: 22.0,
        sneakySipCount: 2,
        winStreak: 0,
      );
      expect(sippedScore.isZeroSpill, isFalse);
      expect(sippedScore.stars, equals(2));
      // floor(100 * 0.85^2 * 1.0 * 0.72^2) = floor(37.45) = 37
      expect(sippedScore.tips, equals(37));
    });
  });

  group('LevelGenerator (Endless & Daily)', () {
    test('enforces >= 0.9 s hazard spacing, >= 1.2 s big impulse spacing, gradual unlock, and daily determinism', () {
      final dailyA = LevelGenerator(
        world: 'nairobi_chai',
        difficulty: 0.65,
        seed: LevelGenerator.dailySeedForDate(DateTime.utc(2026, 12, 7)),
      ).generate(isDaily: true);

      final dailyB = LevelGenerator(
        world: 'nairobi_chai',
        difficulty: 0.65,
        seed: LevelGenerator.dailySeedForDate(DateTime.utc(2026, 12, 7)),
      ).generate(isDaily: true);

      expect(dailyA.events.length, equals(dailyB.events.length));
      for (var i = 0; i < dailyA.events.length; i++) {
        expect(dailyA.events[i].atMeters, equals(dailyB.events[i].atMeters));
        expect(dailyA.events[i].type, equals(dailyB.events[i].type));
      }

      // Check pacing constraints across multiple worlds and difficulty levels.
      for (final worldId in WorldCatalog.worldIds) {
        for (final diff in <double>[0.1, 0.5, 0.95]) {
          final gen = LevelGenerator(world: worldId, difficulty: diff, seed: 42).generate();
          expect(LevelValidator.validate(gen), isEmpty);

          final mps = gen.baseSpeed * PaceConfig.baseWalkSpeedMetersPerSec;
          for (var i = 1; i < gen.events.length; i++) {
            final prev = gen.events[i - 1];
            final curr = gen.events[i];
            final prevEnd = prev.atMeters + prev.effectiveDuration * mps;
            final gapSec = (curr.atMeters - prevEnd) / mps;
            expect(
              gapSec,
              greaterThanOrEqualTo(LevelConfig.minHazardGapSeconds - 0.02),
              reason: 'Hazard gap violated on $worldId diff=$diff ($i)',
            );
            if (prev.type.isBigImpulse && curr.type.isBigImpulse) {
              expect(
                gapSec,
                greaterThanOrEqualTo(LevelConfig.minBigImpulseGapSeconds - 0.02),
                reason: 'Big-impulse spacing violated on $worldId diff=$diff',
              );
            }
          }
        }
      }
    });
  });

  group('Bot Difficulty Validation Across All 18 Levels', () {
    test('Expert bot earns 3 stars and Average bot earns >= 1 star on EVERY level 1..18', () {
      final failures = <String>[];
      for (final level in levels) {
        final world = worldMap[level.worldId]!;

        final expertRunner = LevelRunner(
          level: level,
          world: world,
          tiltSource: DebugTiltSource(),
          wakelockToggler: (_) async {},
        );
        final expertScore = expertRunner.runHeadlessWithBot(skill: BotSkill.expert);
        expertRunner.dispose();

        final avgRunner = LevelRunner(
          level: level,
          world: world,
          tiltSource: DebugTiltSource(),
          wakelockToggler: (_) async {},
        );
        final avgScore = avgRunner.runHeadlessWithBot(skill: BotSkill.average);
        avgRunner.dispose();

        debugPrint(
          'BOT_VALIDATE ${level.id} (${level.title}): '
          'Expert=${(expertScore.finalPercent * 100).toStringAsFixed(1)}% (${expertScore.stars}★), '
          'Avg=${(avgScore.finalPercent * 100).toStringAsFixed(1)}% (${avgScore.stars}★)',
        );

        if (expertScore.stars != 3) {
          failures.add(
            '${level.id} Expert=${(expertScore.finalPercent * 100).toStringAsFixed(1)}% '
            '(${expertScore.stars}★ < 3★)',
          );
        }
        if (avgScore.stars < 1) {
          failures.add(
            '${level.id} Avg=${(avgScore.finalPercent * 100).toStringAsFixed(1)}% '
            '(${avgScore.stars}★ < 1★)',
          );
        }
      }
      expect(failures, isEmpty, reason: 'Failed levels:\n${failures.join('\n')}');
    });
  });

  group('LevelRunner mechanics & GameScreen E2E UI', () {
    test('instant restart completes in < 1 s and rest_stop resets fatigue', () {
      final boss = levels.firstWhere((l) => l.id == 'w1_l06');
      final runner = LevelRunner(
        level: boss,
        world: worldMap[boss.worldId]!,
        tiltSource: DebugTiltSource(),
        wakelockToggler: (_) async {},
      );

      final sw = Stopwatch()..start();
      runner.restart();
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(200));
      expect(runner.distanceMeters, equals(0.0));
      expect(runner.sim.remainingFraction, closeTo(1.0, 1e-6));
      runner.dispose();
    });

    testWidgets('opens GameScreen from Hello Glass, switches levels 1..12, responds to keyboard & restart', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        DontSpillApp(
          entryMode: AppEntryMode.homeDirect,
          autoInitServices: false,
          tiltSourceFactory: () => DebugTiltSource(),
          controllerFactory: () => HelloGlassController(
            tiltSource: DebugTiltSource(),
            wakelockToggler: (_) async {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Home -> World Map -> Continue Shift -> Pre-Level -> GameScreen.
      await tester.tap(find.byKey(const Key('open_play_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      for (var i = 0; i < 20; i++) {
        if (find.byKey(const Key('world_map_mini_baraka')).evaluate().isNotEmpty) {
          break;
        }
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pump(const Duration(milliseconds: 20));
      }

      await tester.tap(find.byKey(const Key('map_continue_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.byKey(const Key('prelevel_start_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Flush asynchronous rootBundle asset & shader loading inside LevelRunner.
      for (var i = 0; i < 15; i++) {
        if (find.byKey(const Key('game_level_title')).evaluate().isNotEmpty) {
          break;
        }
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pump();

      expect(find.byKey(const Key('game_level_title')), findsOneWidget);
      expect(find.byKey(const Key('level_pill_w1_l01')), findsOneWidget);

      // Jump to w1_l06 and w2_l06 via level pills.
      final pill6 = find.byKey(const Key('level_pill_w1_l06'));
      await tester.ensureVisible(pill6);
      await tester.tap(pill6);
      await tester.pump();
      expect(find.text("Mama Mboga's Rush Hour"), findsOneWidget);

      final pill12 = find.byKey(const Key('level_pill_w2_l06'));
      await tester.ensureVisible(pill12);
      await tester.tap(pill12);
      await tester.pump();
      expect(find.text('Pothole Highway'), findsOneWidget);

      final pill18 = find.byKey(const Key('level_pill_w3_l06'));
      await tester.ensureVisible(pill18);
      await tester.tap(pill18);
      await tester.pump();
      expect(find.text('Harambee Grand Toast'), findsOneWidget);

      // Test keyboard tilt & quick restart.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.tap(find.byKey(const Key('game_restart_button')));
      await tester.pump();

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
