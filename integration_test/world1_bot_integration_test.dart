import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/data/level_spec.dart';
import 'package:dont_spill/data/world_spec.dart';
import 'package:dont_spill/game/hello_glass_controller.dart';
import 'package:dont_spill/game/player_progress.dart';
import 'package:dont_spill/game/player_settings.dart';
import 'package:dont_spill/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'World 1 Integration: Bot completes all 6 World 1 levels (w1_l01..w1_l06) in portrait GameScreen',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final worlds = await WorldCatalog.loadAll();
      final levels = await LevelCatalog.loadAll();
      final w1Levels = levels.where((l) => l.worldId == 'mama_chai_stall').toList();
      expect(w1Levels.length, equals(6));

      final settings = PlayerSettings(
        hasCompletedFirstLaunch: true,
        tutorialSkipped: true,
      );
      final progress = PlayerProgress();
      progress.setWorldAndLevelData(worlds, levels);

      await tester.pumpWidget(
        DontSpillApp(
          entryMode: AppEntryMode.homeDirect,
          autoInitServices: false,
          tiltSourceFactory: () => DebugTiltSource(),
          settingsFactory: () => settings,
          progressFactory: () => progress,
          controllerFactory: () => HelloGlassController(
            tiltSource: DebugTiltSource(),
            wakelockToggler: (_) async {},
          ),
        ),
      );
      await tester.pump();

      // Enter World Map via Home "Play" button.
      await tester.tap(find.byKey(const Key('open_play_button')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.byKey(const Key('world_map_screen')), findsOneWidget);

      // Tap Continue Shift -> opens Pre-Level Card, then start Level 1!
      await tester.tap(find.byKey(const Key('map_continue_button')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.tap(find.byKey(const Key('prelevel_start_button')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump();

      expect(find.byKey(const Key('game_screen')), findsOneWidget);

      // Engage Bot play directly via the HUD Bot toggle button.
      await tester.tap(find.byKey(const Key('game_bot_button')));
      await tester.pump();

      for (var idx = 0; idx < w1Levels.length; idx++) {
        final spec = w1Levels[idx];
        expect(
          find.text(spec.displayTitle),
          findsOneWidget,
          reason: 'Expected active World 1 level ${spec.id} (${spec.displayTitle})',
        );

        // Drive live 30 Hz UI frames (~4 fixed sim substeps/frame <= 33 ms)
        // until the customer delivery Result card appears.
        var completed = false;
        for (var frame = 0; frame < 30 * 65; frame++) {
          await tester.pump(const Duration(milliseconds: 32));
          if (find.byKey(const Key('game_result_card')).evaluate().isNotEmpty) {
            completed = true;
            break;
          }
        }
        expect(
          completed,
          isTrue,
          reason: 'Bot failed to complete ${spec.id} (${spec.title}) within time budget',
        );
        // Next button appears only when level is delivered cleanly (not spilled).
        expect(
          find.byKey(const Key('game_next_button')),
          findsOneWidget,
          reason: 'World 1 level ${spec.id} must clear cleanly with >= 1 star',
        );
        if (idx < w1Levels.length - 1) {
          await tester.tap(find.byKey(const Key('game_next_button')));
          await tester.pump(const Duration(milliseconds: 60));
        }
      }
      expect(tester.takeException(), isNull);
    },
  );
}
