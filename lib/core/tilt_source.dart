import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart' as sensors_plus;

import 'config.dart';

/// Immutable tilt measurement consumed by the simulation and HUD.
///
/// Coordinate conventions in portrait orientation:
/// - [rollRad]: Positive when the right edge tilts down (tray tilts clockwise).
/// - [pitchRad]: Positive when the top edge tilts upright toward the player;
///   negative when pitched forward/down.
/// - [timestamp]: Monotonic elapsed duration since the source started.
class TiltSample {
  /// Creates a tilt sample with angles in radians and a monotonic [timestamp].
  const TiltSample({
    required this.rollRad,
    required this.pitchRad,
    required this.timestamp,
  });

  /// Zero-tilt resting sample.
  static const TiltSample zero = TiltSample(
    rollRad: 0.0,
    pitchRad: 0.0,
    timestamp: Duration.zero,
  );

  /// Left/right tray balance angle in radians.
  final double rollRad;

  /// Forward/back walking-pace angle in radians.
  final double pitchRad;

  /// Monotonic sample timestamp.
  final Duration timestamp;

  /// Converts [rollRad] to degrees for display.
  double get rollDeg => rollRad * (180.0 / math.pi);

  /// Converts [pitchRad] to degrees for display.
  double get pitchDeg => pitchRad * (180.0 / math.pi);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is TiltSample &&
            rollRad == other.rollRad &&
            pitchRad == other.pitchRad &&
            timestamp == other.timestamp;
  }

  @override
  int get hashCode => Object.hash(rollRad, pitchRad, timestamp);

  @override
  String toString() =>
      'TiltSample(rollRad: ${rollRad.toStringAsFixed(3)}, '
      'pitchRad: ${pitchRad.toStringAsFixed(3)}, timestamp: $timestamp)';
}

/// Abstract provider of continuous device or debug tilt samples.
abstract class TiltSource {
  /// Latest available tilt reading for synchronous reads inside the game loop.
  TiltSample get currentSample;

  /// Broadcast stream of updated tilt samples.
  Stream<TiltSample> get samples;

  /// Whether this source provides manual debug overrides (slider/keyboard).
  bool get isDebug;

  /// Whether an unavailable/denied hardware sensor forced slider fallback.
  bool get isFallbackActive;

  /// Friendly user message when sensor fallback occurred, or `null`.
  String? get fallbackMessage;

  /// Begins listening to underlying sensor or input sources.
  Future<void> start();

  /// Pauses listening while keeping the last known sample.
  Future<void> stop();

  /// Releases subscriptions and stream resources.
  void dispose();
}

/// Factory function signature for creating accelerometer streams (test hook).
typedef AccelerometerStreamFactory =
    Stream<sensors_plus.AccelerometerEvent> Function({Duration samplingPeriod});

/// Accelerometer-backed [TiltSource] with a dt-adaptive low-pass gravity filter
/// and automatic fallback notification when the sensor is missing or denied.
class SensorTiltSource implements TiltSource {
  /// Creates a sensor tilt source using [sensors_plus] by default.
  SensorTiltSource({
    AccelerometerStreamFactory? accelerometerStreamFactory,
    this.samplingPeriod = TiltConfig.sensorSamplingPeriod,
    double lowPassCutoffHz = TiltConfig.lowPassCutoffHz,
    this.startupTimeout = SensorFallbackConfig.sensorStartupTimeout,
    this.onSensorUnavailable,
  }) : _streamFactory =
           accelerometerStreamFactory ?? sensors_plus.accelerometerEventStream,
       _rcSeconds = 1.0 / (2.0 * math.pi * lowPassCutoffHz);

  final AccelerometerStreamFactory _streamFactory;

  /// Target polling interval passed to `sensors_plus`.
  final Duration samplingPeriod;
  final double _rcSeconds;

  /// Maximum wait for the first accelerometer sample before triggering fallback.
  final Duration startupTimeout;

  /// Optional callback invoked once if the accelerometer errors or produces no data.
  final void Function(String reason)? onSensorUnavailable;

  final StreamController<TiltSample> _controller =
      StreamController<TiltSample>.broadcast();
  final Stopwatch _stopwatch = Stopwatch();

  StreamSubscription<sensors_plus.AccelerometerEvent>? _subscription;
  Timer? _startupTimer;
  TiltSample _currentSample = TiltSample.zero;
  final List<void Function(String reason)> _unavailableListeners =
      <void Function(String reason)>[];

  bool _hasFilterState = false;
  bool _hasReceivedSample = false;
  bool _isUnavailable = false;
  String? _unavailableReason;
  double _filteredX = 0.0;
  double _filteredY = 0.0;
  double _filteredZ = 9.81;
  DateTime? _lastEventTimestamp;
  bool _disposed = false;

  @override
  TiltSample get currentSample => _currentSample;

  @override
  Stream<TiltSample> get samples => _controller.stream;

  @override
  bool get isDebug => false;

  @override
  bool get isFallbackActive => _isUnavailable;

  @override
  String? get fallbackMessage => _unavailableReason;

  /// Converts a gravity-including accelerometer vector into `(rollRad, pitchRad)`.
  ///
  /// Uses `atan2(-x, z)` for roll so tilting the right edge down (`x < 0`) yields
  /// positive clockwise roll, and `atan2(y, hypot(x, z))` for upright pitch.
  @visibleForTesting
  static ({double rollRad, double pitchRad}) gravityToRollPitch(
    double ax,
    double ay,
    double az, {
    double fallbackRollRad = 0.0,
  }) {
    final lateralHypot = math.sqrt(ax * ax + az * az);
    final rawRoll = lateralHypot >= TiltConfig.gravityEpsilon
        ? math.atan2(-ax, az)
        : fallbackRollRad;
    final rawPitch = math.atan2(ay, lateralHypot);

    return (
      rollRad: rawRoll.clamp(
        -TiltConfig.maxSensorRollRad,
        TiltConfig.maxSensorRollRad,
      ),
      pitchRad: rawPitch.clamp(
        -TiltConfig.maxSensorPitchRad,
        TiltConfig.maxSensorPitchRad,
      ),
    );
  }

  @override
  Future<void> start() async {
    if (_disposed || _subscription != null || _isUnavailable) {
      return;
    }
    _stopwatch.start();
    _startupTimer?.cancel();
    _startupTimer = Timer(startupTimeout, () {
      if (!_disposed && !_hasReceivedSample) {
        _markUnavailable(
          'Accelerometer unavailable or permission denied — using on-screen tilt slider.',
        );
      }
    });

    runZonedGuarded(
      () {
        _subscription = _streamFactory(samplingPeriod: samplingPeriod).listen(
          _onAccelerometerEvent,
          onError: (Object error) {
            _markUnavailable(
              'Accelerometer unavailable or permission denied — using on-screen tilt slider.',
            );
          },
          onDone: () {
            if (!_disposed && !_hasReceivedSample) {
              _markUnavailable(
                'Accelerometer stream closed — using on-screen tilt slider.',
              );
            }
          },
          cancelOnError: true,
        );
      },
      (Object error, StackTrace stack) {
        _markUnavailable(
          'Accelerometer missing on this device — using on-screen tilt slider.',
        );
      },
    );
  }

  /// Registers a listener invoked if this sensor becomes unavailable.
  void addUnavailableListener(void Function(String reason) listener) {
    if (!_disposed) {
      _unavailableListeners.add(listener);
    }
  }

  /// Removes a previously registered unavailable listener.
  void removeUnavailableListener(void Function(String reason) listener) {
    _unavailableListeners.remove(listener);
  }

  void _markUnavailable(String reason) {
    if (_disposed || _isUnavailable) {
      return;
    }
    _isUnavailable = true;
    _unavailableReason = reason;
    _startupTimer?.cancel();
    _startupTimer = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    onSensorUnavailable?.call(reason);
    for (final listener in List<void Function(String)>.of(
      _unavailableListeners,
    )) {
      listener(reason);
    }
  }

  void _onAccelerometerEvent(sensors_plus.AccelerometerEvent event) {
    if (_disposed) {
      return;
    }
    if (!event.x.isFinite || !event.y.isFinite || !event.z.isFinite) {
      return;
    }
    if (!_hasReceivedSample) {
      _hasReceivedSample = true;
      _startupTimer?.cancel();
      _startupTimer = null;
    }

    if (!_hasFilterState) {
      _filteredX = event.x;
      _filteredY = event.y;
      _filteredZ = event.z;
      _hasFilterState = true;
    } else {
      final dtSeconds = _computeEventDtSeconds(event.timestamp);
      final alpha = dtSeconds / (_rcSeconds + dtSeconds);
      _filteredX += alpha * (event.x - _filteredX);
      _filteredY += alpha * (event.y - _filteredY);
      _filteredZ += alpha * (event.z - _filteredZ);
    }
    _lastEventTimestamp = event.timestamp;

    final angles = gravityToRollPitch(
      _filteredX,
      _filteredY,
      _filteredZ,
      fallbackRollRad: _currentSample.rollRad,
    );

    _currentSample = TiltSample(
      rollRad: angles.rollRad,
      pitchRad: angles.pitchRad,
      timestamp: _stopwatch.elapsed,
    );
    if (!_controller.isClosed) {
      _controller.add(_currentSample);
    }
  }

  double _computeEventDtSeconds(DateTime eventTimestamp) {
    final prev = _lastEventTimestamp;
    if (prev == null) {
      return samplingPeriod.inMicroseconds / Duration.microsecondsPerSecond;
    }
    final deltaUs = eventTimestamp.difference(prev).inMicroseconds;
    if (deltaUs <= 0) {
      return samplingPeriod.inMicroseconds / Duration.microsecondsPerSecond;
    }
    final dt = deltaUs / Duration.microsecondsPerSecond;
    return dt.clamp(0.001, 0.25);
  }

  @override
  Future<void> stop() async {
    _startupTimer?.cancel();
    _startupTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    _stopwatch.stop();
  }

  @override
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _startupTimer?.cancel();
    _startupTimer = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    _unavailableListeners.clear();
    _stopwatch.stop();
    unawaited(_controller.close());
  }
}

/// Keyboard and slider-driven [TiltSource] for Chrome, desktop, and tests.
///
/// Key mapping:
/// - `A` / `ArrowLeft`: tilt roll left (negative)
/// - `D` / `ArrowRight`: tilt roll right (positive)
/// - `W` / `ArrowUp`: tilt pitch forward/up (positive)
/// - `S` / `ArrowDown`: tilt pitch back/down (negative)
/// - `R`: center roll and pitch to `0.0`
class DebugTiltSource implements TiltSource {
  /// Creates a debug tilt source, optionally enabling spring return.
  DebugTiltSource({this.springReturn = false});

  final StreamController<TiltSample> _controller =
      StreamController<TiltSample>.broadcast();
  final Stopwatch _stopwatch = Stopwatch();
  final Set<LogicalKeyboardKey> _pressedKeys = <LogicalKeyboardKey>{};

  TiltSample _currentSample = TiltSample.zero;
  double _rollRad = 0.0;
  double _pitchRad = 0.0;

  /// Whether released keyboard/slider inputs automatically spring back to zero.
  bool springReturn;

  bool _active = false;
  bool _disposed = false;

  @override
  TiltSample get currentSample => _currentSample;

  @override
  Stream<TiltSample> get samples => _controller.stream;

  @override
  bool get isDebug => true;

  @override
  bool get isFallbackActive => false;

  @override
  String? get fallbackMessage => null;

  @override
  Future<void> start() async {
    if (_disposed) {
      return;
    }
    _active = true;
    _stopwatch.start();
  }

  @override
  Future<void> stop() async {
    _active = false;
    _pressedKeys.clear();
    _stopwatch.stop();
  }

  /// Directly sets roll in radians (e.g., from an on-screen drag slider).
  void setRoll(double rollRad) {
    setTilt(rollRad: rollRad);
  }

  /// Directly sets pitch in radians (e.g., from an on-screen drag slider).
  void setPitch(double pitchRad) {
    setTilt(pitchRad: pitchRad);
  }

  /// Directly sets roll and/or pitch in radians, clamped to debug bounds.
  void setTilt({double? rollRad, double? pitchRad}) {
    if (_disposed) {
      return;
    }
    final nextRoll = (rollRad ?? _rollRad).clamp(
      -TiltConfig.maxDebugRollRad,
      TiltConfig.maxDebugRollRad,
    );
    final nextPitch = (pitchRad ?? _pitchRad).clamp(
      -TiltConfig.maxDebugPitchRad,
      TiltConfig.maxDebugPitchRad,
    );
    _commitSample(nextRoll, nextPitch);
  }

  /// Resets both roll and pitch to zero.
  void reset() {
    if (_disposed) {
      return;
    }
    _commitSample(0.0, 0.0);
  }

  /// Updates keyboard held state from a Flutter [KeyEvent].
  ///
  /// Returns `true` if the key is mapped to a debug tilt control.
  bool handleKeyEvent(KeyEvent event) {
    if (_disposed) {
      return false;
    }
    final key = event.logicalKey;
    if (!_isMappedKey(key)) {
      return false;
    }

    if (event is KeyDownEvent) {
      if (key == LogicalKeyboardKey.keyR) {
        reset();
        return true;
      }
      _pressedKeys.add(key);
    } else if (event is KeyUpEvent) {
      _pressedKeys.remove(key);
    }
    return true;
  }

  /// Explicitly sets a mapped key as pressed or released (useful in tests).
  void setKeyPressed(LogicalKeyboardKey key, bool pressed) {
    if (_disposed || !_isMappedKey(key)) {
      return;
    }
    if (pressed) {
      if (key == LogicalKeyboardKey.keyR) {
        reset();
        return;
      }
      _pressedKeys.add(key);
    } else {
      _pressedKeys.remove(key);
    }
  }

  /// Integrates active keyboard velocity (and optional spring return) over [dtSeconds].
  void step(double dtSeconds) {
    if (_disposed || !_active || dtSeconds <= 0.0) {
      return;
    }

    final rollDir = _rollDirection();
    final pitchDir = _pitchDirection();

    var nextRoll = _rollRad;
    var nextPitch = _pitchRad;

    if (rollDir != 0) {
      nextRoll += rollDir * TiltConfig.debugKeyboardRateRadPerSec * dtSeconds;
    } else if (springReturn && nextRoll.abs() > 0.0) {
      nextRoll *= math.exp(-TiltConfig.debugSpringReturnRate * dtSeconds);
      if (nextRoll.abs() < 0.001) {
        nextRoll = 0.0;
      }
    }

    if (pitchDir != 0) {
      nextPitch += pitchDir * TiltConfig.debugKeyboardRateRadPerSec * dtSeconds;
    } else if (springReturn && nextPitch.abs() > 0.0) {
      nextPitch *= math.exp(-TiltConfig.debugSpringReturnRate * dtSeconds);
      if (nextPitch.abs() < 0.001) {
        nextPitch = 0.0;
      }
    }

    final clampedRoll = nextRoll.clamp(
      -TiltConfig.maxDebugRollRad,
      TiltConfig.maxDebugRollRad,
    );
    final clampedPitch = nextPitch.clamp(
      -TiltConfig.maxDebugPitchRad,
      TiltConfig.maxDebugPitchRad,
    );

    if (clampedRoll != _rollRad || clampedPitch != _pitchRad) {
      _commitSample(clampedRoll, clampedPitch);
    }
  }

  int _rollDirection() {
    var dir = 0;
    if (_pressedKeys.contains(LogicalKeyboardKey.keyA) ||
        _pressedKeys.contains(LogicalKeyboardKey.arrowLeft)) {
      dir -= 1;
    }
    if (_pressedKeys.contains(LogicalKeyboardKey.keyD) ||
        _pressedKeys.contains(LogicalKeyboardKey.arrowRight)) {
      dir += 1;
    }
    return dir;
  }

  int _pitchDirection() {
    var dir = 0;
    if (_pressedKeys.contains(LogicalKeyboardKey.keyW) ||
        _pressedKeys.contains(LogicalKeyboardKey.arrowUp)) {
      dir += 1;
    }
    if (_pressedKeys.contains(LogicalKeyboardKey.keyS) ||
        _pressedKeys.contains(LogicalKeyboardKey.arrowDown)) {
      dir -= 1;
    }
    return dir;
  }

  static bool _isMappedKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.keyA ||
        key == LogicalKeyboardKey.keyD ||
        key == LogicalKeyboardKey.keyW ||
        key == LogicalKeyboardKey.keyS ||
        key == LogicalKeyboardKey.keyR ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown;
  }

  void _commitSample(double rollRad, double pitchRad) {
    _rollRad = rollRad;
    _pitchRad = pitchRad;
    _currentSample = TiltSample(
      rollRad: rollRad,
      pitchRad: pitchRad,
      timestamp: _stopwatch.elapsed,
    );
    if (!_controller.isClosed) {
      _controller.add(_currentSample);
    }
  }

  @override
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _active = false;
    _pressedKeys.clear();
    _stopwatch.stop();
    unawaited(_controller.close());
  }
}

/// Wraps [SensorTiltSource] and seamlessly falls back to [DebugTiltSource]
/// on-screen slider + keyboard controls if the accelerometer is missing or denied.
class ResilientTiltSource implements TiltSource {
  /// Creates a resilient tilt source with optional injected sub-sources for tests.
  ResilientTiltSource({
    SensorTiltSource? sensorSource,
    DebugTiltSource? fallbackSource,
    this.onFallbackActivated,
  }) : _fallbackSource = fallbackSource ?? DebugTiltSource() {
    _sensorSource =
        sensorSource ??
        SensorTiltSource(onSensorUnavailable: _activateFallback);
    _sensorSource.addUnavailableListener(_activateFallback);
  }

  late final SensorTiltSource _sensorSource;
  final DebugTiltSource _fallbackSource;

  /// Optional callback invoked when switching from missing/denied sensor to slider.
  final void Function(String reason)? onFallbackActivated;

  final StreamController<TiltSample> _controller =
      StreamController<TiltSample>.broadcast();
  StreamSubscription<TiltSample>? _sensorSub;
  StreamSubscription<TiltSample>? _fallbackSub;
  bool _usingFallback = false;
  String? _fallbackMessage;
  bool _disposed = false;

  /// Exposed fallback [DebugTiltSource] when fallback slider mode is active.
  DebugTiltSource? get debugDelegate => _usingFallback ? _fallbackSource : null;

  @override
  TiltSample get currentSample => _usingFallback
      ? _fallbackSource.currentSample
      : _sensorSource.currentSample;

  @override
  Stream<TiltSample> get samples => _controller.stream;

  @override
  bool get isDebug => _usingFallback;

  @override
  bool get isFallbackActive => _usingFallback;

  @override
  String? get fallbackMessage => _fallbackMessage;

  @override
  Future<void> start() async {
    if (_disposed) {
      return;
    }
    if (_usingFallback) {
      await _fallbackSource.start();
      return;
    }
    _sensorSub ??= _sensorSource.samples.listen((sample) {
      if (!_usingFallback && !_controller.isClosed) {
        _controller.add(sample);
      }
    });
    await _sensorSource.start();
    if (_sensorSource.isFallbackActive) {
      _activateFallback(
        _sensorSource.fallbackMessage ??
            'Accelerometer unavailable — using on-screen tilt slider.',
      );
    }
  }

  void _activateFallback(String reason) {
    if (_disposed || _usingFallback) {
      return;
    }
    _usingFallback = true;
    _fallbackMessage = reason;
    unawaited(_sensorSource.stop());
    _fallbackSub ??= _fallbackSource.samples.listen((sample) {
      if (_usingFallback && !_controller.isClosed) {
        _controller.add(sample);
      }
    });
    unawaited(_fallbackSource.start());
    if (!_controller.isClosed) {
      _controller.add(_fallbackSource.currentSample);
    }
    onFallbackActivated?.call(reason);
  }

  @override
  Future<void> stop() async {
    await _sensorSource.stop();
    await _fallbackSource.stop();
  }

  @override
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _sensorSource.removeUnavailableListener(_activateFallback);
    unawaited(_sensorSub?.cancel());
    unawaited(_fallbackSub?.cancel());
    _sensorSource.dispose();
    _fallbackSource.dispose();
    unawaited(_controller.close());
  }
}

/// Selects the appropriate [TiltSource] for the current runtime platform.
///
/// Selects [DebugTiltSource] when `--dart-define=TILT=debug` is set or when
/// running on web or desktop; otherwise selects [ResilientTiltSource].
TiltSource createTiltSource({
  String? modeOverride,
  bool? forceDebugPlatform,
  void Function(String reason)? onFallbackActivated,
}) {
  final mode = (modeOverride ?? AppConfig.tiltModeOverride).toLowerCase();
  if (mode == 'debug') {
    return DebugTiltSource();
  }
  if (mode == 'sensor') {
    return SensorTiltSource(onSensorUnavailable: onFallbackActivated);
  }

  final isDesktopOrWeb =
      forceDebugPlatform ??
      (kIsWeb ||
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);
  return isDesktopOrWeb
      ? DebugTiltSource()
      : ResilientTiltSource(onFallbackActivated: onFallbackActivated);
}
