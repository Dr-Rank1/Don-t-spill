import 'dart:async';
import 'dart:math' as math;

import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/core/tilt_source.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sensors_plus/sensors_plus.dart' as sensors_plus;

void main() {
  group('SensorTiltSource', () {
    test('converts gravity vectors into roll and pitch radians', () {
      final flat = SensorTiltSource.gravityToRollPitch(0.0, 0.0, 9.81);
      expect(flat.rollRad, closeTo(0.0, 1e-6));
      expect(flat.pitchRad, closeTo(0.0, 1e-6));

      // Right edge tilted down by 30 deg -> x < 0, positive clockwise roll.
      final rightTilt = SensorTiltSource.gravityToRollPitch(
        -9.81 * math.sin(math.pi / 6),
        0.0,
        9.81 * math.cos(math.pi / 6),
      );
      expect(rightTilt.rollRad, closeTo(math.pi / 6, 1e-4));
      expect(rightTilt.pitchRad, closeTo(0.0, 1e-4));

      // Left edge tilted down by 30 deg -> x > 0, negative roll.
      final leftTilt = SensorTiltSource.gravityToRollPitch(
        9.81 * math.sin(math.pi / 6),
        0.0,
        9.81 * math.cos(math.pi / 6),
      );
      expect(leftTilt.rollRad, closeTo(-math.pi / 6, 1e-4));

      // Top tilted up toward player at 45 deg -> y > 0, positive pitch.
      final upright = SensorTiltSource.gravityToRollPitch(
        0.0,
        9.81 * math.sin(math.pi / 4),
        9.81 * math.cos(math.pi / 4),
      );
      expect(upright.pitchRad, closeTo(math.pi / 4, 1e-4));

      // Vertical singularity guard preserves fallback roll.
      final vertical = SensorTiltSource.gravityToRollPitch(
        0.0,
        9.81,
        0.05,
        fallbackRollRad: 0.22,
      );
      expect(vertical.rollRad, closeTo(0.22, 1e-6));
    });

    test('applies low-pass filter to accelerometer stream events', () async {
      final controller = StreamController<sensors_plus.AccelerometerEvent>();
      final source = SensorTiltSource(
        accelerometerStreamFactory: ({Duration samplingPeriod = Duration.zero}) {
          return controller.stream;
        },
      );

      final emitted = <TiltSample>[];
      final sub = source.samples.listen(emitted.add);
      await source.start();

      final t0 = DateTime(2026, 1, 1, 12, 0, 0);
      controller.add(sensors_plus.AccelerometerEvent(0.0, 0.0, 9.81, t0));
      await Future<void>.delayed(Duration.zero);
      expect(source.currentSample.rollRad, closeTo(0.0, 1e-6));

      // Sudden spike in X (10 ms later) should be smoothed, not instantaneous.
      controller.add(
        sensors_plus.AccelerometerEvent(
          -9.81 * math.sin(0.5),
          0.0,
          9.81 * math.cos(0.5),
          t0.add(const Duration(milliseconds: 10)),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(source.currentSample.rollRad, greaterThan(0.05));
      expect(source.currentSample.rollRad, lessThan(0.45));
      expect(emitted.length, equals(2));

      await sub.cancel();
      source.dispose();
      await controller.close();
    });
  });

  group('DebugTiltSource', () {
    test('clamps slider updates and resets to zero', () async {
      final source = DebugTiltSource();
      await source.start();

      source.setRoll(2.0);
      source.setPitch(-2.0);
      expect(source.currentSample.rollRad, equals(TiltConfig.maxDebugRollRad));
      expect(
        source.currentSample.pitchRad,
        equals(-TiltConfig.maxDebugPitchRad),
      );

      source.reset();
      expect(source.currentSample.rollRad, equals(0.0));
      expect(source.currentSample.pitchRad, equals(0.0));

      source.dispose();
    });

    test('integrates A/D/Arrow and W/S keyboard inputs and spring return', () async {
      final source = DebugTiltSource(springReturn: true);
      await source.start();

      // Hold D to roll right.
      source.setKeyPressed(LogicalKeyboardKey.keyD, true);
      for (var i = 0; i < 10; i++) {
        source.step(0.01);
      }
      expect(
        source.currentSample.rollRad,
        closeTo(TiltConfig.debugKeyboardRateRadPerSec * 0.1, 1e-5),
      );
      source.setKeyPressed(LogicalKeyboardKey.keyD, false);

      // Hold W to pitch up.
      source.setKeyPressed(LogicalKeyboardKey.keyW, true);
      for (var i = 0; i < 10; i++) {
        source.step(0.01);
      }
      expect(source.currentSample.pitchRad, greaterThan(0.05));
      source.setKeyPressed(LogicalKeyboardKey.keyW, false);

      // With springReturn enabled, releasing keys decays angles toward 0.
      final rollBefore = source.currentSample.rollRad;
      for (var i = 0; i < 20; i++) {
        source.step(0.01);
      }
      expect(source.currentSample.rollRad.abs(), lessThan(rollBefore.abs()));

      // Key R resets immediately.
      source.setKeyPressed(LogicalKeyboardKey.keyR, true);
      expect(source.currentSample.rollRad, equals(0.0));
      expect(source.currentSample.pitchRad, equals(0.0));

      source.dispose();
    });
  });

  group('createTiltSource', () {
    test('selects debug or sensor according to override and platform', () {
      final forcedDebug = createTiltSource(modeOverride: 'debug');
      expect(forcedDebug, isA<DebugTiltSource>());
      forcedDebug.dispose();

      final forcedSensor = createTiltSource(modeOverride: 'sensor');
      expect(forcedSensor, isA<SensorTiltSource>());
      forcedSensor.dispose();

      final desktopAuto = createTiltSource(
        modeOverride: 'auto',
        forceDebugPlatform: true,
      );
      expect(desktopAuto, isA<DebugTiltSource>());
      desktopAuto.dispose();

      final mobileAuto = createTiltSource(
        modeOverride: 'auto',
        forceDebugPlatform: false,
      );
      expect(mobileAuto, isA<ResilientTiltSource>());
      mobileAuto.dispose();
    });
  });

  group('Sensor fallback', () {
    test('switches to on-screen DebugTiltSource when accelerometer stream errors', () async {
      String? capturedReason;
      final sensor = SensorTiltSource(
        accelerometerStreamFactory: ({Duration samplingPeriod = Duration.zero}) {
          return Stream<sensors_plus.AccelerometerEvent>.error(
            Exception('Missing accelerometer'),
          );
        },
      );
      final resilient = ResilientTiltSource(
        sensorSource: sensor,
        onFallbackActivated: (reason) => capturedReason = reason,
      );

      await resilient.start();
      await Future<void>.delayed(Duration.zero);

      expect(resilient.isFallbackActive, isTrue);
      expect(resilient.isDebug, isTrue);
      expect(capturedReason, isNotNull);
      expect(resilient.debugDelegate, isNotNull);

      resilient.debugDelegate!.setRoll(0.30);
      expect(resilient.currentSample.rollRad, closeTo(0.30, 1e-6));

      resilient.dispose();
    });

    test('switches to DebugTiltSource when sensor emits no events within timeout', () async {
      final silentController =
          StreamController<sensors_plus.AccelerometerEvent>();
      final sensor = SensorTiltSource(
        startupTimeout: const Duration(milliseconds: 20),
        accelerometerStreamFactory: ({Duration samplingPeriod = Duration.zero}) {
          return silentController.stream;
        },
      );
      final resilient = ResilientTiltSource(sensorSource: sensor);

      await resilient.start();
      await Future<void>.delayed(const Duration(milliseconds: 45));

      expect(resilient.isFallbackActive, isTrue);
      expect(resilient.isDebug, isTrue);
      expect(resilient.fallbackMessage, contains('on-screen tilt slider'));

      resilient.dispose();
      await silentController.close();
    });
  });
}
