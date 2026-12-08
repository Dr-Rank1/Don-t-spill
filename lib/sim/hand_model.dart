/// Pure-Dart human hand physics, walking pace coupling, calibration offsets,
/// accessibility assist settings, and emergency sip mechanics.
library;

import 'dart:math' as math;

import '../core/config.dart';
import 'liquid_sim.dart';
import 'tray_spec.dart';

/// Neutral phone orientation offsets recorded during 3-second calibration.
class CalibrationData {
  /// Creates calibration offsets in radians.
  const CalibrationData({
    this.neutralRollRad = 0.0,
    this.neutralPitchRad = 0.0,
    this.isCalibrated = false,
  });

  /// Uncalibrated identity offsets.
  static const CalibrationData identity = CalibrationData();

  /// Neutral resting roll angle (rad) subtracted from raw phone roll.
  final double neutralRollRad;

  /// Neutral resting pitch angle (rad) subtracted from raw phone pitch.
  final double neutralPitchRad;

  /// Whether user calibration has been recorded.
  final bool isCalibrated;

  /// Applies stored calibration offsets to raw `(rollRad, pitchRad)`.
  ///
  /// When [isDebugSource] is `false` (physical sensor), tilting the top of the
  /// phone forward/down decreases elevation angle, so forward pitch delta is
  /// negated so leaning forward produces positive hurry pace.
  ({double rollRad, double pitchForwardRad}) applyToRaw(
    double rawRollRad,
    double rawPitchRad, {
    bool isDebugSource = false,
  }) {
    final rollDelta = rawRollRad - neutralRollRad;
    final pitchDelta = rawPitchRad - neutralPitchRad;
    return (
      rollRad: rollDelta,
      pitchForwardRad: isDebugSource ? pitchDelta : -pitchDelta,
    );
  }

  CalibrationData copyWith({
    double? neutralRollRad,
    double? neutralPitchRad,
    bool? isCalibrated,
  }) {
    return CalibrationData(
      neutralRollRad: neutralRollRad ?? this.neutralRollRad,
      neutralPitchRad: neutralPitchRad ?? this.neutralPitchRad,
      isCalibrated: isCalibrated ?? this.isCalibrated,
    );
  }
}

/// Player assist & accessibility preferences.
class AssistSettings {
  /// Creates immutable assist/accessibility settings.
  const AssistSettings({
    this.steadyAssistLevel = 0,
    this.sensitivity = 1.0,
    this.invertRoll = false,
    this.leftHandMirror = false,
  }) : assert(
         steadyAssistLevel >= 0 &&
             steadyAssistLevel <= AssistConfig.maxSteadyAssistLevel,
       ),
       assert(
         sensitivity >= AssistConfig.minSensitivity &&
             sensitivity <= AssistConfig.maxSensitivity,
       );

  /// Steady Assist level `0..3` (reduces disturbance gain + adds auto-leveling).
  final int steadyAssistLevel;

  /// Input sensitivity multiplier (`0.5..2.0`).
  final double sensitivity;

  /// Whether left/right roll input is inverted.
  final bool invertRoll;

  /// Whether HUD & carry hand are mirrored for left-handed players.
  final bool leftHandMirror;

  /// Disturbance multiplier for [steadyAssistLevel].
  double get disturbanceGain =>
      AssistConfig.disturbanceGainByLevel[steadyAssistLevel.clamp(0, 3)];

  /// Auto-leveling counter-tilt fraction for [steadyAssistLevel].
  double get autoLevelGain =>
      AssistConfig.autoLevelGainByLevel[steadyAssistLevel.clamp(0, 3)];

  AssistSettings copyWith({
    int? steadyAssistLevel,
    double? sensitivity,
    bool? invertRoll,
    bool? leftHandMirror,
  }) {
    return AssistSettings(
      steadyAssistLevel: steadyAssistLevel ?? this.steadyAssistLevel,
      sensitivity: sensitivity ?? this.sensitivity,
      invertRoll: invertRoll ?? this.invertRoll,
      leftHandMirror: leftHandMirror ?? this.leftHandMirror,
    );
  }
}

/// Event emitted when Baraka begins or performs an Emergency Sip.
class SipEvent {
  /// Creates a sneaky sip telemetry event.
  const SipEvent({
    required this.sipIndex,
    required this.volumeDrained,
    required this.remainingFraction,
    required this.timestampSeconds,
  });

  /// 1-based counter of sneaky sips in the current run.
  final int sipIndex;

  /// Volume drained during the initiating step.
  final double volumeDrained;

  /// Remaining liquid fraction right after the sip began.
  final double remainingFraction;

  /// Simulation elapsed time when the sip started.
  final double timestampSeconds;
}

/// Snapshot of tray, hand spring, disturbance, pace, and sip state.
class TrayState {
  /// Creates a tray state snapshot.
  const TrayState({
    required this.angle,
    required this.angularVel,
    required this.angularAccel,
    required this.playerAngle,
    required this.playerAngularVel,
    required this.disturbanceAngle,
    required this.disturbanceAngularVel,
    required this.paceMultiplier,
    required this.paceAccelX,
    required this.walkingBobAccelY,
    required this.glassAccelX,
    required this.glassAccelY,
    required this.sneakySipCount,
    required this.isSipping,
    required this.sipVolumeDrained,
  });

  /// Initial resting tray state.
  static const TrayState zero = TrayState(
    angle: 0.0,
    angularVel: 0.0,
    angularAccel: 0.0,
    playerAngle: 0.0,
    playerAngularVel: 0.0,
    disturbanceAngle: 0.0,
    disturbanceAngularVel: 0.0,
    paceMultiplier: PaceConfig.neutralPaceMultiplier,
    paceAccelX: 0.0,
    walkingBobAccelY: 0.0,
    glassAccelX: 0.0,
    glassAccelY: 0.0,
    sneakySipCount: 0,
    isSipping: false,
    sipVolumeDrained: 0.0,
  );

  /// Total tray angle in radians (`playerAngle + disturbanceAngle`).
  final double angle;

  /// Total tray angular velocity in rad/s.
  final double angularVel;

  /// Total tray angular acceleration in rad/s^2.
  final double angularAccel;

  /// Spring-smoothed player hand angle in radians.
  final double playerAngle;

  /// Player hand angular velocity in rad/s.
  final double playerAngularVel;

  /// External disturbance oscillator angle in radians.
  final double disturbanceAngle;

  /// External disturbance angular velocity in rad/s.
  final double disturbanceAngularVel;

  /// Smoothed walking speed multiplier (`0.6..1.6`).
  final double paceMultiplier;

  /// Horizontal linear acceleration caused by walking speed changes (m/s^2).
  final double paceAccelX;

  /// Subtle sinusoidal stride bob vertical acceleration (m/s^2).
  final double walkingBobAccelY;

  /// Total horizontal linear acceleration applied to the glass (m/s^2).
  final double glassAccelX;

  /// Total vertical linear acceleration applied to the glass (m/s^2).
  final double glassAccelY;

  /// Count of sneaky emergency sips taken in this run.
  final int sneakySipCount;

  /// Whether Emergency Sip is actively draining right now.
  final bool isSipping;

  /// Total liquid volume consumed by sneaky sips.
  final double sipVolumeDrained;
}

/// Simulates the waiter's forearm/wrist balance dynamics, walking pace inertia,
/// external disturbance oscillator, and sneaky emergency sip behavior.
class HandModel {
  /// Creates a hand & tray balance model.
  HandModel({
    this.armLengthMeters = HandConfig.trayArmLengthMeters,
    this.springNaturalFreq = HandConfig.springNaturalFreqRadPerSec,
    this.springDampingRatio = HandConfig.springDampingRatio,
    this.disturbanceFreq = HandConfig.disturbanceFreqRadPerSec,
    this.disturbanceDampingRatio = HandConfig.disturbanceDampingRatio,
    this.enableWalkingBob = true,
  });

  /// Effective wrist-to-glass lever arm (meters).
  final double armLengthMeters;

  /// Player spring natural frequency (rad/s).
  final double springNaturalFreq;

  /// Player spring damping ratio.
  final double springDampingRatio;

  /// Disturbance oscillator natural frequency (rad/s).
  final double disturbanceFreq;

  /// Disturbance oscillator damping ratio.
  final double disturbanceDampingRatio;

  /// Whether rhythmic stride vertical bobbing is enabled while walking.
  final bool enableWalkingBob;

  double _playerAngle = 0.0;
  double _playerVel = 0.0;
  double _playerAccel = 0.0;

  double _disturbanceAngle = 0.0;
  double _disturbanceVel = 0.0;
  double _disturbanceAccel = 0.0;

  double _continuousWindTorque = 0.0;
  double _lateralForceAccelX = 0.0;
  double _verticalImpulseAccelY = 0.0;

  double _paceMultiplier = PaceConfig.neutralPaceMultiplier;
  double _paceAccelX = 0.0;
  double _walkingBobAccelY = 0.0;
  double _stridePhase = 0.0;
  double _elapsedSeconds = 0.0;

  double _glassAccelX = 0.0;
  double _glassAccelY = 0.0;

  int _sneakySipCount = 0;
  bool _wasSipping = false;
  bool _isSipping = false;
  double _sipVolumeDrained = 0.0;
  SipEvent? _lastSipEvent;

  /// Latest [SipEvent] produced during the most recent [step] (if any).
  SipEvent? get lastSipEvent => _lastSipEvent;

  /// Total sneaky sips recorded so far.
  int get sneakySipCount => _sneakySipCount;

  /// Current tray & hand state snapshot.
  TrayState get state => TrayState(
    angle: _playerAngle + _disturbanceAngle,
    angularVel: _playerVel + _disturbanceVel,
    angularAccel: _playerAccel + _disturbanceAccel,
    playerAngle: _playerAngle,
    playerAngularVel: _playerVel,
    disturbanceAngle: _disturbanceAngle,
    disturbanceAngularVel: _disturbanceVel,
    paceMultiplier: _paceMultiplier,
    paceAccelX: _paceAccelX,
    walkingBobAccelY: _walkingBobAccelY,
    glassAccelX: _glassAccelX,
    glassAccelY: _glassAccelY,
    sneakySipCount: _sneakySipCount,
    isSipping: _isSipping,
    sipVolumeDrained: _sipVolumeDrained,
  );

  /// Resets all angles, velocities, disturbances, pace, and sip counters.
  void reset() {
    _playerAngle = 0.0;
    _playerVel = 0.0;
    _playerAccel = 0.0;
    _disturbanceAngle = 0.0;
    _disturbanceVel = 0.0;
    _disturbanceAccel = 0.0;
    _continuousWindTorque = 0.0;
    _lateralForceAccelX = 0.0;
    _verticalImpulseAccelY = 0.0;
    _paceMultiplier = PaceConfig.neutralPaceMultiplier;
    _paceAccelX = 0.0;
    _walkingBobAccelY = 0.0;
    _stridePhase = 0.0;
    _elapsedSeconds = 0.0;
    _glassAccelX = 0.0;
    _glassAccelY = 0.0;
    _sneakySipCount = 0;
    _wasSipping = false;
    _isSipping = false;
    _sipVolumeDrained = 0.0;
    _lastSipEvent = null;
  }

  /// Applies an instantaneous angular impulse to the disturbance oscillator.
  void applyImpulse(
    double torque, {
    AssistSettings assist = const AssistSettings(),
    TraySpec tray = TraySpec.standard,
  }) {
    if (!torque.isFinite) {
      return;
    }
    _disturbanceVel += torque * assist.disturbanceGain * tray.disturbanceGainMultiplier;
  }

  /// Applies a lateral horizontal force (m/s^2) and couples wrist torque.
  void applyForce(
    double lateral, {
    AssistSettings assist = const AssistSettings(),
    TraySpec tray = TraySpec.standard,
  }) {
    if (!lateral.isFinite) {
      return;
    }
    final gained =
        lateral * assist.disturbanceGain * tray.disturbanceGainMultiplier;
    _lateralForceAccelX += gained;
    _disturbanceVel += gained * HandConfig.lateralForceToTorque;
  }

  /// Applies a vertical bump acceleration jolt (m/s^2) onto the glass.
  void applyVerticalJolt(
    double verticalAccel, {
    AssistSettings assist = const AssistSettings(),
    TraySpec tray = TraySpec.standard,
  }) {
    if (!verticalAccel.isFinite) {
      return;
    }
    _verticalImpulseAccelY +=
        verticalAccel * assist.disturbanceGain * tray.disturbanceGainMultiplier;
  }

  /// Sets continuous external wind torque applied to the disturbance oscillator.
  void setContinuous(double windTorque) {
    if (!windTorque.isFinite) {
      return;
    }
    _continuousWindTorque = windTorque;
  }

  /// Maps raw roll angle through dead zone (`1.5°`), sensitivity, invert, and `±40°` clamp.
  static double mapPlayerRollTarget(
    double calibratedRollRad, {
    AssistSettings assist = const AssistSettings(),
  }) {
    if (!calibratedRollRad.isFinite) {
      return 0.0;
    }
    final signFlip = assist.invertRoll ? -1.0 : 1.0;
    final raw = calibratedRollRad * signFlip;
    final mag = raw.abs();
    if (mag <= HandConfig.rollDeadZoneRad) {
      return 0.0;
    }
    final effective =
        (raw >= 0.0 ? 1.0 : -1.0) *
        (mag - HandConfig.rollDeadZoneRad) *
        assist.sensitivity;
    return effective.clamp(
      -HandConfig.maxPlayerAngleRad,
      HandConfig.maxPlayerAngleRad,
    );
  }

  /// Maps calibrated forward pitch through `±5°` neutral zone to `0.6x..1.6x` pace.
  static double mapTargetPace(double forwardPitchRad) {
    if (!forwardPitchRad.isFinite) {
      return PaceConfig.neutralPaceMultiplier;
    }
    final mag = forwardPitchRad.abs();
    if (mag <= PaceConfig.pitchNeutralZoneRad) {
      return PaceConfig.neutralPaceMultiplier;
    }
    final excess = (mag - PaceConfig.pitchNeutralZoneRad).clamp(
      0.0,
      PaceConfig.fullPacePitchSpanRad,
    );
    final t = excess / PaceConfig.fullPacePitchSpanRad;
    if (forwardPitchRad >= 0.0) {
      return PaceConfig.neutralPaceMultiplier +
          t * (PaceConfig.maxPaceMultiplier - PaceConfig.neutralPaceMultiplier);
    }
    return PaceConfig.neutralPaceMultiplier -
        t * (PaceConfig.neutralPaceMultiplier - PaceConfig.minPaceMultiplier);
  }

  /// Advances hand spring, disturbance oscillator, walking pace, and optional
  /// emergency sip over [dt] seconds.
  ///
  /// When [bypassDeadZoneAndAssist] is `true` (used for bots / automated control),
  /// [rawRollRad] drives the spring target directly (still clamped to `±40°`).
  TrayState step({
    required double dt,
    required double rawRollRad,
    double rawPitchRad = 0.0,
    bool isDebugSource = true,
    CalibrationData calibration = CalibrationData.identity,
    AssistSettings assist = const AssistSettings(),
    TraySpec tray = TraySpec.standard,
    double armLengthEffect = 1.0,
    bool bypassDeadZoneAndAssist = false,
    bool emergencySipHeld = false,
    LiquidSim? liquidSim,
  }) {
    _lastSipEvent = null;
    if (!dt.isFinite || dt <= 0.0) {
      return state;
    }

    _elapsedSeconds += dt;
    final calibrated = calibration.applyToRaw(
      rawRollRad,
      rawPitchRad,
      isDebugSource: isDebugSource,
    );

    final double baseDesiredRoll;
    if (bypassDeadZoneAndAssist) {
      baseDesiredRoll = calibrated.rollRad.clamp(
        -HandConfig.maxPlayerAngleRad,
        HandConfig.maxPlayerAngleRad,
      );
    } else {
      baseDesiredRoll = mapPlayerRollTarget(
        calibrated.rollRad,
        assist: assist,
      );
    }

    // Substep second-order springs for numerical accuracy across frame rates.
    final substeps = math.max(
      1,
      (dt / HandConfig.maxSubstepDtSeconds).ceil().clamp(1, 32),
    );
    final dtSub = dt / substeps;
    final effectiveWn =
        springNaturalFreq / math.sqrt(math.max(0.5, tray.inertiaMultiplier));
    final wn2 = effectiveWn * effectiveWn;
    final damp2ZetaWn = 2.0 * springDampingRatio * effectiveWn;
    final effectiveWd =
        disturbanceFreq / math.sqrt(math.max(0.5, tray.inertiaMultiplier));
    final wd2 = effectiveWd * effectiveWd;
    final damp2ZetaWd = 2.0 * disturbanceDampingRatio * effectiveWd;
    final distGain = assist.disturbanceGain * tray.disturbanceGainMultiplier;
    final autoGain = bypassDeadZoneAndAssist ? 0.0 : assist.autoLevelGain;

    for (var s = 0; s < substeps; s++) {
      // Disturbance oscillator driven by continuous wind torque (scaled by assist).
      final windTorque = _continuousWindTorque * distGain;
      _disturbanceAccel =
          windTorque - wd2 * _disturbanceAngle - damp2ZetaWd * _disturbanceVel;
      _disturbanceVel += _disturbanceAccel * dtSub;
      _disturbanceAngle = (_disturbanceAngle + _disturbanceVel * dtSub).clamp(
        -HandConfig.maxPlayerAngleRad,
        HandConfig.maxPlayerAngleRad,
      );

      // Player wrist spring with optional Steady Assist auto-leveling counter-tilt.
      final targetWithAssist = (baseDesiredRoll - autoGain * _disturbanceAngle)
          .clamp(-HandConfig.maxPlayerAngleRad, HandConfig.maxPlayerAngleRad);
      _playerAccel =
          wn2 * (targetWithAssist - _playerAngle) - damp2ZetaWn * _playerVel;
      _playerVel += _playerAccel * dtSub;
      _playerAngle = (_playerAngle + _playerVel * dtSub).clamp(
        -HandConfig.maxPlayerAngleRad,
        HandConfig.maxPlayerAngleRad,
      );
    }

    // Walking pace smoothing and dv/dt horizontal acceleration on glass (g-scaled for LiquidSim).
    final targetPace = mapTargetPace(calibrated.pitchForwardRad);
    final prevPace = _paceMultiplier;
    final paceAlpha =
        1.0 - math.exp(-dt / PaceConfig.smoothingTimeConstantSeconds);
    _paceMultiplier += (targetPace - _paceMultiplier) * paceAlpha;
    final dPaceDt = (_paceMultiplier - prevPace) / dt;
    _paceAccelX =
        dPaceDt *
        PaceConfig.baseWalkSpeedMetersPerSec *
        HandConfig.simAccelScale;

    if (enableWalkingBob) {
      _stridePhase += dt * PaceConfig.baseStrideHz * _paceMultiplier;
      _walkingBobAccelY =
          PaceConfig.strideBobAmplitude *
          HandConfig.simAccelScale *
          _paceMultiplier *
          math.sin(2.0 * math.pi * _stridePhase);
    } else {
      _walkingBobAccelY = 0.0;
    }

    final totalAngularAccel = _playerAccel + _disturbanceAccel;
    final armSign = assist.leftHandMirror ? -1.0 : 1.0;
    final effectiveArmLength = armLengthMeters * armLengthEffect.clamp(0.5, 2.0);

    _glassAccelX =
        totalAngularAccel *
            effectiveArmLength *
            HandConfig.simAccelScale *
            armSign +
        _paceAccelX +
        _lateralForceAccelX * HandConfig.simAccelScale;
    _glassAccelY = _walkingBobAccelY + _verticalImpulseAccelY;

    // Decay transient external impulses after feeding this step cleanly.
    final impulseDecay = math.exp(-dt * 24.0);
    _lateralForceAccelX *= impulseDecay;
    _verticalImpulseAccelY *= impulseDecay;
    if (_lateralForceAccelX.abs() < 1e-4) {
      _lateralForceAccelX = 0.0;
    }
    if (_verticalImpulseAccelY.abs() < 1e-4) {
      _verticalImpulseAccelY = 0.0;
    }

    // Emergency sip: drains ~6%/sec from top only while fill > 20%.
    if (emergencySipHeld && liquidSim != null) {
      final drained = liquidSim.drainTopFraction(
        AssistConfig.emergencySipRatePerSec * dt,
        minRemainingFraction: AssistConfig.emergencySipMinFill,
      );
      if (drained > 0.0) {
        _isSipping = true;
        _sipVolumeDrained += drained;
        if (!_wasSipping) {
          _sneakySipCount++;
          _lastSipEvent = SipEvent(
            sipIndex: _sneakySipCount,
            volumeDrained: drained,
            remainingFraction: liquidSim.remainingFraction,
            timestampSeconds: _elapsedSeconds,
          );
        }
        _wasSipping = true;
      } else {
        _isSipping = false;
        _wasSipping = false;
      }
    } else {
      _isSipping = false;
      _wasSipping = false;
    }

    return state;
  }
}
