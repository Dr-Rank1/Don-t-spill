import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/config.dart';
import '../core/game_loop.dart';
import '../core/tilt_source.dart';
import '../sim/liquid_sim.dart';
import '../sim/liquid_spec.dart';

/// Platform wakelock toggle signature for Sim Lab testability.
typedef SimWakelockToggler = Future<void> Function(bool enable);

Future<void> _defaultSimWakelock(bool enable) async {
  try {
    await WakelockPlus.toggle(enable: enable);
  } catch (_) {
    // Ignore unsupported environments/browsers.
  }
}

/// Lightweight pooled droplet visual for [SimLabPainter].
class SimSpillDroplet {
  SimSpillDroplet._empty();

  bool active = false;
  double xMeters = 0.0;
  double yMeters = 0.0;
  double vxMeters = 0.0;
  double vyMeters = 0.0;
  double radiusPx = 3.0;
  double lifeSeconds = 0.0;
}

/// Interactive physics-tuning controller for [SimLabScreen].
class SimLabController extends ChangeNotifier {
  /// Creates a Sim Lab controller using [LiquidSpec.water] by default.
  SimLabController({
    TiltSource? tiltSource,
    SimWakelockToggler? wakelockToggler,
    TickerFactory? tickerFactory,
    LiquidSpec initialSpec = LiquidSpec.water,
  }) : _tiltSource = tiltSource ?? createTiltSource(),
       _wakelockToggler = wakelockToggler ?? _defaultSimWakelock,
       _spec = initialSpec,
       _damping = initialSpec.damping,
       _viscosity = initialSpec.viscosity,
       _foamGain = initialSpec.foamGain,
       _foamDecay = initialSpec.foamDecay,
       _fizz = initialSpec.fizz {
    _rebuildSim();
    _loop = GameLoop(
      onSimStep: _onSimStep,
      onRender: _onRender,
      tickerFactory: tickerFactory,
    );
  }

  static const int _maxDroplets = 48;

  final TiltSource _tiltSource;
  final SimWakelockToggler _wakelockToggler;
  late final GameLoop _loop;
  final List<SimSpillDroplet> _droplets = List<SimSpillDroplet>.generate(
    _maxDroplets,
    (_) => SimSpillDroplet._empty(),
    growable: false,
  );

  late LiquidSim _sim;
  late Float64List _prevHeights;
  late Float64List _renderHeights;
  late Float64List _prevFoam;
  late Float64List _renderFoam;

  LiquidSpec _spec;
  int _columns = LiquidSimConfig.defaultColumns;
  double _widthMeters = LiquidSimConfig.defaultWidthMeters;
  double _rimHeightMeters = LiquidSimConfig.defaultRimHeightMeters;
  double _initialFillFraction = LiquidSimConfig.defaultInitialFillFraction;
  double _gScale = LiquidSimConfig.defaultGScale;
  double _damping;
  double _viscosity;
  double _foamGain;
  double _foamDecay;
  double _fizz;

  double _bumpAccelMagnitude = LiquidSimConfig.simLabDefaultBumpAccel;
  double _shoveAccelMagnitude = LiquidSimConfig.simLabDefaultShoveAccel;
  double _bumpTimeRemaining = 0.0;
  double _shoveTimeRemaining = 0.0;
  int _shoveDirection = 1;

  double _prevPitchRad = 0.0;
  bool _hasPrevPitch = false;
  double _prevRollRad = 0.0;
  double _renderRollRad = 0.0;
  double _currentAlpha = 0.0;
  double _lastAccelX = 0.0;
  double _lastAccelY = 0.0;
  bool _disposed = false;

  /// Active tilt input source.
  TiltSource get tiltSource => _tiltSource;

  /// Whether [DebugTiltSource] slider & keyboard hints should display.
  bool get isDebugSource => _tiltSource.isDebug;

  /// Active liquid preset.
  LiquidSpec get spec => _spec;

  /// Underlying shallow-water simulator.
  LiquidSim get sim => _sim;

  /// Interpolated liquid column heights (m) for rendering.
  Float64List get renderHeights => _renderHeights;

  /// Interpolated foam thickness (m) for rendering.
  Float64List get renderFoam => _renderFoam;

  /// Active pooled spill droplets.
  List<SimSpillDroplet> get droplets => _droplets;

  /// Interpolated tray roll angle in radians.
  double get renderRollRad => _renderRollRad;

  /// Latest raw pitch reading in radians.
  double get rawPitchRad => _tiltSource.currentSample.pitchRad;

  /// Latest raw roll reading in radians.
  double get rawRollRad => _tiltSource.currentSample.rollRad;

  /// Whether the simulation loop is paused.
  bool get isPaused => _loop.isPaused;

  /// Whether slow-motion playback (`0.35x`) is enabled.
  bool get isSlowMo =>
      (_loop.timeScale - GameLoopConfig.slowMoTimeScale).abs() < 0.05;

  int get columns => _columns;
  double get widthMeters => _widthMeters;
  double get rimHeightMeters => _rimHeightMeters;
  double get initialFillFraction => _initialFillFraction;
  double get gScale => _gScale;
  double get damping => _damping;
  double get viscosity => _viscosity;
  double get foamGain => _foamGain;
  double get foamDecay => _foamDecay;
  double get fizz => _fizz;
  double get bumpAccelMagnitude => _bumpAccelMagnitude;
  double get shoveAccelMagnitude => _shoveAccelMagnitude;
  double get lastAccelX => _lastAccelX;
  double get lastAccelY => _lastAccelY;

  /// Theoretical first-mode slosh period (`2*pi/omega`) for current settings.
  double get theoreticalPeriodSeconds =>
      _sim.theoreticalFirstModePeriodSeconds(gScale: _gScale);

  /// Starts tilt source, wakelock, and 120 Hz simulation loop.
  Future<void> start() async {
    if (_disposed) {
      return;
    }
    await _tiltSource.start();
    if (_disposed) {
      return;
    }
    _loop.start();
    unawaited(_wakelockToggler(true));
    notifyListeners();
  }

  /// Selects a [LiquidSpec] preset and applies its physical properties.
  void selectSpec(LiquidSpec newSpec) {
    _spec = newSpec;
    _damping = newSpec.damping;
    _viscosity = newSpec.viscosity;
    _foamGain = newSpec.foamGain;
    _foamDecay = newSpec.foamDecay;
    _fizz = newSpec.fizz;
    _rebuildSim();
    notifyListeners();
  }

  /// Resets fluid state, impulses, and droplets while keeping current tunables.
  void resetLiquid() {
    _sim.reset();
    _syncBuffersFromSim();
    _bumpTimeRemaining = 0.0;
    _shoveTimeRemaining = 0.0;
    for (final d in _droplets) {
      d.active = false;
    }
    notifyListeners();
  }

  /// Triggers a vertical Y-jolt ("Bump") impulse pulse.
  void triggerBump() {
    _bumpTimeRemaining = LiquidSimConfig.simLabPulseDurationSeconds;
  }

  /// Triggers a horizontal X-impulse ("Shove") pulse, alternating side on taps.
  void triggerShove() {
    _shoveDirection = -_shoveDirection;
    _shoveTimeRemaining = LiquidSimConfig.simLabPulseDurationSeconds;
  }

  void setColumns(int value) {
    final clamped = value.clamp(
      LiquidSimConfig.minColumns,
      LiquidSimConfig.maxColumns,
    );
    if (clamped == _columns) {
      return;
    }
    _columns = clamped;
    _rebuildSim();
    notifyListeners();
  }

  void setInitialFillFraction(double value) {
    final clamped = value.clamp(0.10, 0.98);
    if ((clamped - _initialFillFraction).abs() < 1e-4) {
      return;
    }
    _initialFillFraction = clamped;
    _rebuildSim();
    notifyListeners();
  }

  void setWidthMeters(double value) {
    final clamped = value.clamp(0.05, 0.16);
    if ((clamped - _widthMeters).abs() < 1e-4) {
      return;
    }
    _widthMeters = clamped;
    _rebuildSim();
    notifyListeners();
  }

  void setRimHeightMeters(double value) {
    final clamped = value.clamp(0.08, 0.20);
    if ((clamped - _rimHeightMeters).abs() < 1e-4) {
      return;
    }
    _rimHeightMeters = clamped;
    _rebuildSim();
    notifyListeners();
  }

  void setGScale(double value) {
    _gScale = value.clamp(0.02, 1.50);
    notifyListeners();
  }

  void setDamping(double value) {
    _damping = value.clamp(0.0, 3.0);
    _sim.damping = _damping;
    notifyListeners();
  }

  void setViscosity(double value) {
    _viscosity = value.clamp(0.0, 0.0020);
    _sim.viscosity = _viscosity;
    notifyListeners();
  }

  void setFoamGain(double value) {
    _foamGain = value.clamp(0.0, 2.5);
    _sim.foamGain = _foamGain;
    notifyListeners();
  }

  void setFoamDecay(double value) {
    _foamDecay = value.clamp(0.05, 3.0);
    _sim.foamDecay = _foamDecay;
    notifyListeners();
  }

  void setFizz(double value) {
    _fizz = value.clamp(0.0, 1.0);
    _sim.fizz = _fizz;
    notifyListeners();
  }

  void setBumpAccelMagnitude(double value) {
    _bumpAccelMagnitude = value.clamp(2.0, 40.0);
    notifyListeners();
  }

  void setShoveAccelMagnitude(double value) {
    _shoveAccelMagnitude = value.clamp(1.0, 25.0);
    notifyListeners();
  }

  void setDebugRoll(double rollRad) {
    final source = _tiltSource;
    if (source is DebugTiltSource) {
      source.setRoll(rollRad);
      if (_loop.isPaused) {
        _renderRollRad = source.currentSample.rollRad;
        notifyListeners();
      }
    }
  }

  void setDebugPitch(double pitchRad) {
    final source = _tiltSource;
    if (source is DebugTiltSource) {
      source.setPitch(pitchRad);
      notifyListeners();
    }
  }

  void resetDebugTilt() {
    final source = _tiltSource;
    if (source is DebugTiltSource) {
      source.reset();
      if (_loop.isPaused) {
        _renderRollRad = 0.0;
        notifyListeners();
      }
    }
  }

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

  void toggleSlowMo() {
    if (_disposed) {
      return;
    }
    _loop.timeScale = isSlowMo
        ? GameLoopConfig.defaultTimeScale
        : GameLoopConfig.slowMoTimeScale;
    notifyListeners();
  }

  bool handleKeyEvent(KeyEvent event) {
    final source = _tiltSource;
    if (source is DebugTiltSource) {
      return source.handleKeyEvent(event);
    }
    return false;
  }

  void _rebuildSim() {
    _sim = LiquidSim(
      spec: _spec,
      columns: _columns,
      widthMeters: _widthMeters,
      rimHeightMeters: _rimHeightMeters,
      initialFillFraction: _initialFillFraction,
      damping: _damping,
      viscosity: _viscosity,
      foamGain: _foamGain,
      foamDecay: _foamDecay,
      fizz: _fizz,
    );
    _prevHeights = Float64List(_columns);
    _renderHeights = Float64List(_columns);
    _prevFoam = Float64List(_columns);
    _renderFoam = Float64List(_columns);
    _syncBuffersFromSim();
    for (final d in _droplets) {
      d.active = false;
    }
  }

  void _syncBuffersFromSim() {
    for (var i = 0; i < _columns; i++) {
      _prevHeights[i] = _sim.heights[i];
      _renderHeights[i] = _sim.heights[i];
      _prevFoam[i] = _sim.foam[i];
      _renderFoam[i] = _sim.foam[i];
    }
  }

  void _onSimStep(double fixedDt) {
    final source = _tiltSource;
    if (source is DebugTiltSource) {
      source.step(fixedDt);
    }
    final sample = _tiltSource.currentSample;

    // Snapshot pre-step heights & foam for render interpolation.
    for (var i = 0; i < _columns; i++) {
      _prevHeights[i] = _sim.heights[i];
      _prevFoam[i] = _sim.foam[i];
    }
    _prevRollRad = sample.rollRad;

    // Compute horizontal acceleration from pitch changes (walking pace surges) + Shove button.
    var pitchAccelX = 0.0;
    if (_hasPrevPitch) {
      final dPitch = sample.pitchRad - _prevPitchRad;
      pitchAccelX = (dPitch / fixedDt * 0.45).clamp(-6.0, 6.0);
    }
    _prevPitchRad = sample.pitchRad;
    _hasPrevPitch = true;

    var shoveAccelX = 0.0;
    if (_shoveTimeRemaining > 0.0) {
      shoveAccelX = _shoveDirection * _shoveAccelMagnitude;
      _shoveTimeRemaining = math.max(0.0, _shoveTimeRemaining - fixedDt);
    }

    // Biphasic vertical jolt: strong upward kick then brief downward rebound.
    var bumpAccelY = 0.0;
    if (_bumpTimeRemaining > 0.0) {
      const halfPulse = LiquidSimConfig.simLabPulseDurationSeconds * 0.5;
      bumpAccelY = _bumpTimeRemaining > halfPulse
          ? _bumpAccelMagnitude
          : -_bumpAccelMagnitude * 0.7;
      _bumpTimeRemaining = math.max(0.0, _bumpTimeRemaining - fixedDt);
    }

    _lastAccelX = pitchAccelX + shoveAccelX;
    _lastAccelY = bumpAccelY;

    _sim.step(
      dt: fixedDt,
      trayAngle: sample.rollRad,
      glassAccelX: _lastAccelX,
      glassAccelY: _lastAccelY,
      gScale: _gScale,
    );

    _spawnDropletsFromSpills(sample.rollRad);
    _stepDroplets(fixedDt);
  }

  void _spawnDropletsFromSpills(double rollRad) {
    final count = _sim.spillEventCount;
    for (var i = 0; i < count; i++) {
      final event = _sim.spillEventAt(i);
      // Find a free droplet slot.
      SimSpillDroplet? freeSlot;
      for (final slot in _droplets) {
        if (!slot.active) {
          freeSlot = slot;
          break;
        }
      }
      if (freeSlot == null) {
        continue;
      }

      final localX = (event.x - 0.5) * _widthMeters;
      final localY = _rimHeightMeters;
      final cosR = math.cos(rollRad);
      final sinR = math.sin(rollRad);
      // Rotate into world coordinates (+x right, +y up).
      final worldX = localX * cosR + localY * sinR;
      final worldY = -localX * sinR + localY * cosR;
      final dirX = event.side == SpillSide.left ? -1.0 : 1.0;

      freeSlot.active = true;
      freeSlot.xMeters = worldX;
      freeSlot.yMeters = worldY;
      freeSlot.vxMeters = dirX * (0.06 + event.velocity * 0.45);
      freeSlot.vyMeters = 0.04 + event.velocity * 0.25;
      freeSlot.radiusPx = (2.5 + event.volume * 15000.0).clamp(2.5, 6.5);
      freeSlot.lifeSeconds = 0.65;
    }
  }

  void _stepDroplets(double dt) {
    final gWorld = LiquidSimConfig.earthGravity * _gScale;
    for (final d in _droplets) {
      if (!d.active) {
        continue;
      }
      d.vyMeters -= gWorld * dt;
      d.xMeters += d.vxMeters * dt;
      d.yMeters += d.vyMeters * dt;
      d.lifeSeconds -= dt;
      if (d.lifeSeconds <= 0.0 || d.yMeters < -0.05) {
        d.active = false;
      }
    }
  }

  void _onRender(double alpha, double _) {
    if (_disposed) {
      return;
    }
    _currentAlpha = alpha.clamp(0.0, 1.0);
    for (var i = 0; i < _columns; i++) {
      final ph = _prevHeights[i];
      _renderHeights[i] = ph + (_sim.heights[i] - ph) * _currentAlpha;
      final pf = _prevFoam[i];
      _renderFoam[i] = pf + (_sim.foam[i] - pf) * _currentAlpha;
    }
    final currRoll = _tiltSource.currentSample.rollRad;
    _renderRollRad = _prevRollRad + (currRoll - _prevRollRad) * _currentAlpha;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    unawaited(_wakelockToggler(false));
    _loop.dispose();
    _tiltSource.dispose();
    super.dispose();
  }
}
