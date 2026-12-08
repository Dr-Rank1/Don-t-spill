import 'dart:async';
import 'dart:math' as math;

import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/game/hello_glass_controller.dart';
import 'package:dont_spill/game/player_settings.dart';
import 'package:dont_spill/main.dart';
import 'package:dont_spill/sim/bot_player.dart';
import 'package:dont_spill/ui/calibration_screen.dart';
import 'package:dont_spill/ui/dev/sim_lab_screen.dart';
import 'package:dont_spill/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sensors_plus/sensors_plus.dart' as sensors_plus;

void main() {
  group('Settings & 3-second Calibration flow', () {
    testWidgets(
      'SettingsScreen updates assist/sensitivity/invert/mirror and Calibration averages 3s of samples',
      (tester) async {
        tester.view.physicalSize = const Size(412, 892);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = PlayerSettings();
        final fakeSensorStream =
            StreamController<sensors_plus.AccelerometerEvent>.broadcast();
        addTearDown(fakeSensorStream.close);

        await tester.pumpWidget(
          DontSpillApp(
            entryMode: AppEntryMode.homeDirect,
            settingsFactory: () => settings,
            controllerFactory: () => HelloGlassController(
              tiltSource: DebugTiltSource(),
              wakelockToggler: (_) async {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        // Open Settings from Hello Glass.
        await tester.tap(find.byKey(const Key('open_settings_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byKey(const Key('settings_title')), findsOneWidget);

        final assist2 = find.byKey(const Key('assist_level_2'));
        await tester.ensureVisible(assist2);
        await tester.tap(assist2);
        await tester.pump();
        expect(settings.assist.steadyAssistLevel, equals(2));

        final invertSw = find.byKey(const Key('settings_invert_switch'));
        await tester.ensureVisible(invertSw);
        await tester.tap(invertSw);
        await tester.pump();
        expect(settings.assist.invertRoll, isTrue);

        final leftSw = find.byKey(const Key('settings_left_hand_switch'));
        await tester.ensureVisible(leftSw);
        await tester.tap(leftSw);
        await tester.pump();
        expect(settings.assist.leftHandMirror, isTrue);

        // Open Calibration screen directly using a live PlayerSettings instance.
        final calibrationSettings = PlayerSettings();
        await tester.pumpWidget(
          ChangeNotifierProvider<PlayerSettings>.value(
            value: calibrationSettings,
            child: MaterialApp(
              theme: AppTheme.build(),
              home: CalibrationScreen(
                tiltSourceFactory: () => SensorTiltSource(
                  accelerometerStreamFactory: ({
                    Duration samplingPeriod = Duration.zero,
                  }) {
                    return fakeSensorStream.stream;
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text("Hold your phone how you'll play"), findsOneWidget);

        // Feed steady fake phone tilt (right edge down ~15 deg, upright ~30 deg).
        const targetRoll = 0.26;
        const targetPitch = 0.52;
        final gx = -9.81 * math.cos(targetPitch) * math.sin(targetRoll);
        final gy = 9.81 * math.sin(targetPitch);
        final gz = 9.81 * math.cos(targetPitch) * math.cos(targetRoll);
        final baseTime = DateTime(2026, 1, 1, 12);

        for (var step = 0; step <= 62; step++) {
          fakeSensorStream.add(
            sensors_plus.AccelerometerEvent(
              gx,
              gy,
              gz,
              baseTime.add(Duration(milliseconds: step * 50)),
            ),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(calibrationSettings.calibration.isCalibrated, isTrue);
        expect(calibrationSettings.calibration.neutralRollRad, closeTo(targetRoll, 0.03));
        expect(calibrationSettings.calibration.neutralPitchRad, closeTo(targetPitch, 0.03));
        expect(find.text('Safi! Neutral hold saved.'), findsOneWidget);
        calibrationSettings.dispose();
      },
    );
  });

  group('Sensor fallback & Sim Lab human controls', () {
    testWidgets('displays friendly fallback message and slider when sensor errors', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final failingSensor = SensorTiltSource(
        accelerometerStreamFactory: ({Duration samplingPeriod = Duration.zero}) {
          return Stream<sensors_plus.AccelerometerEvent>.error(
            Exception('Sensor denied'),
          );
        },
      );
      late HelloGlassController controller;
      final resilient = ResilientTiltSource(sensorSource: failingSensor);

      await tester.pumpWidget(
        DontSpillApp(
          entryMode: AppEntryMode.homeDirect,
          controllerFactory: () {
            controller = HelloGlassController(
              tiltSource: resilient,
              wakelockToggler: (_) async {},
            );
            return controller;
          },
        ),
      );
      await tester.pump(const Duration(milliseconds: 80));

      expect(controller.isDebugSource, isTrue);
      expect(find.byKey(const Key('sensor_fallback_banner')), findsOneWidget);
      expect(find.byKey(const Key('debug_roll_slider')), findsOneWidget);
    });

    testWidgets('Sim Lab exposes live tray-angle gauge, Bot Play toggle, and Hold Sip', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final settings = PlayerSettings();
      await tester.pumpWidget(
        ChangeNotifierProvider<PlayerSettings>.value(
          value: settings,
          child: MaterialApp(
            theme: AppTheme.build(),
            home: const SimLabScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('sim_metric_tray_angle')), findsOneWidget);
      expect(find.byKey(const Key('sim_metric_pace')), findsOneWidget);
      expect(find.byKey(const Key('sim_metric_sips')), findsOneWidget);
      expect(find.byKey(const Key('bot_play_button')), findsOneWidget);
      expect(find.byKey(const Key('sim_emergency_sip_button')), findsOneWidget);

      // Toggle Bot Play ON and pick Novice skill.
      await tester.tap(find.byKey(const Key('bot_play_button')));
      await tester.pump();
      expect(find.byKey(Key('bot_skill_${BotSkill.novice.name}')), findsOneWidget);
      await tester.tap(find.byKey(Key('bot_skill_${BotSkill.novice.name}')));
      await tester.pump();

      // Hold Emergency Sip button and verify sneaky sip count increases cleanly.
      final sipFinder = find.byKey(const Key('sim_emergency_sip_button'));
      final gesture = await tester.startGesture(tester.getCenter(sipFinder));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pump();

      expect(
        find.descendant(
          of: find.byKey(const Key('sim_metric_sips')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
    });
  });
}
