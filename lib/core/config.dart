/// Compile-time and tunable configuration constants for Don't Spill.
///
/// All gameplay, physics, sensor, UI, and debug tunables live here as `const`
/// values so balancing and performance tuning have a single source of truth.
library;

/// Quality presets trading shader/particle richness for 60 fps on budget phones.
enum QualityTier {
  /// Tier B fragment shader (falls back to Tier A on error) + full 80-particle pool.
  high,

  /// Tier A Catmull-Rom painter + half-cap 40-particle pool.
  medium,

  /// Tier A Catmull-Rom painter, 16 sim columns, minimal 16-particle pool.
  low,
}

/// Application-wide identifiers and compile-time flags.
abstract final class AppConfig {
  /// Display title shown in window chrome and headers.
  static const String appTitle = "Don't Spill";

  /// Optional `--dart-define=TILT=debug|sensor|auto` override.
  static const String tiltModeOverride = String.fromEnvironment(
    'TILT',
    defaultValue: 'auto',
  );

  /// Optional `--dart-define=QUALITY=high|medium|low` override.
  static const String qualityTierOverride = String.fromEnvironment(
    'QUALITY',
    defaultValue: 'high',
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

/// Tunables for the 1D shallow-water [LiquidSim] physics engine.
abstract final class LiquidSimConfig {
  /// Standard Earth gravitational acceleration magnitude (m/s^2).
  static const double earthGravity = 9.81;

  /// Default number of fluid height columns across the glass interior.
  static const int defaultColumns = 24;

  /// Minimum supported fluid height columns.
  static const int minColumns = 12;

  /// Maximum supported fluid height columns.
  static const int maxColumns = 48;

  /// Default interior glass width in meters (8 cm chai glass).
  static const double defaultWidthMeters = 0.08;

  /// Default glass rim height in meters (12 cm tall glass).
  static const double defaultRimHeightMeters = 0.12;

  /// Default initial fill fraction of rim volume (`85%`).
  static const double defaultInitialFillFraction = 0.85;

  /// Default gravity scaling factor yielding ~0.83 s first-mode slosh period.
  static const double defaultGScale = 0.15;

  /// Minimum clamped effective gravity scale to keep kappa well-defined.
  static const double minGScale = 0.0;

  /// Maximum clamped gravity scale.
  static const double maxGScale = 5.0;

  /// Default kinematic viscosity diffusion coefficient (m^2/s) baseline.
  static const double defaultViscosity = 0.00018;

  /// Minimum column depth considered wet (meters).
  static const double dryHeightEpsilon = 1e-6;

  /// Maximum velocity multiplier relative to gravity wave scale.
  static const double maxVelocityWaveMultiplier = 8.0;

  /// Hard upper cap on internal stability substeps per call.
  static const int maxInternalSubsteps = 64;

  /// Maximum pre-allocated spill events tracked per step.
  static const int maxSpillEventsPerStep = 32;

  /// Multiplier converting turbulence `|du|` into foam thickness (m).
  static const double foamTurbulenceScale = 0.012;

  /// Multiplier converting spatial velocity shear into foam rate (m/s per unit).
  static const double foamShearScale = 0.004;

  /// Multiplier converting vertical jolt magnitude `|dgy|` into fizz foam.
  static const double foamVerticalJoltScale = 0.0022;

  /// Maximum foam thickness relative to [rimHeight].
  static const double maxFoamHeightFraction = 0.35;

  /// Fraction of overflowing foam volume converted into liquid spill loss.
  static const double foamOverLiquidRatio = 0.22;

  /// Default vertical jolt acceleration for Sim Lab "Bump" button (m/s^2).
  static const double simLabDefaultBumpAccel = 22.0;

  /// Default horizontal impulse acceleration for Sim Lab "Shove" button (m/s^2).
  static const double simLabDefaultShoveAccel = 10.0;

  /// Duration of Sim Lab button impulse pulses in seconds.
  static const double simLabPulseDurationSeconds = 0.085;
}

/// Tunables for liquid rendering quality tiers, shaders, particles, and puddles.
abstract final class RenderQualityConfig {
  /// Active default quality tier resolved from `--dart-define=QUALITY`.
  static QualityTier get defaultQualityTier => switch (
    AppConfig.qualityTierOverride.toLowerCase()
  ) {
    'low' => QualityTier.low,
    'medium' => QualityTier.medium,
    _ => QualityTier.high,
  };

  /// Asset path to the compiled Tier B liquid fragment shader.
  static const String liquidShaderAsset = 'shaders/liquid.frag';

  /// Fixed maximum live particle capacity across all pools.
  static const int maxParticlesHigh = 80;

  /// Half-cap live particle limit for [QualityTier.medium].
  static const int maxParticlesMedium = 40;

  /// Minimal live particle limit for [QualityTier.low].
  static const int maxParticlesLow = 16;

  /// Simulation columns used on [QualityTier.high] and [QualityTier.medium].
  static const int columnsHighMedium = 24;

  /// Reduced simulation columns used on [QualityTier.low].
  static const int columnsLow = 16;

  /// Number of packed float slots (8 vec4 uniforms) passed to `liquid.frag`.
  static const int shaderPackedHeightCount = 32;

  /// Maximum animated top-edge ripple amplitude in logical pixels.
  static const double topRippleAmplitudePx = 3.2;

  /// Near-rim fill threshold (`90%`) above which edge drips begin falling.
  static const double edgeDripThresholdRatio = 0.90;

  /// Maximum width of the floor puddle in logical pixels at full spill.
  static const double maxPuddleWidthPx = 156.0;

  /// Minimum visible puddle width once any measurable spill occurs.
  static const double minPuddleWidthPx = 18.0;

  /// Returns whether Tier B fragment shader rendering is enabled for [tier].
  static bool usesShader(QualityTier tier) => tier == QualityTier.high;

  /// Returns live particle cap for [tier].
  static int maxParticlesForTier(QualityTier tier) => switch (tier) {
    QualityTier.high => maxParticlesHigh,
    QualityTier.medium => maxParticlesMedium,
    QualityTier.low => maxParticlesLow,
  };

  /// Returns simulation column count for [tier].
  static int columnsForTier(QualityTier tier) => switch (tier) {
    QualityTier.high => columnsHighMedium,
    QualityTier.medium => columnsHighMedium,
    QualityTier.low => columnsLow,
  };
}
