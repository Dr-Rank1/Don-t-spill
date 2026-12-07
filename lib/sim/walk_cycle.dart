/// Pure-Dart walk cycle phase oscillator emitting synchronized footfall impulses.
library;

import 'dart:math' as math;

import '../core/config.dart';

/// Vertical footfall impulse emitted cleanly on the exact step a foot hits ground.
class FootfallEvent {
  /// Creates a footfall telemetry event.
  const FootfallEvent({
    required this.stepIndex,
    required this.isRightFoot,
    required this.walkPhase,
    required this.paceMultiplier,
    required this.impulseMagnitude,
  });

  /// 1-based monotonic count of footsteps taken in the current walk.
  final int stepIndex;

  /// Whether the right leg struck ground (`false` for left leg strike).
  final bool isRightFoot;

  /// Normalized stride phase at contact (`~0.0` or `~0.5`).
  final double walkPhase;

  /// Active speed multiplier when the step struck (`0.6..1.6`).
  final double paceMultiplier;

  /// Vertical impulse acceleration (m/s^2) scaled by walking speed.
  final double impulseMagnitude;
}

/// Immutable walk-gait pose & squash-and-stretch snapshot for renderers.
class WalkCycleState {
  /// Creates a snapshot of the walk gait.
  const WalkCycleState({
    required this.walkPhase,
    required this.worldDistancePx,
    required this.stepCount,
    required this.hipBobPx,
    required this.squashX,
    required this.squashY,
    required this.footImpactPulse,
  });

  /// Resting standing pose.
  static const WalkCycleState rest = WalkCycleState(
    walkPhase: 0.0,
    worldDistancePx: 0.0,
    stepCount: 0,
    hipBobPx: 0.0,
    squashX: 1.0,
    squashY: 1.0,
    footImpactPulse: 0.0,
  );

  /// Periodic phase in `[0, 1)`: `0.0` = right strike, `0.5` = left strike.
  final double walkPhase;

  /// Cumulative horizontal distance walked rightwards in logical world pixels.
  final double worldDistancePx;

  /// Cumulative footfalls emitted so far.
  final int stepCount;

  /// Vertical body offset in pixels (negative = upward rebound between strikes).
  final double hipBobPx;

  /// Horizontal squash factor (>1 right on impact, <1 during upward stride).
  final double squashX;

  /// Vertical stretch factor (<1 right on impact, >1 during upward stride).
  final double squashY;

  /// Decaying `[0, 1]` contact impact pulse synchronized with step strikes.
  final double footImpactPulse;
}

/// Drives Baraka's synchronized gait phase, world scrolling distance,
/// squash-and-stretch curve, and speed-scaled footfall vertical impulses.
class WalkCycle {
  /// Creates a walk cycle starting cleanly near the first stride mid-step.
  WalkCycle({double initialPhase = 0.25})
    : _walkPhase = initialPhase - initialPhase.floorToDouble();

  double _walkPhase;
  double _worldDistancePx = 0.0;
  int _stepCount = 0;
  double _footImpactPulse = 0.0;
  double _hipBobPx = 0.0;
  double _squashX = 1.0;
  double _squashY = 1.0;
  FootfallEvent? _lastFootfall;

  /// Footfall event emitted on the most recent [step] call, or `null`.
  FootfallEvent? get lastFootfall => _lastFootfall;

  /// Current walk pose snapshot.
  WalkCycleState get state => WalkCycleState(
    walkPhase: _walkPhase,
    worldDistancePx: _worldDistancePx,
    stepCount: _stepCount,
    hipBobPx: _hipBobPx,
    squashX: _squashX,
    squashY: _squashY,
    footImpactPulse: _footImpactPulse,
  );

  /// Resets stride phase, traveled distance, and step counter.
  void reset({double initialPhase = 0.25}) {
    _walkPhase = initialPhase - initialPhase.floorToDouble();
    _worldDistancePx = 0.0;
    _stepCount = 0;
    _footImpactPulse = 0.0;
    _hipBobPx = 0.0;
    _squashX = 1.0;
    _squashY = 1.0;
    _lastFootfall = null;
  }

  /// Advances gait phase over [dt] seconds at [paceMultiplier] (`0.6..1.6`).
  ///
  /// When `isWalking` is `false` (e.g., at table delivery), distance & phase
  /// hold smoothly and squash/impact decay back to rest. Returns a
  /// [FootfallEvent] on the exact tick a heel touches ground (`phase` crosses
  /// `0.5` left strike or wraps `1.0 -> 0.0` right strike).
  FootfallEvent? step({
    required double dt,
    required double paceMultiplier,
    bool isWalking = true,
  }) {
    _lastFootfall = null;
    if (!dt.isFinite || dt <= 0.0) {
      return null;
    }

    final safePace = (paceMultiplier.isFinite ? paceMultiplier : 1.0).clamp(
      0.0,
      PaceConfig.maxPaceMultiplier * 1.25,
    );

    if (!isWalking || safePace <= 1e-4) {
      final decay = math.exp(-dt * 12.0);
      _footImpactPulse *= decay;
      _hipBobPx *= decay;
      _squashX = 1.0 + (_squashX - 1.0) * decay;
      _squashY = 1.0 + (_squashY - 1.0) * decay;
      return null;
    }

    // 1 full cycle = 2 steps (right at 0.0, left at 0.5).
    final fullCycleHz = 0.5 * PaceConfig.baseStrideHz * safePace;
    final prevPhase = _walkPhase;
    final rawNextPhase = prevPhase + dt * fullCycleHz;
    _worldDistancePx += dt * StageConfig.baseWalkPixelsPerSec * safePace;

    FootfallEvent? emitted;
    if (prevPhase < 0.5 && rawNextPhase >= 0.5) {
      emitted = _triggerStrike(
        isRightFoot: false,
        phaseAtContact: 0.5,
        paceMultiplier: safePace,
      );
    } else if (rawNextPhase >= 1.0) {
      emitted = _triggerStrike(
        isRightFoot: true,
        phaseAtContact: 0.0,
        paceMultiplier: safePace,
      );
    }

    _walkPhase = rawNextPhase - rawNextPhase.floorToDouble();

    // Exponentially decay contact pulse between footsteps.
    _footImpactPulse *= math.exp(-dt * 9.5);

    // Compute volume-preserving squash-and-stretch + double-frequency stride bob.
    // Phase 0.0 / 0.5 = foot contact (low hip, vertical squash, horizontal widen).
    // Phase 0.25 / 0.75 = mid-swing pass (high hip, slight vertical stretch).
    final twoStepWave = math.cos(4.0 * math.pi * _walkPhase);
    // Contact pulse peaks right at strike (`twoStepWave == +1`) then rebounds.
    final squashAmp =
        StageConfig.walkSquashStretchAmp *
        (0.65 + 0.35 * (safePace / PaceConfig.neutralPaceMultiplier)) *
        (0.55 + 0.45 * _footImpactPulse);
    _squashY = (1.0 - twoStepWave * squashAmp).clamp(0.86, 1.14);
    _squashX = (1.0 / _squashY).clamp(0.86, 1.14);
    // Double-frequency hop lifts body upward between contacts (`hipBob <= 0`).
    _hipBobPx = -5.5 * (1.0 - twoStepWave) * 0.5 * (0.6 + 0.4 * safePace);

    _lastFootfall = emitted;
    return emitted;
  }

  /// Computes footfall vertical impulse acceleration (m/s^2) scaling super-linearly
  /// with speed so cautious walks stay tranquil while hurrying thumps harder.
  static double impulseForSpeed(double paceMultiplier) {
    final safe = paceMultiplier.clamp(
      PaceConfig.minPaceMultiplier * 0.5,
      PaceConfig.maxPaceMultiplier * 1.5,
    );
    return StageConfig.baseStepImpulseAccelY *
        math.pow(safe, StageConfig.stepImpulseSpeedScale).toDouble();
  }

  FootfallEvent _triggerStrike({
    required bool isRightFoot,
    required double phaseAtContact,
    required double paceMultiplier,
  }) {
    _stepCount++;
    _footImpactPulse = 1.0;
    return FootfallEvent(
      stepIndex: _stepCount,
      isRightFoot: isRightFoot,
      walkPhase: phaseAtContact,
      paceMultiplier: paceMultiplier,
      impulseMagnitude: impulseForSpeed(paceMultiplier),
    );
  }
}
