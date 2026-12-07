import 'dart:math' as math;

import '../core/config.dart';

/// Pure-Dart 120 Hz calibration preview model for the Hello Glass screen.
///
/// Tracks previous and current simulation states so [GameLoop] render
/// interpolation (`alpha`) smoothly blends between fixed steps.
class GlassPreviewSim {
  double _prevRollRad = 0.0;
  double _currRollRad = 0.0;
  double _prevPitchRad = 0.0;
  double _currPitchRad = 0.0;
  double _simTimeSeconds = 0.0;

  /// Latest simulated roll angle in radians.
  double get currentRollRad => _currRollRad;

  /// Latest simulated pitch angle in radians.
  double get currentPitchRad => _currPitchRad;

  /// Accumulated simulated time in seconds.
  double get simTimeSeconds => _simTimeSeconds;

  /// Advances the preview model by one fixed timestep [dtSeconds].
  void step(
    double dtSeconds, {
    required double targetRollRad,
    required double targetPitchRad,
  }) {
    _prevRollRad = _currRollRad;
    _prevPitchRad = _currPitchRad;

    final blend =
        1.0 -
        math.exp(-dtSeconds / GlassPreviewConfig.smoothingTimeConstantSec);
    _currRollRad += (targetRollRad - _currRollRad) * blend;
    _currPitchRad += (targetPitchRad - _currPitchRad) * blend;
    _simTimeSeconds += dtSeconds;
  }

  /// Linearly interpolated roll angle at render factor [alpha] in `[0, 1]`.
  double interpolatedRoll(double alpha) {
    final t = alpha.clamp(0.0, 1.0);
    return _prevRollRad + (_currRollRad - _prevRollRad) * t;
  }

  /// Linearly interpolated pitch angle at render factor [alpha] in `[0, 1]`.
  double interpolatedPitch(double alpha) {
    final t = alpha.clamp(0.0, 1.0);
    return _prevPitchRad + (_currPitchRad - _prevPitchRad) * t;
  }

  /// Resets simulated angles and elapsed time.
  void reset() {
    _prevRollRad = 0.0;
    _currRollRad = 0.0;
    _prevPitchRad = 0.0;
    _currPitchRad = 0.0;
    _simTimeSeconds = 0.0;
  }
}
