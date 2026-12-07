import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'config.dart';

/// Fixed-timestep simulation callback receiving `fixedDt` in seconds.
typedef SimStepCallback = void Function(double fixedDt);

/// Per-frame render callback receiving interpolation factor `alpha` in `[0, 1]`
/// and scaled visual frame delta `scaledFrameDt` in seconds.
typedef RenderCallback = void Function(double alpha, double scaledFrameDt);

/// Ticker creation hook for testing [GameLoop] without binding a widget tree.
typedef TickerFactory = Ticker Function(TickerCallback onTick);

/// [Ticker]-driven fixed-timestep loop running simulation at 120 Hz.
///
/// Accumulates scaled frame deltas, executes up to [maxSubsteps] fixed steps
/// per visual frame, computes the render interpolation factor `alpha`, and
/// supports pausing and dynamic time-scaling (such as slow-motion effects).
class GameLoop {
  /// Creates a pausable, time-scalable fixed-timestep loop.
  GameLoop({
    required this.onSimStep,
    required this.onRender,
    this.fixedDt = GameLoopConfig.fixedDtSeconds,
    this.maxSubsteps = GameLoopConfig.maxSubstepsPerFrame,
    this.maxFrameDt = GameLoopConfig.maxFrameDtSeconds,
    double initialTimeScale = GameLoopConfig.defaultTimeScale,
    TickerFactory? tickerFactory,
  }) : assert(fixedDt > 0.0, 'fixedDt must be positive'),
       assert(maxSubsteps >= 1, 'maxSubsteps must be at least 1'),
       assert(maxFrameDt > 0.0, 'maxFrameDt must be positive'),
       _timeScale = initialTimeScale.clamp(
         GameLoopConfig.minTimeScale,
         GameLoopConfig.maxTimeScale,
       ),
       _tickerFactory = tickerFactory ?? Ticker.new;

  /// Fixed-step simulation callback.
  final SimStepCallback onSimStep;

  /// Render callback called once per unpaused frame with interpolation `alpha`.
  final RenderCallback onRender;

  /// Fixed simulation step size in seconds (defaults to `1 / 120`).
  final double fixedDt;

  /// Maximum simulation steps executed in a single frame (defaults to `4`).
  final int maxSubsteps;

  /// Maximum raw frame delta in seconds before clamping (spiral-of-death guard).
  final double maxFrameDt;

  final TickerFactory _tickerFactory;

  Ticker? _ticker;
  Duration? _lastElapsed;
  double _accumulator = 0.0;
  double _timeScale;
  double _currentAlpha = 0.0;
  bool _isRunning = false;
  bool _isPaused = false;
  bool _disposed = false;
  int _totalSimSteps = 0;
  int _lastFrameSubsteps = 0;

  /// Whether the loop has been started and not stopped or disposed.
  bool get isRunning => _isRunning;

  /// Whether simulation stepping is currently paused.
  bool get isPaused => _isPaused;

  /// Playback speed multiplier (`1.0` = real-time, `< 1.0` = slow-mo).
  double get timeScale => _timeScale;

  set timeScale(double value) {
    if (!value.isFinite) {
      return;
    }
    _timeScale = value.clamp(
      GameLoopConfig.minTimeScale,
      GameLoopConfig.maxTimeScale,
    );
  }

  /// Total fixed-dt simulation steps executed since [start].
  int get totalSimSteps => _totalSimSteps;

  /// Number of simulation substeps executed on the most recent frame.
  int get lastFrameSubsteps => _lastFrameSubsteps;

  /// Latest render interpolation factor in `[0, 1]`.
  double get currentAlpha => _currentAlpha;

  /// Starts the ticker loop from a clean timing baseline.
  void start() {
    if (_disposed || _isRunning) {
      return;
    }
    _isRunning = true;
    _isPaused = false;
    _lastElapsed = null;
    _accumulator = 0.0;
    _currentAlpha = 0.0;
    _lastFrameSubsteps = 0;

    final ticker = _ticker ??= _tickerFactory(advanceByElapsed);
    ticker.muted = false;
    if (!ticker.isActive) {
      ticker.start();
    }
  }

  /// Pauses simulation and rendering ticks without discarding state.
  void pause() {
    if (_disposed || !_isRunning || _isPaused) {
      return;
    }
    _isPaused = true;
    _ticker?.muted = true;
  }

  /// Resumes simulation from pause with zero delta spike on the first tick.
  void resume() {
    if (_disposed || !_isRunning || !_isPaused) {
      return;
    }
    _isPaused = false;
    _lastElapsed = null;
    _ticker?.muted = false;
  }

  /// Stops the ticker and resets timing accumulators.
  void stop() {
    if (_disposed) {
      return;
    }
    _isRunning = false;
    _isPaused = false;
    _lastElapsed = null;
    _accumulator = 0.0;
    _currentAlpha = 0.0;
    _lastFrameSubsteps = 0;
    _ticker?.stop();
  }

  /// Stops and permanently disposes the underlying [Ticker].
  void dispose() {
    if (_disposed) {
      return;
    }
    stop();
    _disposed = true;
    _ticker?.dispose();
    _ticker = null;
  }

  /// Advances the loop to [elapsed] ticker time; exposed for deterministic tests.
  @visibleForTesting
  void advanceByElapsed(Duration elapsed) {
    if (_disposed || !_isRunning || _isPaused) {
      _lastElapsed = elapsed;
      return;
    }

    final previous = _lastElapsed;
    if (previous == null) {
      _lastElapsed = elapsed;
      onRender(_currentAlpha, 0.0);
      return;
    }

    final deltaUs = (elapsed - previous).inMicroseconds;
    _lastElapsed = elapsed;
    if (deltaUs <= 0) {
      return;
    }

    final rawDt = deltaUs / Duration.microsecondsPerSecond;
    final clampedDt = rawDt.clamp(0.0, maxFrameDt);
    final scaledDt = clampedDt * _timeScale;

    _accumulator += scaledDt;
    var substeps = 0;
    while (_accumulator >= fixedDt && substeps < maxSubsteps) {
      onSimStep(fixedDt);
      _accumulator -= fixedDt;
      substeps++;
      _totalSimSteps++;
    }

    if (substeps == maxSubsteps && _accumulator >= fixedDt) {
      // Drop leftover debt when capped so slow frames recover cleanly.
      _accumulator = _accumulator % fixedDt;
    }

    _lastFrameSubsteps = substeps;
    _currentAlpha = (_accumulator / fixedDt).clamp(0.0, 1.0);
    onRender(_currentAlpha, scaledDt);
  }
}
