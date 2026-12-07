import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/core/game_loop.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GameLoop', () {
    test('steps simulation at 120 Hz and outputs render alpha', () {
      var simSteps = 0;
      double? lastAlpha;
      final dts = <double>[];

      final loop = GameLoop(
        onSimStep: (dt) {
          simSteps++;
          dts.add(dt);
        },
        onRender: (alpha, _) {
          lastAlpha = alpha;
        },
      );

      loop.start();
      // Baseline frame produces 0 delta.
      loop.advanceByElapsed(Duration.zero);
      expect(simSteps, equals(0));

      // 10 frames at ~60 Hz (16,667 us each -> 166.67 ms total -> 20 steps at 120 Hz).
      for (var frame = 1; frame <= 10; frame++) {
        loop.advanceByElapsed(Duration(microseconds: frame * 16667));
      }

      expect(simSteps, equals(20));
      expect(loop.totalSimSteps, equals(20));
      expect(
        dts.every((dt) => (dt - GameLoopConfig.fixedDtSeconds).abs() < 1e-12),
        isTrue,
      );
      expect(lastAlpha, isNotNull);
      expect(lastAlpha!, greaterThanOrEqualTo(0.0));
      expect(lastAlpha!, lessThan(1.0));

      loop.dispose();
    });

    test('caps substeps per frame at maxSubsteps (4)', () {
      var simSteps = 0;
      final loop = GameLoop(
        onSimStep: (_) => simSteps++,
        onRender: (_, _) {},
      );

      loop.start();
      loop.advanceByElapsed(Duration.zero);

      // Jump forward 90 ms (nearly 11 steps worth of 120 Hz sim time).
      loop.advanceByElapsed(const Duration(milliseconds: 90));

      expect(simSteps, equals(GameLoopConfig.maxSubstepsPerFrame));
      expect(loop.lastFrameSubsteps, equals(4));

      // Normal next frame continues smoothly without huge backlog debt.
      simSteps = 0;
      loop.advanceByElapsed(const Duration(milliseconds: 106));
      expect(simSteps, lessThanOrEqualTo(3));

      loop.dispose();
    });

    test('pause stops stepping and resume avoids delta spike', () {
      var simSteps = 0;
      final loop = GameLoop(
        onSimStep: (_) => simSteps++,
        onRender: (_, _) {},
      );

      loop.start();
      loop.advanceByElapsed(Duration.zero);
      loop.advanceByElapsed(const Duration(milliseconds: 17));
      expect(simSteps, equals(2));

      loop.pause();
      expect(loop.isPaused, isTrue);

      simSteps = 0;
      loop.advanceByElapsed(const Duration(seconds: 5));
      expect(simSteps, equals(0));

      loop.resume();
      expect(loop.isPaused, isFalse);

      // First tick after resume re-anchors elapsed time cleanly.
      loop.advanceByElapsed(const Duration(seconds: 5, milliseconds: 16));
      expect(simSteps, equals(0));

      // Subsequent tick advances normally.
      loop.advanceByElapsed(const Duration(seconds: 5, milliseconds: 33));
      expect(simSteps, equals(2));

      loop.dispose();
    });

    test('timeScale slows down simulation cleanly for slow-mo', () {
      var simSteps = 0;
      final loop = GameLoop(
        initialTimeScale: 0.25,
        onSimStep: (_) => simSteps++,
        onRender: (_, _) {},
      );

      loop.start();
      loop.advanceByElapsed(Duration.zero);

      // 16 ms * 0.25 = 4 ms (< 8.333 ms), so 0 sim steps on frame 1.
      loop.advanceByElapsed(const Duration(milliseconds: 16));
      expect(simSteps, equals(0));

      // Total 34 ms * 0.25 = 8.5 ms (>= 8.333 ms), so 1 sim step on frame 2.
      loop.advanceByElapsed(const Duration(milliseconds: 34));
      expect(simSteps, equals(1));

      loop.dispose();
    });
  });
}
