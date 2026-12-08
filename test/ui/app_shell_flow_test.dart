import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/data/game_catalog.dart';
import 'package:dont_spill/data/level_spec.dart';
import 'package:dont_spill/data/world_spec.dart';
import 'package:dont_spill/game/hello_glass_controller.dart';
import 'package:dont_spill/game/player_progress.dart';
import 'package:dont_spill/game/player_settings.dart';
import 'package:dont_spill/game/scoring.dart';
import 'package:dont_spill/main.dart';
import 'package:dont_spill/sim/character_state.dart';
import 'package:dont_spill/ui/game_screen.dart';
import 'package:dont_spill/ui/hello_glass_screen.dart';
import 'package:dont_spill/ui/settings_screen.dart';
import 'package:dont_spill/ui/shop_screen.dart';
import 'package:dont_spill/ui/strings.dart';
import 'package:dont_spill/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<WorldSpec> cachedWorlds;
  late List<LevelSpec> cachedLevels;

  setUpAll(() async {
    cachedWorlds = await WorldCatalog.loadAll();
    cachedLevels = await LevelCatalog.loadAll();
  });

  group('Complete Game Shell E2E Flows (360x800)', () {
    testWidgets(
      'First launch flows Splash -> Calibration -> Level 1 (no menu wall) -> Result -> World Map',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = PlayerSettings();
        final progress = PlayerProgress();
        progress.setWorldAndLevelData(cachedWorlds, cachedLevels);

        await tester.pumpWidget(
          DontSpillApp(
            entryMode: AppEntryMode.autoSplash,
            splashDuration: const Duration(milliseconds: 120),
            calibrationDuration: const Duration(milliseconds: 120),
            calibrationTiltSourceFactory: () => DebugTiltSource(),
            tiltSourceFactory: () => DebugTiltSource(),
            autoInitServices: false,
            settingsFactory: () => settings,
            progressFactory: () => progress,
            controllerFactory: () => HelloGlassController(
              tiltSource: DebugTiltSource(),
              wakelockToggler: (_) async {},
            ),
          ),
        );

        // 1. Splash screen animates filling liquid glass cleanly with zero spinners.
        expect(find.byKey(const Key('splash_glass_canvas')), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        // Let splash finish -> directly opens Calibration (first launch, no Home menu wall!).
        await tester.pump(const Duration(milliseconds: 180));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byKey(const Key('calibration_screen')), findsOneWidget);
        expect(find.byKey(const Key('calibration_skip_button')), findsOneWidget);

        // Let 120ms test calibration complete -> directly routes into Tutorial Level 1!
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 35));
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        // Flush async shader/audio startup so GameLoop starts cleanly inside FakeAsync.
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 60));
        });
        await tester.pump();

        expect(find.byKey(const Key('game_screen')), findsOneWidget);
        expect(find.byKey(const Key('game_level_title')), findsOneWidget);
        expect(find.text('Morning Calm'), findsOneWidget);
        expect(find.byKey(const Key('tutorial_coach_card')), findsOneWidget);
        expect(find.byKey(const Key('hud_liquid_vial')), findsOneWidget);
        expect(find.byKey(const Key('hud_steady_meter')), findsOneWidget);
        expect(find.byKey(const Key('hud_pace_indicator')), findsOneWidget);
        expect(find.byKey(const Key('game_sip_button')), findsOneWidget);

        // Verify bottom-40% deck & >= 48 dp accessible tap targets.
        final deckBox = tester.getRect(find.byKey(const Key('hud_bottom_deck')));
        expect(deckBox.top, greaterThanOrEqualTo(440.0));
        expect(deckBox.bottom, lessThanOrEqualTo(800.0));
        expect(
          tester.getSize(find.byKey(const Key('game_sip_button'))).height,
          greaterThanOrEqualTo(48.0),
        );

        // Dismiss coach mark, enable Bot to play smoothly to delivery, and reach Result!
        await tester.tap(find.byKey(const Key('tutorial_got_it_button')));
        await tester.pump();
        expect(find.byKey(const Key('tutorial_coach_card')), findsNothing);

        await tester.tap(find.byKey(const Key('game_bot_button')));
        await tester.pump();

        // Advance simulation frames (25ms -> 3 substeps, zero clamp!) until Result card appears.
        for (var frame = 0; frame < 1100; frame++) {
          if (find.byKey(const Key('game_result_card')).evaluate().isNotEmpty) {
            break;
          }
          await tester.pump(const Duration(milliseconds: 25));
        }

        expect(find.byKey(const Key('game_result_card')), findsOneWidget);
        expect(find.byKey(const Key('result_slosh_chart')), findsOneWidget);
        expect(find.byKey(const Key('game_retry_button')), findsOneWidget);
        expect(find.byKey(const Key('game_next_button')), findsOneWidget);
        expect(find.byKey(const Key('result_share_button')), findsOneWidget);
        expect(find.byKey(const Key('result_map_button')), findsOneWidget);
        await tester.pump();
        expect(progress.bestPercentForLevel('w1_l01'), isNotNull);

        // Navigate Result -> World Map cleanly!
        await tester.tap(find.byKey(const Key('result_map_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byKey(const Key('world_map_screen')), findsOneWidget);
        expect(find.byKey(const Key('world_map_mini_baraka')), findsOneWidget);
        expect(find.byKey(const Key('world_node_mama_chai_stall')), findsOneWidget);
        expect(find.byKey(const Key('world_node_matatu_ride')), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'Navigates Home -> World Map -> Level Select -> Pre-Level -> Level 1 -> Result cleanly on 360x800',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final progress = PlayerProgress();
        progress.setWorldAndLevelData(cachedWorlds, cachedLevels);

        await tester.pumpWidget(
          DontSpillApp(
            entryMode: AppEntryMode.homeDirect,
            autoInitServices: false,
            tiltSourceFactory: () => DebugTiltSource(),
            progressFactory: () => progress,
            controllerFactory: () => HelloGlassController(
              tiltSource: DebugTiltSource(),
              wakelockToggler: (_) async {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        // Verify Home bottom-40% buttons and sloshing glyph title.
        final homeDeck = tester.getRect(find.byKey(const Key('home_bottom_deck')));
        expect(homeDeck.top, greaterThanOrEqualTo(430.0));
        expect(find.byKey(const Key('home_title_glyphs')), findsOneWidget);
        expect(
          tester.getSize(find.byKey(const Key('open_play_button'))).height,
          greaterThanOrEqualTo(48.0),
        );

        // Home -> World Map.
        await tester.tap(find.byKey(const Key('open_play_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byKey(const Key('world_map_screen')), findsOneWidget);

        // World 1 -> Level Select Grid.
        await tester.tap(find.byKey(const Key('world_node_mama_chai_stall')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byKey(const Key('level_select_screen')), findsOneWidget);
        expect(find.byKey(const Key('level_tile_w1_l01')), findsOneWidget);

        // Level 1 -> Pre-Level Order card (customer portrait & hazard preview).
        await tester.tap(find.byKey(const Key('level_tile_w1_l01')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byKey(const Key('prelevel_customer_avatar')), findsOneWidget);

        // Start Level 1.
        await tester.tap(find.byKey(const Key('prelevel_start_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 60));
        });
        await tester.pump();
        expect(find.byKey(const Key('game_level_title')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('game_level_title'))).data,
          equals('Morning Calm'),
        );

        // Toggle Bot & deliver Level 1 to reach Result.
        await tester.tap(find.byKey(const Key('game_bot_button')));
        await tester.pump();
        for (var i = 0; i < 1100; i++) {
          if (find.byKey(const Key('game_result_card')).evaluate().isNotEmpty) {
            break;
          }
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(find.byKey(const Key('game_result_card')), findsOneWidget);

        // Verify < 1 s Retry returns cleanly to playing state.
        final sw = Stopwatch()..start();
        await tester.tap(find.byKey(const Key('game_retry_button')));
        await tester.pump();
        sw.stop();
        expect(sw.elapsedMilliseconds, lessThan(1000));
        expect(find.byKey(const Key('game_result_card')), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'Shop, EN/Swahili Language Toggle, Quality Tier & Reset Progress Confirmation work on 360x800',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = PlayerSettings();
        final progress = PlayerProgress(initialTips: 500);
        progress.setWorldAndLevelData(cachedWorlds, cachedLevels);
        // Earn 6★ across w1_l01 & w1_l02 so 4★ Shop items unlock properly.
        progress.recordRunResult(
          const LevelScore(
            levelId: 'w1_l01',
            finalPercent: 0.98,
            spilledFraction: 0.02,
            steadiness: 0.95,
            paceBonus: 0.1,
            stars: 3,
            isZeroSpill: false,
            tips: 100,
            sneakySipCount: 0,
            elapsedSeconds: 18.0,
            didSpillFail: false,
            reaction: CustomerReaction.delighted,
          ),
        );
        progress.recordRunResult(
          const LevelScore(
            levelId: 'w1_l02',
            finalPercent: 0.96,
            spilledFraction: 0.04,
            steadiness: 0.94,
            paceBonus: 0.1,
            stars: 3,
            isZeroSpill: false,
            tips: 100,
            sneakySipCount: 0,
            elapsedSeconds: 18.0,
            didSpillFail: false,
            reaction: CustomerReaction.delighted,
          ),
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PlayerSettings>.value(value: settings),
              ChangeNotifierProvider<PlayerProgress>.value(value: progress),
            ],
            child: const MaterialApp(home: ShopScreen()),
          ),
        );
        await tester.pump();

        // Buy Honey Tea (cost 80, requires 4 stars) directly in Shop.
        final honeyAction = find.byKey(const Key('shop_action_drink_honey_tea'));
        await tester.ensureVisible(honeyAction);
        await tester.tap(honeyAction);
        await tester.pump();
        expect(progress.isUnlocked(ShopCategory.drink, 'honey_tea'), isTrue);
        expect(progress.selectedDrinkOverrideId, equals('honey_tea'));

        // Switch to Settings -> Language Swahili -> Quality Low -> Reset Confirmation.
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PlayerSettings>.value(value: settings),
              ChangeNotifierProvider<PlayerProgress>.value(value: progress),
            ],
            child: MaterialApp(
              home: SettingsScreen(
                calibrationTiltSourceFactory: () => DebugTiltSource(),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.byKey(const Key('settings_lang_sw')));
        await tester.pump();
        expect(settings.language, equals(AppLanguage.sw));
        expect(find.text('Mipangilio'), findsOneWidget);

        await tester.tap(find.byKey(const Key('settings_quality_low')));
        await tester.pump();
        expect(settings.qualityTier, equals(QualityTier.low));

        final resetBtn = find.byKey(const Key('settings_reset_progress_button'));
        await tester.ensureVisible(resetBtn);
        await tester.tap(resetBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(const Key('reset_progress_dialog')), findsOneWidget);

        await tester.tap(find.byKey(const Key('reset_confirm_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(progress.tipsBalance, equals(120));
        expect(progress.isUnlocked(ShopCategory.drink, 'honey_tea'), isFalse);

        // Verify Swahili strings propagate onto Home.
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PlayerSettings>.value(value: settings),
              ChangeNotifierProvider<PlayerProgress>.value(value: progress),
              ChangeNotifierProvider<HelloGlassController>(
                create: (_) => HelloGlassController(
                  tiltSource: DebugTiltSource(),
                  wakelockToggler: (_) async {},
                ),
              ),
            ],
            child: MaterialApp(theme: AppTheme.build(), home: const HelloGlassScreen()),
          ),
        );
        await tester.pump();
        expect(find.text('Cheza'), findsOneWidget);
        expect(find.text('Duka'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'Tutorial Levels 2 and 3 display interactive coach marks cleanly and Skip hides them',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = PlayerSettings();
        final progress = PlayerProgress();
        progress.setWorldAndLevelData(cachedWorlds, cachedLevels);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PlayerSettings>.value(value: settings),
              ChangeNotifierProvider<PlayerProgress>.value(value: progress),
            ],
            child: MaterialApp(
              theme: AppTheme.build(),
              home: GameScreen(
                initialLevelId: 'w1_l02',
                levelsOverride: cachedLevels,
                worldsOverride: cachedWorlds,
                tiltSourceFactory: () => DebugTiltSource(),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 80));

        expect(find.byKey(const Key('tutorial_coach_card')), findsOneWidget);
        expect(find.text('Coach 2/3: Read the Telegraph'), findsOneWidget);

        // Jump to Level 3 (Pace Control coach).
        final pill3 = find.byKey(const Key('level_pill_w1_l03'));
        await tester.ensureVisible(pill3);
        await tester.tap(pill3);
        await tester.pump();
        expect(find.text('Coach 3/3: Pace Control'), findsOneWidget);

        await tester.tap(find.byKey(const Key('tutorial_skip_button')));
        await tester.pump();
        expect(settings.tutorialSkipped, isTrue);
        expect(find.byKey(const Key('tutorial_coach_card')), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });
}
