/// Pure-Dart automated bot waiter using a latency-delayed PD + feedforward
/// controller with human-like noise across novice, average, and expert skill.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../core/config.dart';
import 'hand_model.dart';

/// Skill profiles for [BotPlayer].
enum BotSkill {
  /// High latency/noise, reactive PD control, keeps >= 60% on flat+bump.
  novice,

  /// Moderate anticipation and hand steadiness.
  average,

  /// Sharp anticipation of telegraphed disturbances, keeps >= 95% on flat+bump.
  expert,
}

class _BotProfile {
  const _BotProfile({
    required this.kp,
    required this.leadSeconds,
    required this.feedforwardGain,
    required this.noiseStdRad,
    required this.latencySeconds,
  });

  final double kp;
  final double leadSeconds;
  final double feedforwardGain;
  final double noiseStdRad;
  final double latencySeconds;

  static _BotProfile forSkill(BotSkill skill) => switch (skill) {
    BotSkill.novice => const _BotProfile(
      kp: 0.35,
      leadSeconds: 0.0,
      feedforwardGain: 0.02,
      noiseStdRad: 0.18,
      latencySeconds: BotConfig.humanLatencySeconds,
    ),
    BotSkill.average => const _BotProfile(
      kp: 0.58,
      leadSeconds: 0.015,
      feedforwardGain: 0.35,
      noiseStdRad: 0.028,
      latencySeconds: BotConfig.humanLatencySeconds,
    ),
    BotSkill.expert => const _BotProfile(
      kp: 0.68,
      leadSeconds: 0.0,
      feedforwardGain: 0.70,
      noiseStdRad: 0.002,
      latencySeconds: BotConfig.humanLatencySeconds,
    ),
  };
}

/// PD + telegraphed disturbance feedforward waiter controller with a 180 ms
/// human reaction delay buffer and zero per-step allocations.
class BotPlayer {
  /// Creates a bot waiter controller with deterministic [seed].
  BotPlayer({
    BotSkill skill = BotSkill.average,
    int seed = 99,
    double simHz = GameLoopConfig.simHz * 1.0,
  }) : _skill = skill,
       _profile = _BotProfile.forSkill(skill),
       _rng = math.Random(seed),
       _simHz = simHz,
       _bufferSize = math.max(
         8,
         (BotConfig.maxDelayBufferSeconds * simHz).ceil() + 2,
       ),
       _commandRing = Float64List(
         math.max(8, (BotConfig.maxDelayBufferSeconds * simHz).ceil() + 2),
       );

  final math.Random _rng;
  final double _simHz;
  final int _bufferSize;
  final Float64List _commandRing;

  BotSkill _skill;
  _BotProfile _profile;
  int _writeIndex = 0;
  double _filteredNoise = 0.0;
  double _filteredFeedforward = 0.0;
  double _lastCommand = 0.0;

  /// Active bot skill level.
  BotSkill get skill => _skill;
  set skill(BotSkill value) {
    _skill = value;
    _profile = _BotProfile.forSkill(value);
  }

  /// Latest output desired tray roll command in radians.
  double get lastCommand => _lastCommand;

  /// Clears delayed command ring and noise state.
  void reset() {
    for (var i = 0; i < _commandRing.length; i++) {
      _commandRing[i] = 0.0;
    }
    _writeIndex = 0;
    _filteredNoise = 0.0;
    _filteredFeedforward = 0.0;
    _lastCommand = 0.0;
  }

  /// Computes the next desired player tray angle (rad) given [trayState] and
  /// an optional telegraphed [upcomingDisturbanceAngle] (rad).
  ///
  /// Reactive disturbance prediction passes through a 180 ms human delay ring
  /// buffer without closing a self-exciting loop on the wrist spring, while
  /// smoothed telegraph anticipation scales with [skill].
  double step({
    required double dt,
    required TrayState trayState,
    double upcomingDisturbanceAngle = 0.0,
  }) {
    if (dt <= 0.0 || !dt.isFinite) {
      return _lastCommand;
    }

    // Estimate & predict disturbance angle across human reaction latency.
    final predictedDisturbance =
        trayState.disturbanceAngle +
        trayState.disturbanceAngularVel * _profile.leadSeconds;
    final reactiveCorrection = -_profile.kp * predictedDisturbance;

    // Push instantaneous reactive sample into the 180 ms delay ring buffer.
    _commandRing[_writeIndex] = reactiveCorrection;
    final delaySteps = (_profile.latencySeconds * _simHz)
        .round()
        .clamp(1, _bufferSize - 1);
    final readIndex = (_writeIndex - delaySteps + _bufferSize) % _bufferSize;
    final delayedReactive = _commandRing[readIndex];
    _writeIndex = (_writeIndex + 1) % _bufferSize;

    // Smooth human motor jitter (low-passed deterministic noise).
    final white = (_rng.nextDouble() * 2.0 - 1.0) * _profile.noiseStdRad;
    final noiseBlend = 1.0 - math.exp(-dt * 10.0);
    _filteredNoise += (white - _filteredNoise) * noiseBlend;

    // Hand off feedforward brace smoothly as real disturbance materializes so
    // feedforward + delayed reactive tracking never double-count and overcorrect.
    var unseenUpcoming = upcomingDisturbanceAngle;
    if (upcomingDisturbanceAngle != 0.0 &&
        trayState.disturbanceAngle.sign == upcomingDisturbanceAngle.sign) {
      final remainingMag =
          (upcomingDisturbanceAngle.abs() - trayState.disturbanceAngle.abs())
              .clamp(0.0, upcomingDisturbanceAngle.abs());
      unseenUpcoming = remainingMag * upcomingDisturbanceAngle.sign;
    }
    final targetFeedforward = -_profile.feedforwardGain * unseenUpcoming;
    final ffTau = targetFeedforward == 0.0 ? 0.10 : 0.24;
    final ffBlend = 1.0 - math.exp(-dt / ffTau);
    _filteredFeedforward += (targetFeedforward - _filteredFeedforward) * ffBlend;

    final command = (delayedReactive + _filteredFeedforward + _filteredNoise)
        .clamp(-HandConfig.maxPlayerAngleRad, HandConfig.maxPlayerAngleRad);
    _lastCommand = command;
    return command;
  }
}
