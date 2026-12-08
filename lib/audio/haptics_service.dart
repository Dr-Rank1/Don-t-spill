import 'dart:async';

import 'package:flutter/services.dart';
import 'package:vibration/vibration.dart';

/// Platform abstraction over `vibration` + `HapticFeedback` fallback for testability.
abstract class HapticsBackend {
  Future<bool> hasVibrator();
  Future<bool> hasAmplitudeControl();
  Future<void> vibrateDuration({required int durationMs, int amplitude = -1});
  Future<void> vibratePattern({
    required List<int> pattern,
    required List<int> intensities,
  });
  Future<void> cancel();
  Future<void> fallbackLight();
  Future<void> fallbackMedium();
  Future<void> fallbackHeavy();
  Future<void> fallbackSelection();
}

/// Real device implementation using `package:vibration` with `HapticFeedback` fallback.
class DeviceHapticsBackend implements HapticsBackend {
  @override
  Future<bool> hasVibrator() async {
    try {
      return await Vibration.hasVibrator();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> hasAmplitudeControl() async {
    try {
      return await Vibration.hasAmplitudeControl();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> vibrateDuration({
    required int durationMs,
    int amplitude = -1,
  }) async {
    try {
      await Vibration.vibrate(duration: durationMs, amplitude: amplitude);
    } catch (_) {
      await HapticFeedback.selectionClick();
    }
  }

  @override
  Future<void> vibratePattern({
    required List<int> pattern,
    required List<int> intensities,
  }) async {
    try {
      await Vibration.vibrate(pattern: pattern, intensities: intensities);
    } catch (_) {
      await HapticFeedback.mediumImpact();
    }
  }

  @override
  Future<void> cancel() async {
    try {
      await Vibration.cancel();
    } catch (_) {
      // Ignore platforms without cancel support (e.g. web/tests).
    }
  }

  @override
  Future<void> fallbackLight() async {
    try {
      await HapticFeedback.lightImpact();
    } catch (_) {}
  }

  @override
  Future<void> fallbackMedium() async {
    try {
      await HapticFeedback.mediumImpact();
    } catch (_) {}
  }

  @override
  Future<void> fallbackHeavy() async {
    try {
      await HapticFeedback.heavyImpact();
    } catch (_) {}
  }

  @override
  Future<void> fallbackSelection() async {
    try {
      await HapticFeedback.selectionClick();
    } catch (_) {}
  }
}

/// Tactile feedback driver delivering slosh-scaled continuous rumble,
/// `nearRimRatio > 0.9` pulsing danger ticks, sharp spill pulses, delivery
/// flourishes, and user-toggleable footstep ticks with zero per-frame allocations.
class HapticsService {
  /// Creates a haptics service using [DeviceHapticsBackend] by default.
  HapticsService({HapticsBackend? backend})
    : _backend = backend ?? DeviceHapticsBackend();

  final HapticsBackend _backend;

  static const List<int> _successPattern = <int>[0, 28, 48, 36, 48, 64];
  static const List<int> _successIntensities = <int>[0, 140, 0, 195, 0, 255];

  bool _initialized = false;
  bool _hasVibrator = false;
  bool _hasAmplitudeControl = false;

  bool _hapticsEnabled = true;
  bool _sloshEnabled = true;
  bool _footstepsEnabled = true;

  double _sloshPulseCooldown = 0.0;
  double _dangerTickCooldown = 0.0;
  double _spillCooldown = 0.0;

  /// Whether initialization finished and cached capabilities.
  bool get isInitialized => _initialized;

  /// Whether hardware vibrator exists (cached at [init]).
  bool get hasVibrator => _hasVibrator;

  /// Whether hardware amplitude control (`1..255`) exists (cached at [init]).
  bool get hasAmplitudeControl => _hasAmplitudeControl;

  /// Probes vibrator & amplitude control once on startup.
  Future<void> init() async {
    if (_initialized) {
      return;
    }
    _hasVibrator = await _backend.hasVibrator();
    _hasAmplitudeControl = _hasVibrator ? await _backend.hasAmplitudeControl() : false;
    _initialized = true;
  }

  /// Syncs toggles from [PlayerSettings] cleanly.
  void updateSettings({
    required bool hapticsEnabled,
    required bool sloshHapticsEnabled,
    required bool footstepHapticsEnabled,
  }) {
    final turnedOff = _hapticsEnabled && !hapticsEnabled;
    _hapticsEnabled = hapticsEnabled;
    _sloshEnabled = sloshHapticsEnabled;
    _footstepsEnabled = footstepHapticsEnabled;
    if (turnedOff || !hapticsEnabled) {
      cancelAll();
    }
  }

  /// Advances slosh continuous rumble and `nearRimRatio > 0.9` danger ticks
  /// with zero allocations per frame.
  void updateFromSim({
    required double dt,
    required double sloshEnergy,
    required double nearRimRatio,
    required bool isActiveGameplay,
  }) {
    if (!isActiveGameplay || !_hapticsEnabled) {
      return;
    }
    if (_sloshPulseCooldown > 0.0) {
      _sloshPulseCooldown -= dt;
    }
    if (_dangerTickCooldown > 0.0) {
      _dangerTickCooldown -= dt;
    }
    if (_spillCooldown > 0.0) {
      _spillCooldown -= dt;
    }

    if (!_sloshEnabled) {
      return;
    }

    // 1. Pulsing danger tick when liquid exceeds 90% of rim height.
    if (nearRimRatio > 0.90 && _dangerTickCooldown <= 0.0) {
      _dangerTickCooldown = 0.185;
      if (_hasVibrator) {
        final amp = _hasAmplitudeControl ? 210 : -1;
        unawaited(_backend.vibrateDuration(durationMs: 26, amplitude: amp));
      } else {
        unawaited(_backend.fallbackMedium());
      }
      return;
    }

    // 2. Continuous low-intensity slosh vibration scaled by sloshEnergy.
    if (sloshEnergy > 0.14 && _sloshPulseCooldown <= 0.0) {
      _sloshPulseCooldown = 0.115;
      if (_hasVibrator) {
        if (_hasAmplitudeControl) {
          final norm = ((sloshEnergy - 0.14) / 0.86).clamp(0.0, 1.0);
          final amp = (18 + norm * 96).round().clamp(1, 255);
          unawaited(_backend.vibrateDuration(durationMs: 95, amplitude: amp));
        } else if (sloshEnergy > 0.42) {
          unawaited(_backend.vibrateDuration(durationMs: 18));
        }
      } else if (sloshEnergy > 0.50) {
        unawaited(_backend.fallbackSelection());
      }
    }
  }

  /// Crisp sharp pulse fired right as a spill event begins.
  void onSpillStart() {
    if (!_hapticsEnabled || _spillCooldown > 0.0) {
      return;
    }
    _spillCooldown = 0.16;
    if (_hasVibrator) {
      unawaited(
        _backend.vibrateDuration(
          durationMs: 48,
          amplitude: _hasAmplitudeControl ? 240 : -1,
        ),
      );
    } else {
      unawaited(_backend.fallbackHeavy());
    }
  }

  /// Subtle footstep tick gated by [footstepHapticsEnabled].
  void onFootstep() {
    if (!_hapticsEnabled || !_footstepsEnabled) {
      return;
    }
    if (_hasVibrator) {
      unawaited(
        _backend.vibrateDuration(
          durationMs: 14,
          amplitude: _hasAmplitudeControl ? 46 : -1,
        ),
      );
    } else {
      unawaited(_backend.fallbackLight());
    }
  }

  /// Celebratory haptic flourish upon delivery.
  void onDeliverySuccess() {
    if (!_hapticsEnabled) {
      return;
    }
    if (_hasVibrator) {
      unawaited(
        _backend.vibratePattern(
          pattern: _successPattern,
          intensities: _hasAmplitudeControl ? _successIntensities : const <int>[],
        ),
      );
    } else {
      unawaited(_backend.fallbackMedium());
    }
  }

  /// Stops any active ongoing motor vibration immediately.
  void cancelAll() {
    unawaited(_backend.cancel());
  }
}
