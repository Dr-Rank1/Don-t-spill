/// Compile-time and tunable configuration constants for Don't Spill.
///
/// All gameplay, physics, sensor, UI, and debug tunables live here as `const`
/// values so balancing and performance tuning have a single source of truth.
library;

/// Application-wide identifiers and compile-time flags.
abstract final class AppConfig {
  /// Display title shown in window chrome and headers.
  static const String appTitle = "Don't Spill";

  /// Optional `--dart-define=TILT=debug|sensor|auto` override.
  static const String tiltModeOverride = String.fromEnvironment(
    'TILT',
    defaultValue: 'auto',
  );
}

/// Tunables for the fixed-timestep [GameLoop].
abstract final class GameLoopConfig {
  /// Simulation tick frequency in Hz.
  static const int simHz = 120;

  /// Fixed simulation timestep duration in seconds (`1 / 120`).
  static const double fixedDtSeconds = 1.0 / simHz;

  /// Maximum simulation substeps executed during a single visual frame.
  static const int maxSubstepsPerFrame = 4;

  /// Clamp applied to raw frame deltas to avoid spiral-of-death spikes.
  static const double maxFrameDtSeconds = 0.1;

  /// Default real-time playback speed multiplier.
  static const double defaultTimeScale = 1.0;

  /// Slow-motion playback speed multiplier used in preview/dramatic moments.
  static const double slowMoTimeScale = 0.35;

  /// Minimum allowed loop time scale.
  static const double minTimeScale = 0.0;

  /// Maximum allowed loop time scale.
  static const double maxTimeScale = 4.0;
}

/// Tunables for [TiltSource], filtering, and debug tilt controls.
abstract final class TiltConfig {
  /// Target accelerometer sampling period on physical devices (~100 Hz).
  static const Duration sensorSamplingPeriod = Duration(milliseconds: 10);

  /// Cutoff frequency (Hz) for the dt-adaptive low-pass gravity filter.
  static const double lowPassCutoffHz = 8.0;

  /// Minimum lateral gravity magnitude (m/s^2) needed to resolve roll cleanly.
  static const double gravityEpsilon = 0.35;

  /// Maximum physical sensor roll magnitude in radians (~72 deg).
  static const double maxSensorRollRad = 1.25;

  /// Maximum physical sensor pitch magnitude in radians (~83 deg).
  static const double maxSensorPitchRad = 1.45;

  /// Maximum debug roll magnitude in radians (~37 deg).
  static const double maxDebugRollRad = 0.65;

  /// Maximum debug pitch magnitude in radians (~37 deg).
  static const double maxDebugPitchRad = 0.65;

  /// Angular speed (rad/s) when holding A/D or Left/Right/W/S keys.
  static const double debugKeyboardRateRadPerSec = 1.15;

  /// Exponential return rate (1/s) when debug spring-return mode is active.
  static const double debugSpringReturnRate = 2.6;

  /// Visual warning threshold in radians where roll begins turning amber/coral.
  static const double tiltCautionRad = 0.32;
}

/// Tunables for the Hello Glass calibration preview and procedural outline.
abstract final class GlassPreviewConfig {
  /// Smoothing time constant (s) for the 120 Hz preview interpolation model.
  static const double smoothingTimeConstantSec = 0.045;

  /// Vertical offset (logical px per rad) representing pitch-driven pace lean.
  static const double pitchVerticalOffsetPxPerRad = 26.0;

  /// Subtle height foreshortening ratio from pitch angle.
  static const double pitchScaleCompressFactor = 0.10;

  /// Thick soft outline width (logical px) for the glass and tray.
  static const double outlineWidth = 4.5;

  /// Secondary guide stroke width (logical px) for horizon and protractor ticks.
  static const double guideStrokeWidth = 2.5;

  /// Fill ratio shown by the preview waterline inside the glass outline.
  static const double previewFillFraction = 0.72;
}

/// Tunables for theme spacing, typography scale, and button feedback.
abstract final class UiConfig {
  /// Maximum portrait stage width so desktop Chrome mirrors phone proportions.
  static const double maxPortraitStageWidth = 440.0;

  /// Minimum scale reached when pressing [PressableButton].
  static const double buttonPressScale = 0.93;

  /// Duration of press-down compression.
  static const Duration buttonPressDuration = Duration(milliseconds: 85);

  /// Duration of spring release bounce-back.
  static const Duration buttonReleaseDuration = Duration(milliseconds: 220);

  /// Tactile bottom lip depth on arcade buttons.
  static const double buttonLipDepth = 4.0;
}
