import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/config.dart';
import '../core/game_loop.dart';
import '../core/tilt_source.dart';
import '../data/level_spec.dart';
import '../data/world_spec.dart';
import '../game/scoring.dart';
import '../render/glass_painter.dart';
import '../render/liquid_painter.dart';
import '../render/particles.dart';
import '../render/stage_painter.dart';
import '../sim/bot_player.dart';
import '../sim/character_state.dart';
import '../sim/hand_model.dart';
import '../sim/hazards.dart';
import '../sim/liquid_sim.dart';
import '../sim/stage_camera.dart';
import '../sim/walk_cycle.dart';

/// Runtime execution state of a playable level inside [LevelRunner].
enum LevelRunStatus {
  /// Actively walking & balancing toward customer table.
  playing,

  /// Set tray calmly onto a rest-stop table for 1 s resetting fatigue.
  resting,

  /// Temporarily paused (`GameLoop` halted, wakelock released).
  paused,

  /// Reached delivery table with liquid remaining; score ready.
  delivered,

  /// Liquid emptied below minimum threshold (`<= 2%`); comedic fail.
  spilledFail,
}

/// Wakelock hook signature for testability.
typedef LevelWakelockToggler = Future<void> Function(bool enable);

Future<void> _defaultLevelWakelock(bool enable) async {
  try {
    await WakelockPlus.toggle(enable: enable);
  } catch (_) {
    // Ignore unsupported web/headless platforms.
  }
}

class _MidCourseCheckpoint {
  const _MidCourseCheckpoint({
    required this.distanceMeters,
    required this.elapsedSeconds,
    required this.heights,
    required this.foam,
    required this.totalSpilled,
    required this.sloshAccum,
    required this.sloshSamples,
    required this.sneakySipCount,
  });

  final double distanceMeters;
  final double elapsedSeconds;
  final Float64List heights;
  final Float64List foam;
  final double totalSpilled;
  final double sloshAccum;
  final int sloshSamples;
  final int sneakySipCount;
}

/// Complete playable game session controller orchestrating [HazardEngine],
/// [HandModel], [WalkCycle], [LiquidSim], [StageCamera], checkpoints,
/// instant (`< 1 s`) restart, delivery scoring, and optional [BotPlayer].
class LevelRunner extends ChangeNotifier {
  /// Creates a runner for [level] and matching [world] backdrop/stage data.
  LevelRunner({
    required LevelSpec level,
    required WorldSpec world,
    TiltSource? tiltSource,
    LevelWakelockToggler? wakelockToggler,
    TickerFactory? tickerFactory,
    QualityTier? initialQualityTier,
    CalibrationData initialCalibration = CalibrationData.identity,
    AssistSettings initialAssist = const AssistSettings(),
    int winStreak = 0,
    bool autoStartBot = false,
    BotSkill botSkill = BotSkill.expert,
    // ignore: prefer_initializing_formals
  }) : _level = level,
       // ignore: prefer_initializing_formals
       _world = world,
       _wakelockToggler = wakelockToggler ?? _defaultLevelWakelock,
       _qualityTier = initialQualityTier ?? RenderQualityConfig.defaultQualityTier,
       _calibration = initialCalibration,
       _assist = initialAssist,
       // ignore: prefer_initializing_formals
       _winStreak = winStreak,
       _botEnabled = autoStartBot,
       _bot = BotPlayer(skill: botSkill) {
    _tiltSource =
        tiltSource ??
        createTiltSource(
          onFallbackActivated: (_) {
            if (!_disposed) {
              notifyListeners();
            }
          },
        );
    _initLevelObjects();
    _loop = GameLoop(
      onSimStep: _onSimStep,
      onRender: _onRender,
      tickerFactory: tickerFactory,
    );
  }

  late final TiltSource _tiltSource;
  final LevelWakelockToggler _wakelockToggler;
  final HandModel _hand = HandModel(enableWalkingBob: false);
  final WalkCycle _walkCycle = WalkCycle();
  final StageCamera _camera = StageCamera();
  final BotPlayer _bot;
  final AmbientParticleSystem _ambient = AmbientParticleSystem();
  final LiquidShaderCache _shaderCache = LiquidShaderCache();
  final LiquidPainter _liquidPainter = LiquidPainter();
  late final ParticleSystem _particles = ParticleSystem(qualityTier: _qualityTier);
  late final GameLoop _loop;

  LevelSpec _level;
  WorldSpec _world;
  final QualityTier _qualityTier;
  CalibrationData _calibration;
  AssistSettings _assist;
  int _winStreak;
  bool _botEnabled;

  late LiquidSim _sim;
  late HazardEngine _hazards;
  late Float64List _prevHeights;
  late Float64List _renderHeights;
  late Float64List _prevFoam;
  late Float64List _renderFoam;

  LevelRunStatus _status = LevelRunStatus.playing;
  double _distanceMeters = 0.0;
  double _elapsedSeconds = 0.0;
  double _restTimerSeconds = 0.0;
  double _activeGScale = LiquidSimConfig.defaultGScale;
  double _gravityMultiplier = 1.0;
  double _fatigueLevel = 0.0;
  double _lastUpcomingBotHint = 0.0;
  double _sloshAccum = 0.0;
  int _sloshSamples = 0;
  double _renderTrayAngleRad = 0.0;
  double _prevTrayAngleRad = 0.0;
  double _renderTimeSeconds = 0.0;
  bool _emergencySipHeld = false;
  bool _disposed = false;

  LevelScore? _finalScore;
  _MidCourseCheckpoint? _checkpoint;

  // --- Public getters ---
  LevelSpec get level => _level;
  WorldSpec get world => _world;
  TiltSource get tiltSource => _tiltSource;
  QualityTier get qualityTier => _qualityTier;
  LevelRunStatus get status => _status;
  bool get isPlaying =>
      _status == LevelRunStatus.playing || _status == LevelRunStatus.resting;
  bool get isPaused => _status == LevelRunStatus.paused;
  bool get isResting => _status == LevelRunStatus.resting;
  bool get isDelivered => _status == LevelRunStatus.delivered;
  bool get isSpillFail => _status == LevelRunStatus.spilledFail;
  bool get isDebugSource => _tiltSource.isDebug;
  String? get fallbackMessage => _tiltSource.fallbackMessage;
  bool get isBotEnabled => _botEnabled;
  BotSkill get botSkill => _bot.skill;

  double get distanceMeters => _distanceMeters;
  double get courseProgress =>
      (_distanceMeters / math.max(1.0, _level.lengthMeters)).clamp(0.0, 1.0);
  double get elapsedSeconds => _elapsedSeconds;
  double get activeGravityMultiplier => _gravityMultiplier;
  double get fatigueLevel => _fatigueLevel;
  bool get hasCheckpoint => _checkpoint != null;
  LevelScore? get finalScore => _finalScore;

  LiquidSim get sim => _sim;
  TrayState get trayState => _hand.state;
  WalkCycleState get walkState => _walkCycle.state;
  StageCameraState get cameraState => _camera.state;
  Float64List get renderHeights => _renderHeights;
  Float64List get renderFoam => _renderFoam;
  double get renderTrayAngleRad => _renderTrayAngleRad;
  double get timeSeconds => _renderTimeSeconds;
  LiquidPainter get liquidPainter => _liquidPainter;
  LiquidShaderCache get shaderCache => _shaderCache;
  ParticleSystem get particles => _particles;
  AmbientParticleSystem get ambientSystem => _ambient;

  List<ActiveHazardTelegraph> get visibleTelegraphs => _hazards.visibleTelegraphs;
  ActiveHazardTelegraph? get alignedRestStop =>
      _status == LevelRunStatus.playing ? _hazards.alignedRestStop(_distanceMeters) : null;

  WaiterExpression get waiterExpression => WaiterExpression.fromTelemetry(
    sloshEnergy: _sim.sloshEnergy,
    nearRimRatio: _sim.nearRimRatio,
    remainingFraction: _sim.remainingFraction,
  );

  CustomerReaction get customerReaction => _status == LevelRunStatus.spilledFail
      ? CustomerReaction.furious
      : CustomerReaction.fromRemainingFraction(_sim.remainingFraction);

  double get customerDistancePx {
    final remMeters = _level.lengthMeters - _distanceMeters;
    const pxPerMeter =
        StageConfig.baseWalkPixelsPerSec / PaceConfig.baseWalkSpeedMetersPerSec;
    return math.max(90.0, remMeters * pxPerMeter + 90.0);
  }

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

  void _initLevelObjects() {
    _sim = LiquidSim.fromShape(
      shape: _level.cup,
      spec: _level.drink,
      qualityTier: _qualityTier,
      initialFillFraction: _level.fill,
    );
    _hazards = HazardEngine(
      events: _level.events,
      lengthMeters: _level.lengthMeters,
      ambientFatigueStrength: _level.ambientFatigueStrength,
      seed: _level.id.hashCode,
    );
    _prevHeights = Float64List.fromList(_sim.heights);
    _renderHeights = Float64List.fromList(_sim.heights);
    _prevFoam = Float64List.fromList(_sim.foam);
    _renderFoam = Float64List.fromList(_sim.foam);
    _hand.reset();
    _debugTilt?.reset();
    _bot.reset();
    _walkCycle.reset();
    _camera.reset(characterWorldX: 0.0);
    _particles.qualityTier = _qualityTier;
    _particles.clear();

    _status = LevelRunStatus.playing;
    _distanceMeters = 0.0;
    _elapsedSeconds = 0.0;
    _restTimerSeconds = 0.0;
    _activeGScale = LiquidSimConfig.defaultGScale;
    _gravityMultiplier = 1.0;
    _fatigueLevel = 0.0;
    _lastUpcomingBotHint = 0.0;
    _sloshAccum = 0.0;
    _sloshSamples = 0;
    _renderTrayAngleRad = 0.0;
    _prevTrayAngleRad = 0.0;
    _emergencySipHeld = false;
    _finalScore = null;
    _checkpoint = null;
  }

  /// Syncs assist/calibration from settings live without restarting.
  void updatePlayerSettings({
    required CalibrationData calibration,
    required AssistSettings assist,
  }) {
    _calibration = calibration;
    _assist = assist;
  }

  /// Switches to a new [level] & [world] immediately (`< 1 s` transition).
  void loadLevel(
    LevelSpec nextLevel,
    WorldSpec nextWorld, {
    int? winStreak,
  }) {
    _level = nextLevel;
    _world = nextWorld;
    if (winStreak != null) {
      _winStreak = winStreak;
    }
    _initLevelObjects();
    if (_loop.isPaused) {
      _loop.resume();
    }
    notifyListeners();
  }

  /// Starts sensor stream, shader compilation, wakelock, and 120 Hz loop.
  Future<void> start() async {
    await _shaderCache.load();
    if (_disposed) {
      return;
    }
    await _tiltSource.start();
    if (_disposed) {
      return;
    }
    await _wakelockToggler(true);
    if (_disposed) {
      return;
    }
    _loop.start();
    notifyListeners();
  }

  /// Instant restart (< 1 ms reset, zero async waits).
  void restart() {
    _initLevelObjects();
    if (_loop.isPaused) {
      _loop.resume();
    }
    unawaited(_wakelockToggler(true));
    notifyListeners();
  }

  /// Restores the mid-course 50% checkpoint (if reached) for fast retry.
  void retryFromCheckpoint() {
    final cp = _checkpoint;
    if (cp == null) {
      restart();
      return;
    }
    _sim = LiquidSim.fromShape(
      shape: _level.cup,
      spec: _level.drink,
      qualityTier: _qualityTier,
      initialFillFraction: _level.fill,
    );
    _sim.setColumnHeightsForTest(cp.heights);
    _hazards = HazardEngine(
      events: _level.events
          .where((e) => e.atMeters >= cp.distanceMeters - 0.5)
          .toList(growable: false),
      lengthMeters: _level.lengthMeters,
      ambientFatigueStrength: _level.ambientFatigueStrength,
      seed: _level.id.hashCode,
    );
    _hand.reset();
    _debugTilt?.reset();
    _bot.reset();
    _walkCycle.reset();
    _particles.clear();
    _distanceMeters = cp.distanceMeters;
    _elapsedSeconds = cp.elapsedSeconds;
    _sloshAccum = cp.sloshAccum;
    _sloshSamples = cp.sloshSamples;
    _status = LevelRunStatus.playing;
    _finalScore = null;
    if (_loop.isPaused) {
      _loop.resume();
    }
    notifyListeners();
  }

  /// Pauses simulation & releases wakelock.
  void pause() {
    if (_status != LevelRunStatus.playing && _status != LevelRunStatus.resting) {
      return;
    }
    _status = LevelRunStatus.paused;
    _loop.pause();
    unawaited(_wakelockToggler(false));
    notifyListeners();
  }

  /// Resumes paused simulation.
  void resume() {
    if (_status != LevelRunStatus.paused) {
      return;
    }
    _status = _restTimerSeconds > 0.0
        ? LevelRunStatus.resting
        : LevelRunStatus.playing;
    _loop.resume();
    unawaited(_wakelockToggler(true));
    notifyListeners();
  }

  void togglePause() {
    if (_status == LevelRunStatus.paused) {
      resume();
    } else if (isPlaying) {
      pause();
    }
  }

  /// Engages a 1.0 s rest-stop table pause if aligned near Baraka, resetting fatigue.
  bool activateRestStop() {
    if (_status != LevelRunStatus.playing) {
      return false;
    }
    if (alignedRestStop == null) {
      return false;
    }
    _status = LevelRunStatus.resting;
    _restTimerSeconds = LevelConfig.restStopDurationSeconds;
    _hazards.resetFatigue();
    _fatigueLevel = 0.0;
    _hand.setContinuous(0.0);
    notifyListeners();
    return true;
  }

  void toggleBotPlay() {
    _botEnabled = !_botEnabled;
    notifyListeners();
  }

  void setBotSkill(BotSkill skill) {
    _bot.skill = skill;
    notifyListeners();
  }

  void setEmergencySipHeld(bool held) {
    _emergencySipHeld = held;
  }

  void setDebugRoll(double roll) => _debugTilt?.setRoll(roll);
  void setDebugPitch(double pitch) => _debugTilt?.setPitch(pitch);
  void resetTilt() => _debugTilt?.reset();

  void handleKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.space) {
      if (alignedRestStop != null) {
        activateRestStop();
        return;
      }
      if (_status == LevelRunStatus.spilledFail ||
          _status == LevelRunStatus.delivered) {
        restart();
        return;
      }
    }
    _debugTilt?.handleKeyEvent(event);
  }

  /// Runs deterministic fixed-step simulation cleanly without Ticker for tests & bots.
  @visibleForTesting
  LevelScore runHeadlessWithBot({
    required BotSkill skill,
    double maxSeconds = 90.0,
    double dt = 1.0 / 120.0,
  }) {
    _botEnabled = true;
    _bot.skill = skill;
    restart();

    final maxSteps = (maxSeconds / dt).ceil();
    for (var s = 0; s < maxSteps; s++) {
      if (!isPlaying) {
        break;
      }
      _onSimStep(dt);
    }
    _onRender(1.0, dt);

    return _finalScore ??
        ScoringCalculator.compute(
          level: _level,
          remainingFraction: _sim.remainingFraction,
          spilledFraction: _sim.totalSpilled / math.max(1e-9, _sim.initialVolume),
          averageSloshEnergy:
              _sloshSamples > 0 ? (_sloshAccum / _sloshSamples) : 0.0,
          elapsedSeconds: _elapsedSeconds,
          sneakySipCount: _hand.sneakySipCount,
          winStreak: _winStreak,
          didSpillFail: _status == LevelRunStatus.spilledFail,
        );
  }

  void _onSimStep(double dt) {
    _debugTilt?.step(dt);

    for (var i = 0; i < _sim.columns; i++) {
      _prevHeights[i] = _sim.heights[i];
      _prevFoam[i] = _sim.foam[i];
    }
    _prevTrayAngleRad = _hand.state.angle;

    if (_status == LevelRunStatus.resting) {
      _restTimerSeconds -= dt;
      _elapsedSeconds += dt;
      _hand.step(
        dt: dt,
        rawRollRad: 0.0,
        bypassDeadZoneAndAssist: true,
      );
      _sim.step(dt: dt, trayAngle: 0.0, gScale: LiquidSimConfig.defaultGScale);
      if (_restTimerSeconds <= 0.0) {
        _restTimerSeconds = 0.0;
        _status = LevelRunStatus.playing;
      }
      return;
    }

    if (_status != LevelRunStatus.playing) {
      return;
    }

    _elapsedSeconds += dt;
    final prevDistanceMeters = _distanceMeters;

    final double rollInput;
    final double pitchInput;
    final bool bypassDeadZone;
    if (_botEnabled) {
      // Bot counter-tilts against upcoming hazard cues cleanly & keeps steady pace.
      rollInput = _bot.step(
        dt: dt,
        trayState: _hand.state,
        upcomingDisturbanceAngle: _lastUpcomingBotHint,
      );
      pitchInput = 0.0;
      bypassDeadZone = true;
    } else {
      final sample = _tiltSource.currentSample;
      rollInput = sample.rollRad;
      pitchInput = sample.pitchRad;
      bypassDeadZone = false;
    }

    final tray = _hand.step(
      dt: dt,
      rawRollRad: rollInput,
      rawPitchRad: pitchInput,
      isDebugSource: _tiltSource.isDebug || _botEnabled,
      calibration: _calibration,
      assist: _assist,
      bypassDeadZoneAndAssist: bypassDeadZone,
      emergencySipHeld: _emergencySipHeld,
      liquidSim: _sim,
    );

    // Advance meter position along course (`baseSpeed * playerPace * 1.5 m/s`).
    final speedMetersPerSec =
        _level.baseSpeed * tray.paceMultiplier * PaceConfig.baseWalkSpeedMetersPerSec;
    final deltaMeters = dt * speedMetersPerSec;
    _distanceMeters = math.min(_level.lengthMeters, _distanceMeters + deltaMeters);

    // Evaluate hazard disturbances & telegraphs at current meter marker.
    final hOut = _hazards.step(
      dt: dt,
      distanceMeters: _distanceMeters,
      deltaDistanceMeters: _distanceMeters - prevDistanceMeters,
    );
    _fatigueLevel = hOut.fatigueLevel;
    _lastUpcomingBotHint = hOut.upcomingBotHintRad;
    _gravityMultiplier = hOut.gravityMultiplier;
    _activeGScale = LiquidSimConfig.defaultGScale * _gravityMultiplier;

    if (hOut.impulseTorque != 0.0) {
      _hand.applyImpulse(hOut.impulseTorque, assist: _assist);
    }
    if (hOut.lateralForce != 0.0) {
      _hand.applyForce(hOut.lateralForce, assist: _assist);
    }
    if (hOut.verticalJolt != 0.0) {
      _hand.applyVerticalJolt(hOut.verticalJolt, assist: _assist);
    }
    _hand.setContinuous(hOut.continuousTorque);

    // Synchronized footfall vertical impulse scaled with speed.
    final footfall = _walkCycle.step(
      dt: dt,
      paceMultiplier: _level.baseSpeed * tray.paceMultiplier,
      isWalking: _distanceMeters < _level.lengthMeters,
    );
    if (footfall != null) {
      _hand.applyVerticalJolt(footfall.impulseMagnitude, assist: _assist);
    }

    // Apply both hand accel AND direct-glass accel (e.g. matatu brake/launch!).
    _sim.step(
      dt: dt,
      trayAngle: tray.angle,
      glassAccelX: tray.glassAccelX + hOut.directGlassAccelX,
      glassAccelY: tray.glassAccelY + hOut.directGlassAccelY,
      gScale: _activeGScale,
    );

    _sloshAccum += _sim.sloshEnergy;
    _sloshSamples++;

    final geom = GlassPainter.buildGeometry(
      canvasSize: const Size(114.0, 114.0),
      shape: _level.cup,
      heightOccupancy: 0.48,
    );
    _particles.step(
      dt: dt,
      sim: _sim,
      spec: _level.drink,
      trayAngle: tray.angle,
      glassWidthPx: geom.baseWidthPx,
      rimHeightPx: geom.interiorHeightPx,
      floorY: 96.0,
    );

    final isFinishing = _distanceMeters >= _level.lengthMeters - 2.2;
    _camera.step(
      dt: dt,
      characterWorldX: _walkCycle.state.worldDistancePx,
      paceMultiplier: tray.paceMultiplier,
      sloshEnergy: _sim.sloshEnergy,
      isDelivery: isFinishing,
    );
    _ambient.step(dt, pace: tray.paceMultiplier);

    // Save 50% mid-course checkpoint cleanly once crossed with safe fill.
    if (_checkpoint == null &&
        _distanceMeters >= _level.lengthMeters * 0.5 &&
        _sim.remainingFraction > 0.25) {
      _checkpoint = _MidCourseCheckpoint(
        distanceMeters: _distanceMeters,
        elapsedSeconds: _elapsedSeconds,
        heights: Float64List.fromList(_sim.heights),
        foam: Float64List.fromList(_sim.foam),
        totalSpilled: _sim.totalSpilled,
        sloshAccum: _sloshAccum,
        sloshSamples: _sloshSamples,
        sneakySipCount: _hand.sneakySipCount,
      );
    }

    // Check comedic empty-spill fail or table delivery completion!
    if (_sim.remainingFraction <= LevelConfig.spillFailThreshold) {
      _finishRun(didSpillFail: true);
    } else if (_distanceMeters >= _level.lengthMeters) {
      _finishRun(didSpillFail: false);
    }
  }

  void _finishRun({required bool didSpillFail}) {
    _status = didSpillFail
        ? LevelRunStatus.spilledFail
        : LevelRunStatus.delivered;
    _finalScore = ScoringCalculator.compute(
      level: _level,
      remainingFraction: _sim.remainingFraction,
      spilledFraction: _sim.totalSpilled / math.max(1e-9, _sim.initialVolume),
      averageSloshEnergy:
          _sloshSamples > 0 ? (_sloshAccum / _sloshSamples) : 0.0,
      elapsedSeconds: _elapsedSeconds,
      sneakySipCount: _hand.sneakySipCount,
      winStreak: _winStreak,
      didSpillFail: didSpillFail,
    );
    unawaited(_wakelockToggler(false));
  }

  void _onRender(double alpha, double scaledFrameDt) {
    _renderTimeSeconds += scaledFrameDt;
    for (var i = 0; i < _sim.columns; i++) {
      _renderHeights[i] =
          _prevHeights[i] + (_sim.heights[i] - _prevHeights[i]) * alpha;
      _renderFoam[i] = _prevFoam[i] + (_sim.foam[i] - _prevFoam[i]) * alpha;
    }
    _renderTrayAngleRad =
        _prevTrayAngleRad + (_hand.state.angle - _prevTrayAngleRad) * alpha;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _loop.dispose();
    _shaderCache.dispose();
    _tiltSource.dispose();
    unawaited(_wakelockToggler(false));
    super.dispose();
  }
}
