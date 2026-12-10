import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/config.dart';
import '../core/game_loop.dart';
import '../core/tilt_source.dart';
import '../sim/glass_preview_sim.dart';

/// Platform wakelock toggle signature so tests can stub device calls cleanly.
typedef WakelockToggler = Future<void> Function(bool enable);

Future<void> _defaultWakelockToggler(bool enable) async {
  try {
    await WakelockPlus.toggle(enable: enable);
  } catch (_) {
    // Ignore platform/browser wake-lock denials (e.g. headless tests or web).
  }
}

/// Bridges [TiltSource], 120 Hz [GameLoop], [GlassPreviewSim], and wakelock.
class HelloGlassController extends ChangeNotifier {
  /// Creates the controller, defaulting to platform-appropriate [TiltSource].
  HelloGlassController({
    TiltSource? tiltSource,
    GlassPreviewSim? sim,
    WakelockToggler? wakelockToggler,
    TickerFactory? tickerFactory,
  }) : _sim = sim ?? GlassPreviewSim(),
       _wakelockToggler = wakelockToggler ?? _defaultWakelockToggler {
    _tiltSource =
        tiltSource ??
        createTiltSource(
          onFallbackActivated: (_) {
            if (!_disposed) {
              notifyListeners();
            }
          },
        );
    _loop = GameLoop(
      onSimStep: _onSimStep,
      onRender: _onRender,
      tickerFactory: tickerFactory,
    );
  }

  late final TiltSource _tiltSource;
  final GlassPreviewSim _sim;
  final WakelockToggler _wakelockToggler;
  late final GameLoop _loop;
  StreamSubscription<TiltSample>? _fallbackSub;
  bool _sawFallback = false;

  DebugTiltSource? get _debugTilt {
    final s = _tiltSource;
    if (s is DebugTiltSource) {
      return s;
    }
    if (s is ResilientTiltSource) {
      return s.debugDelegate;
    }
    return null;
  }

  /// Friendly notice if a missing/denied accelerometer fell back to slider.
  String? get fallbackMessage => _tiltSource.fallbackMessage;

  double _renderRollRad = 0.0;
  double _renderPitchRad = 0.0;
  double _currentAlpha = 0.0;
  double _phaseSeconds = 0.0;
  bool _isSlowMo = false;
  bool _disposed = false;

  /// Active tilt source (either sensor-backed or debug keyboard/slider).
  TiltSource get tiltSource => _tiltSource;

  /// Whether [DebugTiltSource] controls should be shown in the UI.
  bool get isDebugSource => _tiltSource.isDebug;

  /// Interpolated roll angle in radians for rendering.
  double get renderRollRad => _renderRollRad;

  /// Interpolated pitch angle in radians for rendering.
  double get renderPitchRad => _renderPitchRad;

  /// Latest raw sample from [TiltSource].
  TiltSample get rawSample => _tiltSource.currentSample;

  /// Latest render interpolation factor in `[0, 1]`.
  double get currentAlpha => _currentAlpha;

  /// Accumulated deterministic simulation clock (s) for title wave motion.
  double get phaseSeconds => _phaseSeconds;

  /// Whether the 120 Hz loop is paused.
  bool get isPaused => _loop.isPaused;

  /// Whether slow-motion time scale is currently active.
  bool get isSlowMo => _isSlowMo;

  /// Active simulation time scale multiplier.
  double get timeScale => _loop.timeScale;

  /// Total 120 Hz fixed steps executed since start.
  int get totalSimSteps => _loop.totalSimSteps;

  /// Whether debug spring-return mode is active (false if using real sensors).
  bool get debugSpringReturn => _debugTilt?.springReturn ?? false;

  /// Starts tilt sampling, wakelock, and the 120 Hz loop.
  Future<void> start() async {
    if (_disposed) {
      return;
    }
    await _tiltSource.start();
    if (_disposed) {
      return;
    }
    _sawFallback = _tiltSource.isFallbackActive;
    _fallbackSub ??= _tiltSource.samples.listen((_) {
      if (!_disposed && !_sawFallback && _tiltSource.isFallbackActive) {
        _sawFallback = true;
        notifyListeners();
      }
    });
    _loop.start();
    unawaited(_wakelockToggler(true));
    notifyListeners();
  }

  /// Pauses or resumes the fixed-timestep loop and updates wakelock state.
  void togglePause() {
    if (_disposed || !_loop.isRunning) {
      return;
    }
    if (_loop.isPaused) {
      _loop.resume();
      unawaited(_wakelockToggler(true));
    } else {
      _loop.pause();
      unawaited(_wakelockToggler(false));
    }
    notifyListeners();
  }

  /// Suspends tilt sampling and loop while another dev screen is pushed.
  Future<void> suspendForNavigation() async {
    if (_disposed) {
      return;
    }
    _loop.pause();
    await _tiltSource.stop();
    unawaited(_wakelockToggler(false));
  }

  /// Resumes tilt sampling and loop after returning from a pushed screen.
  Future<void> resumeFromNavigation() async {
    if (_disposed) {
      return;
    }
    await _tiltSource.start();
    if (_disposed) {
      return;
    }
    _loop.resume();
    unawaited(_wakelockToggler(true));
    notifyListeners();
  }

  /// Toggles between 1.0x real-time and slow-motion playback.
  void toggleSlowMo() {
    if (_disposed) {
      return;
    }
    _isSlowMo = !_isSlowMo;
    _loop.timeScale = _isSlowMo
        ? GameLoopConfig.slowMoTimeScale
        : GameLoopConfig.defaultTimeScale;
    notifyListeners();
  }

  /// Forwards keyboard events to [DebugTiltSource] when active.
  bool handleKeyEvent(KeyEvent event) {
    final debug = _debugTilt;
    if (debug != null) {
      final handled = debug.handleKeyEvent(event);
      if (handled && _loop.isPaused) {
        _syncRenderFromRaw();
      }
      return handled;
    }
    return false;
  }

  /// Sets debug roll from an on-screen slider.
  void setDebugRoll(double rollRad) {
    final debug = _debugTilt;
    if (debug != null) {
      debug.setRoll(rollRad);
      if (_loop.isPaused) {
        _syncRenderFromRaw();
      }
    }
  }

  /// Sets debug pitch from an on-screen slider.
  void setDebugPitch(double pitchRad) {
    final debug = _debugTilt;
    if (debug != null) {
      debug.setPitch(pitchRad);
      if (_loop.isPaused) {
        _syncRenderFromRaw();
      }
    }
  }

  /// Centers debug tilt back to zero.
  void resetDebugTilt() {
    final debug = _debugTilt;
    if (debug != null) {
      debug.reset();
      if (_loop.isPaused) {
        _syncRenderFromRaw();
      }
    }
  }

  /// Toggles spring-return behavior on [DebugTiltSource].
  void toggleDebugSpringReturn() {
    final debug = _debugTilt;
    if (debug != null) {
      debug.springReturn = !debug.springReturn;
      notifyListeners();
    }
  }

  void _syncRenderFromRaw() {
    _renderRollRad = _tiltSource.currentSample.rollRad;
    _renderPitchRad = _tiltSource.currentSample.pitchRad;
    notifyListeners();
  }

  void _onSimStep(double fixedDt) {
    _phaseSeconds += fixedDt;
    _debugTilt?.step(fixedDt);
    final sample = _tiltSource.currentSample;
    _sim.step(
      fixedDt,
      targetRollRad: sample.rollRad,
      targetPitchRad: sample.pitchRad,
    );
  }

  void _onRender(double alpha, double _) {
    if (_disposed) {
      return;
    }
    _currentAlpha = alpha;
    _renderRollRad = _sim.interpolatedRoll(alpha);
    _renderPitchRad = _sim.interpolatedPitch(alpha);
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    unawaited(_fallbackSub?.cancel());
    unawaited(_wakelockToggler(false));
    _loop.dispose();
    _tiltSource.dispose();
    super.dispose();
  }
}
