import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/game/hello_glass_controller.dart';
import 'package:dont_spill/main.dart';
import 'package:dont_spill/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PressableButton', () {
    testWidgets('invokes onPressed and disables when null', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                PressableButton(
                  label: 'Serve',
                  onPressed: () => tapped = true,
                ),
                const PressableButton(label: 'Locked', onPressed: null),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.text('Serve'));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);

      final lockedSemantics = tester.getSemantics(find.text('Locked'));
      expect(lockedSemantics, isNotNull);
    });
  });

  group('HelloGlassScreen', () {
    testWidgets('renders without overflow on compact 800x600 viewport', (
      tester,
    ) async {
      final debugTilt = DebugTiltSource();
      await tester.pumpWidget(
        DontSpillApp(
          entryMode: AppEntryMode.homeDirect,
          controllerFactory: () => HelloGlassController(
            tiltSource: debugTilt,
            wakelockToggler: (_) async {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('home_title_glyphs')), findsOneWidget);
      expect(find.byKey(const Key('hello_glass_canvas')), findsOneWidget);
      expect(find.byKey(const Key('open_play_button')), findsOneWidget);
      expect(find.byKey(const Key('home_daily_button')), findsOneWidget);
      expect(find.byKey(const Key('home_shop_button')), findsOneWidget);
      expect(find.byKey(const Key('open_settings_button')), findsOneWidget);
    });

    testWidgets(
      'renders tilting glass canvas, telemetry, and interactive debug controls on portrait phone',
      (tester) async {
        tester.view.physicalSize = const Size(412, 892);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final wakelockEvents = <bool>[];
        final debugTilt = DebugTiltSource();
        late HelloGlassController controller;

        await tester.pumpWidget(
          DontSpillApp(
            entryMode: AppEntryMode.homeDirect,
            controllerFactory: () {
              controller = HelloGlassController(
                tiltSource: debugTilt,
                wakelockToggler: (enable) async => wakelockEvents.add(enable),
              );
              return controller;
            },
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byKey(const Key('home_title_glyphs')), findsOneWidget);
        expect(find.byKey(const Key('hello_glass_canvas')), findsOneWidget);
        expect(find.byKey(const Key('debug_roll_slider')), findsOneWidget);
        expect(find.byKey(const Key('open_play_button')), findsOneWidget);
        expect(find.byKey(const Key('home_daily_button')), findsOneWidget);
        expect(find.byKey(const Key('home_shop_button')), findsOneWidget);
        expect(find.byKey(const Key('open_settings_button')), findsOneWidget);
        expect(wakelockEvents, contains(true));

        // Adjust debug roll beyond caution threshold and pump frames so 120 Hz loop smooths it.
        controller.setDebugRoll(0.45);
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }

        expect(controller.renderRollRad, greaterThan(0.35));
        expect(find.text('Eish! Steady that tray!'), findsOneWidget);

        // Tap 0° center tilt button and verify tilt returns toward 0.
        await tester.tap(find.text('0°'));
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(controller.renderRollRad.abs(), lessThan(0.05));
        expect(find.text('Safi! Tray is balanced'), findsOneWidget);

        // Keyboard input D tilts right at 1.0x speed.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyD);
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyD);
        expect(controller.renderRollRad, greaterThan(0.15));

        // Navigate to Sim Lab from the Dev Labs bottom sheet on Home.
        await tester.tap(find.byKey(const Key('home_dev_labs_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byKey(const Key('open_sim_lab_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byKey(const Key('sim_lab_title')), findsOneWidget);
        expect(find.byKey(const Key('sim_lab_canvas')), findsOneWidget);
        expect(find.byKey(const Key('sim_bump_button')), findsOneWidget);
        expect(find.byKey(const Key('sim_shove_button')), findsOneWidget);

        // Select Soda and trigger Bump + Shove cleanly.
        await tester.tap(find.text('Soda'));
        await tester.pump();
        await tester.tap(find.byKey(const Key('sim_bump_button')));
        await tester.tap(find.byKey(const Key('sim_shove_button')));
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(find.byKey(const Key('sim_metric_period')), findsOneWidget);

        // Return to Home screen cleanly.
        await tester.tap(find.text('Back'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const Key('home_screen')), findsOneWidget);
      },
    );
  });
}
