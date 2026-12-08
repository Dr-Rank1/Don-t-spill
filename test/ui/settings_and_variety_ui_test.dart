import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/game/hello_glass_controller.dart';
import 'package:dont_spill/game/player_progress.dart';
import 'package:dont_spill/game/player_settings.dart';
import 'package:dont_spill/game/sim_lab_controller.dart';
import 'package:dont_spill/main.dart';
import 'package:dont_spill/ui/dev/sim_lab_screen.dart';
import 'package:dont_spill/ui/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Settings Haptics & Audio Toggles', () {
    testWidgets('toggling haptics, footsteps, SFX mute, and Music mute updates PlayerSettings', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final settings = PlayerSettings();
      final progress = PlayerProgress();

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

      final hapticsSwitch = find.byKey(const Key('settings_haptics_switch'));
      await tester.ensureVisible(hapticsSwitch);
      await tester.tap(hapticsSwitch);
      await tester.pump();
      expect(settings.hapticsEnabled, isFalse);

      await tester.tap(hapticsSwitch);
      await tester.pump();
      expect(settings.hapticsEnabled, isTrue);

      final footstepsSwitch = find.byKey(const Key('settings_footstep_haptics_switch'));
      await tester.ensureVisible(footstepsSwitch);
      await tester.tap(footstepsSwitch);
      await tester.pump();
      expect(settings.footstepHapticsEnabled, isFalse);

      final sfxMuteSwitch = find.byKey(const Key('settings_sfx_mute_switch'));
      await tester.ensureVisible(sfxMuteSwitch);
      await tester.tap(sfxMuteSwitch);
      await tester.pump();
      expect(settings.sfxMuted, isTrue);

      final musicMuteSwitch = find.byKey(const Key('settings_music_mute_switch'));
      await tester.ensureVisible(musicMuteSwitch);
      await tester.tap(musicMuteSwitch);
      await tester.pump();
      expect(settings.musicMuted, isTrue);

      final devUnlockSwitch = find.byKey(const Key('settings_dev_unlock_switch'));
      await tester.ensureVisible(devUnlockSwitch);
      await tester.tap(devUnlockSwitch);
      await tester.pump();
      expect(progress.devUnlockAll, isTrue);
    });
  });

  group('Sim Lab Dev Swap & GameScreen Pre-Level Order Card', () {
    testWidgets('Sim Lab swaps drink, cup, and tray live', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      late SimLabController ctrl;
      await tester.pumpWidget(
        MaterialApp(
          home: SimLabScreen(
            controllerFactory: () {
              ctrl = SimLabController(
                tiltSource: DebugTiltSource(),
                wakelockToggler: (_) async {},
              );
              return ctrl;
            },
          ),
        ),
      );
      await tester.pump();

      final drinkChip = find.byKey(const Key('sim_drink_milkshake'));
      await tester.ensureVisible(drinkChip);
      await tester.tap(drinkChip);
      await tester.pump();
      expect(ctrl.spec.id, equals('milkshake'));

      final cupChip = find.byKey(const Key('sim_cup_wide_bowl'));
      await tester.ensureVisible(cupChip);
      await tester.tap(cupChip);
      await tester.pump();
      expect(ctrl.cupSpec.id, equals('wide_bowl'));

      final trayChip = find.byKey(const Key('sim_tray_heavy_wedding'));
      await tester.ensureVisible(trayChip);
      await tester.tap(trayChip);
      await tester.pump();
      expect(ctrl.traySpec.id, equals('heavy_wedding'));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('GameScreen Pre-Level Order & Loadout card swaps unlocked drinks, cups, trays, and perks', (tester) async {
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
      await tester.pump(const Duration(milliseconds: 300));

      for (var i = 0; i < 15; i++) {
        if (find.byKey(const Key('map_continue_button')).evaluate().isNotEmpty) {
          break;
        }
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pump(const Duration(milliseconds: 20));
      }

      await tester.tap(find.byKey(const Key('map_continue_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('prelevel_start_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      for (var i = 0; i < 15; i++) {
        if (find.byKey(const Key('game_loadout_button')).evaluate().isNotEmpty) {
          break;
        }
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pump(const Duration(milliseconds: 20));
      }

      await tester.tap(find.byKey(const Key('game_loadout_button')));
      await tester.pump();
      expect(find.byKey(const Key('prelevel_loadout_card')), findsOneWidget);

      await tester.tap(find.byKey(const Key('prelevel_dev_unlock_button')));
      await tester.pump();

      final icedBtn = find.byKey(const Key('loadout_drink_iced_drink'));
      await tester.ensureVisible(icedBtn);
      await tester.tap(icedBtn);
      await tester.pump();

      final bowlBtn = find.byKey(const Key('loadout_cup_wide_bowl'));
      await tester.ensureVisible(bowlBtn);
      await tester.tap(bowlBtn);
      await tester.pump();

      final duckBtn = find.byKey(const Key('loadout_tray_rubber_duck'));
      await tester.ensureVisible(duckBtn);
      await tester.tap(duckBtn);
      await tester.pump();

      final coasterBtn = find.byKey(const Key('loadout_perk_coaster'));
      await tester.ensureVisible(coasterBtn);
      await tester.tap(coasterBtn);
      await tester.pump();

      final applyBtn = find.byKey(const Key('prelevel_start_button'));
      await tester.ensureVisible(applyBtn);
      await tester.tap(applyBtn);
      await tester.pump();

      expect(find.byKey(const Key('prelevel_loadout_card')), findsNothing);
      expect(find.textContaining('Iced Drink • Wide Bowl'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
