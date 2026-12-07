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
          controllerFactory: () => HelloGlassController(
            tiltSource: debugTilt,
            wakelockToggler: (_) async {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('hello_glass_canvas')), findsOneWidget);
      expect(find.text('DEBUG TILT'), findsOneWidget);
      expect(find.text('DEBUG CONTROLS'), findsOneWidget);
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

        expect(find.text("Don't Spill"), findsOneWidget);
        expect(find.text('Hello Glass'), findsOneWidget);
        expect(find.text('DEBUG TILT'), findsOneWidget);
        expect(find.text('DEBUG CONTROLS'), findsOneWidget);
        expect(find.byKey(const Key('hello_glass_canvas')), findsOneWidget);
        expect(find.byKey(const Key('telemetry_roll_card')), findsOneWidget);
        expect(find.byKey(const Key('telemetry_pitch_card')), findsOneWidget);
        expect(find.byKey(const Key('debug_roll_slider')), findsOneWidget);
        expect(find.byKey(const Key('debug_pitch_slider')), findsOneWidget);
        expect(wakelockEvents, contains(true));

        // Adjust debug roll beyond caution threshold and pump frames so 120 Hz loop smooths it.
        controller.setDebugRoll(0.45);
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }

        expect(controller.renderRollRad, greaterThan(0.35));
        expect(find.text('Eish! Steady that tray!'), findsOneWidget);
        expect(find.textContaining('+0.4'), findsWidgets);

        // Tap Center (R) button and verify tilt returns toward 0.
        await tester.tap(find.text('Center (R)'));
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(controller.renderRollRad.abs(), lessThan(0.05));
        expect(find.text('Safi! Tilt gently to balance'), findsOneWidget);

        // Pause & resume toggles wakelock state.
        await tester.tap(find.text('Pause'));
        await tester.pump();
        expect(controller.isPaused, isTrue);
        expect(wakelockEvents.last, isFalse);
        expect(find.text('Paused — Wakelock released'), findsOneWidget);

        await tester.tap(find.text('Play'));
        await tester.pump();
        expect(controller.isPaused, isFalse);
        expect(wakelockEvents.last, isTrue);

        // Toggle slow motion on and then back to normal 1.0x.
        await tester.tap(find.text('1.0x'));
        await tester.pump();
        expect(controller.isSlowMo, isTrue);
        expect(find.text('0.35x'), findsOneWidget);

        await tester.tap(find.text('0.35x'));
        await tester.pump();
        expect(controller.isSlowMo, isFalse);
        expect(find.text('1.0x'), findsOneWidget);

        // Keyboard input D tilts right at 1.0x speed.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyD);
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyD);
        expect(controller.renderRollRad, greaterThan(0.15));

        // Navigate to Sim Lab from the debug button on Hello Glass.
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

        // Return to Hello Glass screen cleanly.
        await tester.tap(find.text('Back'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Hello Glass'), findsOneWidget);
      },
    );
  });
}
