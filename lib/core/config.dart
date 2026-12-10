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

  /// Optional `--dart-define=PERF_OVERLAY=true` live frame/particle/RSS overlay.
  static const bool perfOverlayEnabled = bool.fromEnvironment(
    'PERF_OVERLAY',
    defaultValue: false,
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

  /// Minimum interactive accessibility tap target size (dp).
  static const double minTapTargetDp = 48.0;

  /// Splash screen liquid fill animation duration.
  static const Duration splashDuration = Duration(milliseconds: 1500);

  /// Half-width (degrees) of the "level / safe" center zone on Steady-o-meter.
  static const double steadyLevelHalfAngleDeg = 8.0;

  /// Fixed sample capacity for Result screen slosh-over-time graph.
  static const int sloshHistoryCapacity = 160;

  /// Interval between recorded slosh history samples (seconds).
  static const double sloshSampleIntervalSeconds = 0.25;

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

/// Tunables for [HandModel] tray spring, disturbance oscillator, and arm coupling.
abstract final class HandConfig {
  /// Maximum player tray roll clamp in radians (`40 degrees`).
  static const double maxPlayerAngleRad = 40.0 * 3.141592653589793 / 180.0;

  /// Roll dead zone in radians (`1.5 degrees`).
  static const double rollDeadZoneRad = 1.5 * 3.141592653589793 / 180.0;

  /// Second-order player hand spring natural frequency (rad/s).
  static const double springNaturalFreqRadPerSec = 14.0;

  /// Second-order player hand spring damping ratio (~0.7 critically balanced).
  static const double springDampingRatio = 0.7;

  /// Disturbance damped oscillator natural frequency (rad/s).
  static const double disturbanceFreqRadPerSec = 6.5;

  /// Disturbance damped oscillator damping ratio.
  static const double disturbanceDampingRatio = 0.45;

  /// Effective forearm lever length (meters) converting tray angular accel to linear accel.
  static const double trayArmLengthMeters = 0.16;

  /// Gravity scale multiplier aligning hand/pace linear accelerations with [LiquidSimConfig.defaultGScale].
  static const double simAccelScale = LiquidSimConfig.defaultGScale;

  /// Coupling factor converting lateral force into wrist disturbance torque.
  static const double lateralForceToTorque = 0.22;

  /// Maximum internal substep dt for spring/oscillator stability (seconds).
  static const double maxSubstepDtSeconds = 1.0 / 240.0;
}

/// Tunables for pitch-driven walking pace and speed-change accelerations.
abstract final class PaceConfig {
  /// Minimum walking speed multiplier (leaning back / cautious creep).
  static const double minPaceMultiplier = 0.6;

  /// Neutral walking speed multiplier.
  static const double neutralPaceMultiplier = 1.0;

  /// Maximum walking speed multiplier (leaning forward / hurrying).
  static const double maxPaceMultiplier = 1.6;

  /// Pitch neutral dead zone in radians (`5 degrees`).
  static const double pitchNeutralZoneRad = 5.0 * 3.141592653589793 / 180.0;

  /// Pitch deflection beyond neutral reaching full min/max speed (`25 degrees`).
  static const double fullPacePitchSpanRad = 25.0 * 3.141592653589793 / 180.0;

  /// Exponential smoothing time constant (seconds) for pace transitions.
  static const double smoothingTimeConstantSeconds = 0.22;

  /// Physical walking speed at `1.0x` pace (m/s) used for `dv/dt` slosh acceleration.
  static const double baseWalkSpeedMetersPerSec = 1.50;

  /// Subtle vertical stride bob acceleration amplitude at `1.0x` pace (m/s^2).
  static const double strideBobAmplitude = 0.28;

  /// Base stride frequency (Hz) at `1.0x` pace.
  static const double baseStrideHz = 1.75;
}

/// Tunables for hold calibration, assist levels, and emergency sip.
abstract final class AssistConfig {
  /// Duration of the hold-angle calibration sampling window.
  static const double calibrationDurationSeconds = 3.0;

  /// Maximum Steady Assist level (0..3).
  static const int maxSteadyAssistLevel = 3;

  /// Disturbance gain multiplier indexed by Steady Assist level `0..3`.
  static const List<double> disturbanceGainByLevel = <double>[
    1.00,
    0.78,
    0.55,
    0.32,
  ];

  /// Gentle auto-leveling counter-tilt fraction indexed by Steady Assist level `0..3`.
  static const List<double> autoLevelGainByLevel = <double>[
    0.00,
    0.20,
    0.42,
    0.65,
  ];

  /// Minimum player input sensitivity multiplier.
  static const double minSensitivity = 0.5;

  /// Maximum player input sensitivity multiplier.
  static const double maxSensitivity = 2.0;

  /// Emergency sip drain rate (fraction of initial volume per second).
  static const double emergencySipRatePerSec = 0.06;

  /// Minimum remaining liquid fraction below which Emergency Sip stops.
  static const double emergencySipMinFill = 0.20;
}

/// Tunables for [BotPlayer] human-like PD controller and skill presets.
abstract final class BotConfig {
  /// Baseline human reaction latency in seconds (`180 ms`).
  static const double humanLatencySeconds = 0.18;

  /// Maximum delayed ring-buffer window supported by [BotPlayer].
  static const double maxDelayBufferSeconds = 0.35;

  /// Lookahead horizon (seconds) for reading upcoming telegraphed disturbances.
  static const double lookaheadSeconds = 0.25;
}

/// Tunables for sensor health detection and fallback.
abstract final class SensorFallbackConfig {
  /// Startup grace period before assuming missing accelerometer hardware.
  static const Duration sensorStartupTimeout = Duration(milliseconds: 1500);
}

/// Tunables for parallax stages, step impulses, camera dynamics, and budgets.
abstract final class StageConfig {
  /// Hard upper limit of draw calls permitted per parallax layer.
  static const int maxDrawOpsPerParallaxLayer = 40;

  /// World distance walked per second at 1.0x pace (logical pixels/sec).
  static const double baseWalkPixelsPerSec = 135.0;

  /// Base vertical footfall jolt at 1.0x pace (m/s^2) fed to [HandModel].
  static const double baseStepImpulseAccelY = 1.65;

  /// Multiplier scaling footfall jolt magnitude with walking speed (`0.6x..1.6x`).
  static const double stepImpulseSpeedScale = 1.45;

  /// Peak squash-and-stretch factor at footfall contact (`1.0 +/- amp`).
  static const double walkSquashStretchAmp = 0.085;

  /// Baseline camera horizontal lead distance (world px ahead of Baraka).
  static const double cameraBaseLookAheadPx = 44.0;

  /// Additional camera look-ahead multiplied by `(paceMultiplier - 1.0)`.
  static const double cameraSpeedLookAheadPx = 38.0;

  /// Exponential smoothing rate (1/s) for camera position and zoom.
  static const double cameraSmoothingRate = 5.5;

  /// Neutral camera zoom factor while walking calmly.
  static const double cameraBaseZoom = 1.0;

  /// Maximum cinematic zoom-in factor when `sloshEnergy` peaks at 1.0.
  static const double cameraMaxTensionZoom = 1.15;

  /// Camera pull-out zoom factor when framing Baraka + Customer at delivery.
  static const double cameraDeliveryZoom = 0.86;

  /// Ambient particle counts per [QualityTier].
  static const int ambientParticlesHigh = 28;
  static const int ambientParticlesMedium = 16;
  static const int ambientParticlesLow = 6;

  /// World walk duration used for scripted World 1 verification walks (seconds).
  static const double world1WalkDurationSeconds = 30.0;
}

/// Tunables for hazard telegraphs, physics impulses, level validation, and scoring.
abstract final class LevelConfig {
  /// Minimum guaranteed telegraph warning duration ahead of every hazard (seconds).
  static const double minTelegraphLeadSeconds = 1.2;

  /// Default telegraph lead distance (meters) ahead of hazards when unspecified.
  static const double defaultTelegraphDistanceMeters = 3.0;

  /// Minimum time separation between any two generated hazards (seconds).
  static const double minHazardGapSeconds = 0.9;

  /// Minimum time separation between two high-impulse generated hazards (seconds).
  static const double minBigImpulseGapSeconds = 1.2;

  /// Empty glass fill threshold triggering comedic spill failure.
  static const double spillFailThreshold = 0.02;

  /// Cumulative spill ratio (`< 0.5%`) awarding the Zero Spill bonus flag.
  static const double zeroSpillMaxFraction = 0.005;

  /// Duration Baraka rests tray cleanly when tapping a rest-stop table (seconds).
  static const double restStopDurationSeconds = 1.0;

  /// Alignment window around a rest-stop table center (meters) where tap engages.
  static const double restStopAlignRadiusMeters = 1.6;

  /// Base tip reward scalar before `percent^2 * (1 + streakBonus) * sipPenalty`.
  static const double baseTipCoins = 100.0;

  /// Bonus multiplier added per streak win, capped at 5 deliveries (`+0.75`).
  static const double streakBonusPerLevel = 0.15;
  static const double maxStreakBonus = 0.75;

  /// Per sneaky sip multiplicative tip penalty (`0.72` per sip).
  static const double sipTipPenaltyFactor = 0.72;

  /// Bonus tip multiplier (`+20%`) when player fulfills the level's Special Order drink.
  static const double specialOrderBonusMultiplier = 1.20;

  /// Fractional spill penalty added when a Milkshake's cherry slides off the surface.
  static const double cherryDropSpillPenalty = 0.08;
}

/// Tunables for specialized drink physics (viscous creep, cherry, ice floaters) & perks.
abstract final class DrinkVarietyConfig {
  /// Critical-damping onset threshold (`1/s`) above which thick liquids enter viscous creep.
  static const double thickViscousThreshold = 0.85;

  /// Linear multiplier mapping spec `damping` into baseline velocity decay (`1/s`).
  static const double baselineDampingGain = 2.6;

  /// Saturating viscous creep drag multiplier for thick drinks (`damping > threshold`).
  static const double thickViscousDragGain = 225.0;

  /// Denominator saturation factor keeping heavy syrups responsive while slow to settle.
  static const double thickDragSaturation = 1.0;

  /// Added inertial resistance factor per unit thickness above threshold.
  static const double thickInertiaScale = 0.35;

  /// Maximum combined tray/surface slope (rad) before the Milkshake cherry tumbles off.
  static const double cherryFallSlopeRad = 0.34;

  /// Default number of floating 1D ice cubes spawned in Iced Drink.
  static const int defaultIceCubeCount = 4;

  /// Liquid velocity kick imparted when an ice cube strikes a glass wall (m/s).
  static const double iceWallKickVelocity = 0.045;

  /// Duration of the one-use Steady Hands slow-mo perk (seconds).
  static const double steadyHandsDurationSeconds = 2.0;

  /// Time scale during Steady Hands perk (`0.42x` speed).
  static const double steadyHandsTimeScale = 0.42;

  /// Maximum spill volume fraction absorbed by the Coaster perk (`5%`).
  static const double coasterMaxAbsorbFraction = 0.05;

  /// Duration of the Anti-Foam Pill shield (seconds).
  static const double antiFoamDurationSeconds = 8.0;

  /// Foam generation multiplier while Anti-Foam Pill is active (`90%` reduction).
  static const double antiFoamGainMultiplier = 0.10;
}

/// Tunables for rolling p95 frame governance and dynamic [QualityTier] scaling.
abstract final class FrameGovernorConfig {
  /// Target combined UI build + GPU raster frame work budget (ms).
  static const double targetWorkBudgetMs = 12.0;

  /// Continuous duration above [targetWorkBudgetMs] before dropping one tier.
  static const double exceedHoldSeconds = 3.0;

  /// Hysteresis recovery threshold (ms) below which pressure clears safely.
  static const double hysteresisRecoverMs = 9.5;

  /// Sustained recovery duration (s) required before between-level upgrade.
  static const double recoverHoldSeconds = 4.0;

  /// Cooldown duration (s) enforced right after any tier transition.
  static const double dropCooldownSeconds = 3.0;

  /// Fixed rolling ring buffer capacity for p95 timing calculation (~1s @ 60Hz).
  static const int rollingSampleCapacity = 60;

  /// Minimum frames required before evaluating p95 drops cleanly.
  static const int minSamplesForEvaluation = 15;
}
