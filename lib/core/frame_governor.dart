/// Rolling p95 frame-timing governor dynamically downgrading [QualityTier]
/// (`high -> medium -> low`) with hysteresis when build+raster work exceeds
/// `12 ms` continuously for `3 s`. Never upgrades mid-level; honors Settings overrides.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FramePhase;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'config.dart';
import 'memory_info_stub.dart'
    if (dart.library.io) 'memory_info_io.dart';

/// Live runtime telemetry & adaptive quality governor driven by
/// `SchedulerBinding.instance.addTimingsCallback`.
class FrameGovernor extends ChangeNotifier {
  /// Creates a frame governor starting at [initialTier].
  FrameGovernor({
    QualityTier? initialTier,
    bool manualOverride = false,
  }) : _activeTier = initialTier ?? RenderQualityConfig.defaultQualityTier,
       _ceilingTier = initialTier ?? RenderQualityConfig.defaultQualityTier,
       // ignore: prefer_initializing_formals
       _manualOverride = manualOverride;

  final Float64List _workSamplesMs = Float64List(
    FrameGovernorConfig.rollingSampleCapacity,
  );
  final Float64List _sortScratchMs = Float64List(
    FrameGovernorConfig.rollingSampleCapacity,
  );

  int _sampleWriteIdx = 0;
  int _sampleCount = 0;
  double _workSumMs = 0.0;

  double _lastFrameWorkMs = 0.0;
  double _avgFrameWorkMs = 0.0;
  double _p95FrameWorkMs = 0.0;
  double _estimatedFps = 60.0;
  double? _lastRssMb;

  double _exceededSeconds = 0.0;
  double _recoveredSeconds = 0.0;
  double _cooldownSeconds = 0.0;
  bool _inActiveLevel = false;
  bool _upgradedDisabledInLevel = false;

  QualityTier _activeTier;
  QualityTier _ceilingTier;
  bool _manualOverride;

  int _liveParticles = 0;
  int _particleCap = RenderQualityConfig.maxParticlesHigh;

  bool _attached = false;
  bool _notifyScheduled = false;
  bool _disposed = false;
  int _fpsWindowFrames = 0;
  int _lastVsyncTimestampUs = 0;

  /// Active governing [QualityTier] consumed by gameplay & stage viewports.
  QualityTier get activeTier => _activeTier;

  /// Highest permitted tier when Settings restores or upgrades between levels.
  QualityTier get ceilingTier => _ceilingTier;

  /// When `true`, Settings explicitly pins [_activeTier] and disables drops.
  bool get manualOverride => _manualOverride;

  /// Whether a playable level run is currently locked against mid-level upgrades.
  bool get inActiveLevel => _inActiveLevel;

  /// Most recent recorded frame work time (`build + raster`) in ms.
  double get lastFrameWorkMs => _lastFrameWorkMs;

  /// Rolling mean frame work time in ms.
  double get avgFrameWorkMs => _avgFrameWorkMs;

  /// Rolling 95th-percentile frame work time in ms.
  double get p95FrameWorkMs => _p95FrameWorkMs;

  /// Current smoothed frame rate (frames/sec).
  double get estimatedFps => _estimatedFps;

  /// Current active particle count reported by the running stage/runner.
  int get liveParticles => _liveParticles;

  /// Particle pool ceiling for the active [QualityTier].
  int get particleCap => _particleCap;

  /// Latest sampled process RSS memory (MiB) when supported, or `null` on Web.
  double? get currentRssMb => _lastRssMb;

  /// Rolling sample count currently populated in the circular buffer.
  int get sampleCount => _sampleCount;

  /// Continuous time (s) currently accumulated above the `12 ms` p95 threshold.
  double get exceededSeconds => _exceededSeconds;

  /// Registers [SchedulerBinding.instance.addTimingsCallback] cleanly.
  void attach() {
    if (_attached || _disposed) {
      return;
    }
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    _attached = true;
    _lastRssMb = readCurrentRssMb();
  }

  /// Unregisters the frame timings callback cleanly.
  void detach() {
    if (!_attached) {
      return;
    }
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _attached = false;
  }

  /// Marks the start of a playable level run, resetting mid-level upgrade locks.
  void onLevelStart() {
    _inActiveLevel = true;
    _upgradedDisabledInLevel = false;
    _exceededSeconds = 0.0;
  }

  /// Marks exit/completion of a playable level; may perform between-level recovery
  /// upgrade ONLY if hysteresis recovery held continuously and [!manualOverride].
  void onLevelEnd() {
    _inActiveLevel = false;
    _upgradedDisabledInLevel = false;
    _maybeUpgradeBetweenLevels();
  }

  /// Applies user Settings configuration cleanly, immediately honoring manual override.
  void applySettings({
    required QualityTier tier,
    required bool manualOverride,
  }) {
    final prevTier = _activeTier;
    final prevManual = _manualOverride;
    _ceilingTier = tier;
    _manualOverride = manualOverride;
    _particleCap = RenderQualityConfig.maxParticlesForTier(_activeTier);

    if (manualOverride) {
      _activeTier = tier;
      _exceededSeconds = 0.0;
      _recoveredSeconds = 0.0;
      _cooldownSeconds = 0.0;
    } else if (!_inActiveLevel || tier.index > _activeTier.index) {
      // Allow lowering anytime; never upgrade mid-level automatically.
      _activeTier = tier;
      _exceededSeconds = 0.0;
    }

    _particleCap = RenderQualityConfig.maxParticlesForTier(_activeTier);
    if (_activeTier != prevTier || _manualOverride != prevManual) {
      _scheduleNotify();
    }
  }

  /// Updates live particle count metrics for the optional PERF_OVERLAY HUD.
  void updateParticleMetrics({
    required int liveCount,
    required int cap,
  }) {
    if (_liveParticles == liveCount && _particleCap == cap) {
      return;
    }
    _liveParticles = liveCount;
    _particleCap = cap;
    _scheduleNotify();
  }

  void _onTimings(List<FrameTiming> timings) {
    if (_disposed || timings.isEmpty) {
      return;
    }
    for (var i = 0; i < timings.length; i++) {
      final t = timings[i];
      final workMs =
          (t.buildDuration + t.rasterDuration).inMicroseconds / 1000.0;
      final vsyncStartUs = t.timestampInMicroseconds(
        FramePhase.vsyncStart,
      );
      var frameDtSec = 1.0 / 60.0;
      if (_lastVsyncTimestampUs > 0 && vsyncStartUs > _lastVsyncTimestampUs) {
        final rawSec = (vsyncStartUs - _lastVsyncTimestampUs) / 1000000.0;
        if (rawSec > 0.002 && rawSec <= 0.25) {
          frameDtSec = rawSec;
        }
      }
      _lastVsyncTimestampUs = vsyncStartUs;
      _ingestWorkSample(workMs: workMs, frameDtSeconds: frameDtSec);
    }

    _fpsWindowFrames += timings.length;
    if (_fpsWindowFrames >= 12) {
      _fpsWindowFrames = 0;
      _lastRssMb = readCurrentRssMb();
    }
    _scheduleNotify();
  }

  /// Feeds synthetic timing samples deterministically in unit tests.
  @visibleForTesting
  void recordSampleForTest({
    required double workMs,
    double frameDtSeconds = 1.0 / 60.0,
  }) {
    _ingestWorkSample(workMs: workMs, frameDtSeconds: frameDtSeconds);
    _scheduleNotify();
  }

  void _ingestWorkSample({
    required double workMs,
    required double frameDtSeconds,
  }) {
    if (!workMs.isFinite || workMs < 0.0) {
      return;
    }
    final safeDt = frameDtSeconds.clamp(0.002, 0.25);
    final instantFps = (1.0 / safeDt).clamp(1.0, 240.0);
    _estimatedFps = _estimatedFps * 0.85 + instantFps * 0.15;
    _lastFrameWorkMs = workMs;

    // Update fixed ring buffer without allocating.
    const cap = FrameGovernorConfig.rollingSampleCapacity;
    if (_sampleCount == cap) {
      _workSumMs -= _workSamplesMs[_sampleWriteIdx];
    } else {
      _sampleCount++;
    }
    _workSamplesMs[_sampleWriteIdx] = workMs;
    _workSumMs += workMs;
    _sampleWriteIdx = (_sampleWriteIdx + 1) % cap;

    _avgFrameWorkMs = _workSumMs / _sampleCount;
    _p95FrameWorkMs = _computeP95();

    if (_cooldownSeconds > 0.0) {
      _cooldownSeconds = math.max(0.0, _cooldownSeconds - safeDt);
    }

    if (_manualOverride || _sampleCount < FrameGovernorConfig.minSamplesForEvaluation) {
      return;
    }
    if (_cooldownSeconds > 0.0) {
      // Wait for hysteresis cooldown after a transition before counting again.
      return;
    }

    // Track continuous exceedance and hysteresis recovery.
    if (_p95FrameWorkMs > FrameGovernorConfig.targetWorkBudgetMs) {
      _exceededSeconds += safeDt;
      _recoveredSeconds = 0.0;
      if (_exceededSeconds >= FrameGovernorConfig.exceedHoldSeconds) {
        _dropOneTier();
      }
    } else if (_p95FrameWorkMs <= FrameGovernorConfig.hysteresisRecoverMs) {
      _recoveredSeconds += safeDt;
      if (_recoveredSeconds >= 1.0) {
        _exceededSeconds = math.max(0.0, _exceededSeconds - safeDt * 1.5);
      }
      _maybeUpgradeBetweenLevels();
    } else {
      // Marginal band (9.5..12.0 ms): slow decay prevents rapid threshold chatter.
      _recoveredSeconds = 0.0;
      _exceededSeconds = math.max(0.0, _exceededSeconds - safeDt * 0.25);
    }
  }

  double _computeP95() {
    if (_sampleCount <= 0) {
      return 0.0;
    }
    final n = _sampleCount;
    for (var i = 0; i < n; i++) {
      _sortScratchMs[i] = _workSamplesMs[i];
    }
    // Insertion sort on <= 180 already-mostly-ordered values: zero allocations.
    for (var i = 1; i < n; i++) {
      final key = _sortScratchMs[i];
      var j = i - 1;
      while (j >= 0 && _sortScratchMs[j] > key) {
        _sortScratchMs[j + 1] = _sortScratchMs[j];
        j--;
      }
      _sortScratchMs[j + 1] = key;
    }
    final idx = ((n - 1) * 0.95).ceil().clamp(0, n - 1);
    return _sortScratchMs[idx];
  }

  void _dropOneTier() {
    final next = switch (_activeTier) {
      QualityTier.high => QualityTier.medium,
      QualityTier.medium => QualityTier.low,
      QualityTier.low => QualityTier.low,
    };
    if (next == _activeTier) {
      _exceededSeconds = 0.0;
      return;
    }
    _activeTier = next;
    _particleCap = RenderQualityConfig.maxParticlesForTier(_activeTier);
    // Clear pre-drop samples recorded under the heavier tier so the newly
    // lowered tier is evaluated cleanly on its own frame times.
    _sampleWriteIdx = 0;
    _sampleCount = 0;
    _workSumMs = 0.0;
    _p95FrameWorkMs = 0.0;
    _exceededSeconds = 0.0;
    _recoveredSeconds = 0.0;
    _cooldownSeconds = FrameGovernorConfig.dropCooldownSeconds;
    if (_inActiveLevel) {
      _upgradedDisabledInLevel = true;
    }
  }

  void _maybeUpgradeBetweenLevels() {
    if (_manualOverride || _inActiveLevel || _upgradedDisabledInLevel) {
      return;
    }
    if (_activeTier.index <= _ceilingTier.index) {
      return;
    }
    if (_cooldownSeconds > 0.0 ||
        _recoveredSeconds < FrameGovernorConfig.recoverHoldSeconds ||
        _p95FrameWorkMs > FrameGovernorConfig.hysteresisRecoverMs) {
      return;
    }
    final prev = _activeTier;
    _activeTier = _activeTier == QualityTier.low
        ? QualityTier.medium
        : QualityTier.high;
    if (_activeTier != prev) {
      _particleCap = RenderQualityConfig.maxParticlesForTier(_activeTier);
      _recoveredSeconds = 0.0;
      _cooldownSeconds = FrameGovernorConfig.dropCooldownSeconds;
    }
  }

  /// Resets rolling telemetry samples without clearing user settings.
  void resetSamples() {
    _sampleWriteIdx = 0;
    _sampleCount = 0;
    _workSumMs = 0.0;
    _lastFrameWorkMs = 0.0;
    _avgFrameWorkMs = 0.0;
    _p95FrameWorkMs = 0.0;
    _exceededSeconds = 0.0;
    _recoveredSeconds = 0.0;
    _cooldownSeconds = 0.0;
    _lastVsyncTimestampUs = 0;
    _scheduleNotify();
  }

  void _scheduleNotify() {
    if (_disposed || _notifyScheduled || !hasListeners) {
      return;
    }
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      if (!_disposed && hasListeners) {
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    detach();
    super.dispose();
  }
}
