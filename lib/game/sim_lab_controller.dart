import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/config.dart';
import '../core/game_loop.dart';
import '../core/tilt_source.dart';
import '../sim/bot_player.dart';
import '../sim/glass_shape.dart';
import '../sim/hand_model.dart';
import '../sim/liquid_sim.dart';
import '../sim/liquid_spec.dart';
import '../sim/tray_spec.dart';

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

/// Interactive physics-tuning controller for [SimLabScreen] integrating
/// [HandModel], walking pace, [BotPlayer], Emergency Sip, and [LiquidSim].
class SimLabController extends ChangeNotifier {
  /// Creates a Sim Lab controller using [LiquidSpec.water] by default.
  SimLabController({
    TiltSource? tiltSource,
    SimWakelockToggler? wakelockToggler,
    TickerFactory? tickerFactory,
    LiquidSpec initialSpec = LiquidSpec.water,
    CalibrationData initialCalibration = CalibrationData.identity,
    AssistSettings initialAssist = const AssistSettings(),
  }) : _wakelockToggler = wakelockToggler ?? _defaultSimWakelock,
       _spec = initialSpec,
       _calibration = initialCalibration,
       _assist = initialAssist,
       _damping = initialSpec.damping,
       _viscosity = initialSpec.viscosity,
       _foamGain = initialSpec.foamGain,
       _foamDecay = initialSpec.foamDecay,
       _fizz = initialSpec.fizz {
    _tiltSource =
        tiltSource ??
        createTiltSource(
          onFallbackActivated: (_) {
            if (!_disposed) {
              notifyListeners();
            }
          },
        );
    _rebuildSim();
    _loop = GameLoop(
      onSimStep: _onSimStep,
      onRender: _onRender,
      tickerFactory: tickerFactory,
    );
  }

  static const int _maxDroplets = 48;

  late final TiltSource _tiltSource;
  final SimWakelockToggler _wakelockToggler;
  final HandModel _hand = HandModel();
  final BotPlayer _bot = BotPlayer(skill: BotSkill.expert);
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

  CalibrationData _calibration;
  AssistSettings _assist;
  LiquidSpec _spec;
  GlassShape _cupShape = GlassShape.tumbler;
  TraySpec _traySpec = TraySpec.standard;
  int _columns = LiquidSimConfig.defaultColumns;
  double _widthMeters = GlassShapeSpec.tumbler.interiorWidthMeters;
  double _rimHeightMeters = GlassShapeSpec.tumbler.rimHeightMeters;
  double _initialFillFraction = LiquidSimConfig.defaultInitialFillFraction;
  double _gScale = LiquidSimConfig.defaultGScale;
  double _damping;
  double _viscosity;
  double _foamGain;
  double _foamDecay;
  double _fizz;

  double _bumpAccelMagnitude = LiquidSimConfig.simLabDefaultBumpAccel;
  double _shoveAccelMagnitude = LiquidSimConfig.simLabDefaultShoveAccel;
  double _windTorque = 0.0;
  int _shoveDirection = 1;

  bool _botPlayEnabled = false;
  bool _emergencySipHeld = false;

  double _prevTrayAngleRad = 0.0;
  double _renderRollRad = 0.0;
  double _prevPlayerAngleRad = 0.0;
  double _renderPlayerAngleRad = 0.0;
  double _prevDisturbanceAngleRad = 0.0;
  double _renderDisturbanceAngleRad = 0.0;
  double _currentAlpha = 0.0;
  bool _disposed = false;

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

  /// Active tilt input source.
  TiltSource get tiltSource => _tiltSource;

  /// Whether slider & keyboard controls should display (desktop/web/fallback).
  bool get isDebugSource => _tiltSource.isDebug;

  /// Friendly message if missing/denied sensor activated slider fallback.
  String? get fallbackMessage => _tiltSource.fallbackMessage;

  /// Active liquid preset.
  LiquidSpec get spec => _spec;

  /// Active vessel silhouette (`Tumbler`, `Mug`, `Tall Glass`, `Wide Bowl`, `Lidded Paper Cup`).
  GlassShape get cupShape => _cupShape;

  /// Dimensional & gameplay metadata for [cupShape].
  GlassShapeSpec get cupSpec => GlassShapeSpec.forShape(_cupShape);

  /// Active serving tray physics/visual preset.
  TraySpec get traySpec => _traySpec;

  /// Underlying shallow-water simulator.
  LiquidSim get sim => _sim;

  /// Latest hand & tray dynamics snapshot.
  TrayState get trayState => _hand.state;

  /// Latest assist & handedness settings.
  AssistSettings get assist => _assist;

  /// Whether automated Bot Play controls the tray instead of player input.
  bool get botPlayEnabled => _botPlayEnabled;

  /// Active bot skill level.
  BotSkill get botSkill => _bot.skill;

  /// Whether Emergency Sip hold button is currently pressed.
  bool get emergencySipHeld => _emergencySipHeld;

  /// Interpolated liquid column heights (m) for rendering.
  Float64List get renderHeights => _renderHeights;

  /// Interpolated foam thickness (m) for rendering.
  Float64List get renderFoam => _renderFoam;

  /// Active pooled spill droplets.
  List<SimSpillDroplet> get droplets => _droplets;

  /// Interpolated total tray angle in radians.
  double get renderRollRad => _renderRollRad;

  /// Interpolated player hand angle in radians.
  double get renderPlayerAngleRad => _renderPlayerAngleRad;

  /// Interpolated disturbance angle in radians.
  double get renderDisturbanceAngleRad => _renderDisturbanceAngleRad;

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
  double get windTorque => _windTorque;

  /// Theoretical first-mode slosh period (`2*pi/omega`) for current settings.
  double get theoreticalPeriodSeconds =>
      _sim.theoreticalFirstModePeriodSeconds(gScale: _gScale);

  /// Updates calibration and assist preferences from [PlayerSettings].
  void syncPlayerSettings({
    required CalibrationData calibration,
    required AssistSettings assist,
  }) {
    _calibration = calibration;
    _assist = assist;
  }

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

  /// Selects a [GlassShape] vessel, updating width, rim height, arm length & lid physics.
  void selectCup(GlassShape nextCup) {
    _cupShape = nextCup;
    final c = GlassShapeSpec.forShape(nextCup);
    _widthMeters = c.interiorWidthMeters;
    _rimHeightMeters = c.rimHeightMeters;
    _rebuildSim();
    notifyListeners();
  }

  /// Selects a [TraySpec] altering disturbance gain, inertia, and tray appearance.
  void selectTray(TraySpec nextTray) {
    _traySpec = nextTray;
    notifyListeners();
  }

  /// Resets fluid state, hand spring, bot delay ring, and droplets.
  void resetLiquid() {
    _sim.reset();
    _hand.reset();
    _hand.setContinuous(_windTorque);
    _bot.reset();
    _syncBuffersFromSim();
    for (final d in _droplets) {
      d.active = false;
    }
    notifyListeners();
  }

  /// Toggles automated Bot Play mode on or off.
  void toggleBotPlay() {
    _botPlayEnabled = !_botPlayEnabled;
    _bot.reset();
    notifyListeners();
  }

  /// Sets [BotSkill] preset (`novice`, `average`, `expert`).
  void setBotSkill(BotSkill skill) {
    if (_bot.skill == skill) {
      return;
    }
    _bot.skill = skill;
    notifyListeners();
  }

  /// Sets whether the Emergency Sip button is currently held down.
  void setEmergencySipHeld(bool held) {
    if (_emergencySipHeld == held) {
      return;
    }
    _emergencySipHeld = held;
    notifyListeners();
  }

  /// Triggers a vertical Y-jolt ("Bump") with realistic slight tray knock.
  void triggerBump() {
    _hand.applyVerticalJolt(_bumpAccelMagnitude, assist: _assist, tray: _traySpec);
    _hand.applyImpulse(0.85, assist: _assist, tray: _traySpec);
  }

  /// Triggers a lateral horizontal X-force ("Shove") through [HandModel].
  void triggerShove() {
    _shoveDirection = -_shoveDirection;
    _hand.applyForce(
      _shoveDirection * _shoveAccelMagnitude,
      assist: _assist,
      tray: _traySpec,
    );
  }

  /// Sets continuous wind torque applied to the disturbance oscillator.
  void setWindTorque(double torque) {
    _windTorque = torque.clamp(-18.0, 18.0);
    _hand.setContinuous(_windTorque);
    notifyListeners();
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
    final clamped = value.clamp(0.06, 0.20);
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
    _damping = value.clamp(0.0, 4.0);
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
    final debug = _debugTilt;
    if (debug != null) {
      debug.setRoll(rollRad);
    }
  }

  void setDebugPitch(double pitchRad) {
    final debug = _debugTilt;
    if (debug != null) {
      debug.setPitch(pitchRad);
    }
  }

  void resetDebugTilt() {
    final debug = _debugTilt;
    if (debug != null) {
      debug.reset();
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
    return _debugTilt?.handleKeyEvent(event) ?? false;
  }

  void _rebuildSim() {
    _sim = LiquidSim(
      spec: _spec,
      columns: _columns,
      widthMeters: _widthMeters,
      rimHeightMeters: _rimHeightMeters,
      initialFillFraction: _initialFillFraction,
      density: _spec.density,
      damping: _damping,
      viscosity: _viscosity,
      foamGain: _foamGain,
      foamDecay: _foamDecay,
      fizz: _fizz,
      spillBlockFraction: cupSpec.spillBlockFraction,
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
    _debugTilt?.step(fixedDt);
    final sample = _tiltSource.currentSample;

    for (var i = 0; i < _columns; i++) {
      _prevHeights[i] = _sim.heights[i];
      _prevFoam[i] = _sim.foam[i];
    }
    final preState = _hand.state;
    _prevTrayAngleRad = preState.angle;
    _prevPlayerAngleRad = preState.playerAngle;
    _prevDisturbanceAngleRad = preState.disturbanceAngle;

    final double rawRoll;
    final double rawPitch;
    final bool bypassHumanFilter;
    if (_botPlayEnabled) {
      // Bot anticipates upcoming steady wind deflection and reacts to bumps.
      const wd2 =
          HandConfig.disturbanceFreqRadPerSec *
          HandConfig.disturbanceFreqRadPerSec;
      final upcomingDist = (_windTorque * _assist.disturbanceGain) / wd2;
      rawRoll = _bot.step(
        dt: fixedDt,
        trayState: preState,
        upcomingDisturbanceAngle: upcomingDist,
      );
      rawPitch = 0.0;
      bypassHumanFilter = true;
    } else {
      rawRoll = sample.rollRad;
      rawPitch = sample.pitchRad;
      bypassHumanFilter = false;
    }

    final nextTray = _hand.step(
      dt: fixedDt,
      rawRollRad: rawRoll,
      rawPitchRad: rawPitch,
      isDebugSource: _botPlayEnabled || isDebugSource,
      calibration: _botPlayEnabled ? CalibrationData.identity : _calibration,
      assist: _assist,
      tray: _traySpec,
      armLengthEffect: cupSpec.armLengthEffect,
      bypassDeadZoneAndAssist: bypassHumanFilter,
      emergencySipHeld: _emergencySipHeld,
      liquidSim: _sim,
    );

    _sim.step(
      dt: fixedDt,
      trayAngle: nextTray.angle,
      glassAccelX: nextTray.glassAccelX,
      glassAccelY: nextTray.glassAccelY,
      gScale: _gScale,
    );

    _spawnDropletsFromSpills(nextTray.angle);
    _stepDroplets(fixedDt);
  }

  void _spawnDropletsFromSpills(double rollRad) {
    final count = _sim.spillEventCount;
    for (var i = 0; i < count; i++) {
      final event = _sim.spillEventAt(i);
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
    final s = _hand.state;
    _renderRollRad =
        _prevTrayAngleRad + (s.angle - _prevTrayAngleRad) * _currentAlpha;
    _renderPlayerAngleRad =
        _prevPlayerAngleRad +
        (s.playerAngle - _prevPlayerAngleRad) * _currentAlpha;
    _renderDisturbanceAngleRad =
        _prevDisturbanceAngleRad +
        (s.disturbanceAngle - _prevDisturbanceAngleRad) * _currentAlpha;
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
