import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../audio/audio_service.dart';
import '../audio/haptics_service.dart';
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
import '../sim/juice_state.dart';
import '../sim/liquid_sim.dart';
import '../sim/liquid_spec.dart';
import '../sim/perk_spec.dart';
import '../sim/stage_camera.dart';
import '../sim/tray_spec.dart';
import '../sim/walk_cycle.dart';

/// Runtime execution state of a playable level inside [LevelRunner].
enum LevelRunStatus {
  /// Actively walking & balancing toward customer table.
  playing,

  /// Set tray calmly onto a rest-stop table for 1 s resetting fatigue.
  resting,

  /// Dramatic 0.30x slow-mo push-in as the final drops spill over the rim.
  finalDrop,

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
/// [HandModel], [WalkCycle], [LiquidSim], [StageCamera], Perks, Juice
/// (`hit-stop`, `0.3x` final drop, trauma shake, vignette, captions, ghost trail),
/// [AudioService], [HapticsService], checkpoints, instant restarts, and scoring.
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
    LiquidSpec? drinkOverride,
    GlassShape? cupOverride,
    TraySpec tray = TraySpec.standard,
    PerkType perk = PerkType.none,
    AudioService? audioService,
    HapticsService? hapticsService,
    int winStreak = 0,
    bool autoStartBot = false,
    BotSkill botSkill = BotSkill.expert,
  }) : // ignore: prefer_initializing_formals
       _level = level,
       // ignore: prefer_initializing_formals
       _world = world,
       _wakelockToggler = wakelockToggler ?? _defaultLevelWakelock,
       _qualityTier = initialQualityTier ?? RenderQualityConfig.defaultQualityTier,
       _calibration = initialCalibration,
       _assist = initialAssist,
       _activeDrink = drinkOverride ?? level.drink,
       _activeCup = cupOverride ?? level.cup,
       _activeTray = tray,
       _equippedPerk = perk,
       _audio = audioService,
       _haptics = hapticsService,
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
  final AudioService? _audio;
  final HapticsService? _haptics;
  final HandModel _hand = HandModel(enableWalkingBob: false);
  final WalkCycle _walkCycle = WalkCycle();
  final StageCamera _camera = StageCamera();
  final BotPlayer _bot;
  final AmbientParticleSystem _ambient = AmbientParticleSystem();
  final LiquidShaderCache _shaderCache = LiquidShaderCache();
  final LiquidPainter _liquidPainter = LiquidPainter();
  final JuiceState _juice = JuiceState();
  late final ParticleSystem _particles = ParticleSystem(qualityTier: _qualityTier);
  late final GameLoop _loop;

  LevelSpec _level;
  WorldSpec _world;
  LiquidSpec _activeDrink;
  GlassShape _activeCup;
  TraySpec _activeTray;
  PerkType _equippedPerk;

  QualityTier _qualityTier;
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
  bool _isHeadlessRun = false;

  // One-use perk runtime state.
  bool _perkUsed = false;
  double _perkEffectRemainingSeconds = 0.0;
  double _coasterBudgetVolume = 0.0;
  double _coasterAbsorbedVolume = 0.0;
  double _coasterWindowSeconds = 0.0;
  bool _coasterTriggered = false;

  // Juice triggers cooldowns.
  double _spillJuiceCooldown = 0.0;

  // Pre-sized telemetry ring for Result slosh-over-time graph (zero allocs).
  final Float64List _sloshHistory = Float64List(UiConfig.sloshHistoryCapacity);
  final Float64List _spillMarkSeconds = Float64List(32);
  int _sloshHistoryCount = 0;
  int _spillMarkCount = 0;
  double _nextSloshSampleSec = 0.0;

  LevelScore? _finalScore;
  _MidCourseCheckpoint? _checkpoint;

  // --- Public getters ---
  LevelSpec get level => _level;
  WorldSpec get world => _world;
  LiquidSpec get activeDrink => _activeDrink;
  GlassShape get activeCup => _activeCup;
  GlassShapeSpec get activeCupSpec => GlassShapeSpec.forShape(_activeCup);
  TraySpec get activeTray => _activeTray;
  PerkType get equippedPerk => _equippedPerk;
  bool get isPerkUsed => _perkUsed;
  bool get isPerkEffectActive => _perkEffectRemainingSeconds > 0.0;
  double get perkEffectRemainingSeconds => _perkEffectRemainingSeconds;
  bool get canActivatePerk =>
      isPlaying &&
      !_perkUsed &&
      (_equippedPerk == PerkType.steadyHands ||
          _equippedPerk == PerkType.antiFoamPill);
  double get coasterAbsorbedFraction => _sim.initialVolume > 0.0
      ? (_coasterAbsorbedVolume / _sim.initialVolume).clamp(0.0, 1.0)
      : 0.0;
  bool get specialOrderMatched =>
      _level.specialOrderDrinkId != null &&
      _activeDrink.id == _level.specialOrderDrinkId;

  TiltSource get tiltSource => _tiltSource;
  QualityTier get qualityTier => _qualityTier;
  LevelRunStatus get status => _status;
  bool get isPlaying =>
      _status == LevelRunStatus.playing ||
      _status == LevelRunStatus.resting ||
      _status == LevelRunStatus.finalDrop;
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

  /// Fixed-buffer view of sampled slosh energies `[0..1]` for the current run.
  Float64List get sloshHistory => _sloshHistory;

  /// Valid entry count in [sloshHistory].
  int get sloshHistoryCount => _sloshHistoryCount;

  /// Fixed-buffer timestamps (seconds) when spills occurred during the run.
  Float64List get spillMarkSeconds => _spillMarkSeconds;

  /// Valid entry count in [spillMarkSeconds].
  int get spillMarkCount => _spillMarkCount;

  LiquidSim get sim => _sim;
  TrayState get trayState => _hand.state;
  WalkCycleState get walkState => _walkCycle.state;
  StageCameraState get cameraState => _camera.state;
  JuiceState get juice => _juice;
  double get effectiveCameraZoom => _camera.state.zoom + _juice.dramaticZoomBoost;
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
    remainingFraction: _sim.effectiveRemainingFraction,
  );

  CustomerReaction get customerReaction =>
      (_status == LevelRunStatus.spilledFail || _status == LevelRunStatus.finalDrop)
      ? CustomerReaction.furious
      : CustomerReaction.fromRemainingFraction(_sim.effectiveRemainingFraction);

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
      shape: _activeCup,
      spec: _activeDrink,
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
    _juice.reset();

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
    _spillJuiceCooldown = 0.0;
    _sloshHistoryCount = 0;
    _spillMarkCount = 0;
    _nextSloshSampleSec = 0.0;

    _perkUsed = false;
    _perkEffectRemainingSeconds = 0.0;
    _coasterTriggered = false;
    _coasterAbsorbedVolume = 0.0;
    _coasterWindowSeconds = 0.0;
    _coasterBudgetVolume = _equippedPerk == PerkType.coaster
        ? _sim.initialVolume * DrinkVarietyConfig.coasterMaxAbsorbFraction
        : 0.0;
  }

  /// Syncs assist/calibration, quality tier & haptic/audio toggles cleanly.
  void updatePlayerSettings({
    required CalibrationData calibration,
    required AssistSettings assist,
    QualityTier? qualityTier,
  }) {
    _calibration = calibration;
    _assist = assist;
    if (qualityTier != null && qualityTier != _qualityTier) {
      _qualityTier = qualityTier;
      _particles.qualityTier = qualityTier;
    }
  }

  /// Applies a chosen drink/cup/tray/perk loadout for the current level and resets.
  void configureLoadout({
    LiquidSpec? drinkOverride,
    GlassShape? cupOverride,
    TraySpec? tray,
    PerkType? perk,
  }) {
    if (drinkOverride != null || _level.allowDrinkChoice) {
      _activeDrink = drinkOverride ?? _level.drink;
    }
    _activeCup = cupOverride ?? _level.cup;
    if (tray != null) {
      _activeTray = tray;
    }
    if (perk != null) {
      _equippedPerk = perk;
    }
    _initLevelObjects();
    _audio?.startStageLoops(worldId: _world.id, drinkSpec: _activeDrink);
    _syncLoopTimeScale();
    if (_loop.isPaused) {
      _loop.resume();
    }
    notifyListeners();
  }

  /// Switches to a new [level], [world], and optional loadout (`< 1 s` transition).
  void loadLevel(
    LevelSpec nextLevel,
    WorldSpec nextWorld, {
    LiquidSpec? drinkOverride,
    GlassShape? cupOverride,
    TraySpec? tray,
    PerkType? perk,
    int? winStreak,
  }) {
    _level = nextLevel;
    _world = nextWorld;
    _activeDrink = (nextLevel.allowDrinkChoice && drinkOverride != null)
        ? drinkOverride
        : nextLevel.drink;
    _activeCup = cupOverride ?? nextLevel.cup;
    if (tray != null) {
      _activeTray = tray;
    }
    if (perk != null) {
      _equippedPerk = perk;
    }
    if (winStreak != null) {
      _winStreak = winStreak;
    }
    _initLevelObjects();
    _audio?.startStageLoops(worldId: _world.id, drinkSpec: _activeDrink);
    _audio?.setGameplayPaused(false);
    _syncLoopTimeScale();
    if (_loop.isPaused) {
      _loop.resume();
    }
    notifyListeners();
  }

  /// Starts sensor stream, shader compilation, wakelock, audio loops, and 120 Hz loop.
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
    _audio?.startStageLoops(worldId: _world.id, drinkSpec: _activeDrink);
    _loop.start();
    notifyListeners();
  }

  /// Instant restart (< 1 ms reset, zero async waits).
  void restart() {
    _initLevelObjects();
    _syncLoopTimeScale();
    _audio?.startStageLoops(worldId: _world.id, drinkSpec: _activeDrink);
    _audio?.setGameplayPaused(false);
    if (_loop.isPaused) {
      _loop.resume();
    }
    unawaited(_wakelockToggler(true));
    notifyListeners();
  }

  /// Triggers equipped one-use active perk (`Steady Hands` or `Anti-Foam Pill`).
  bool activatePerk() {
    if (!canActivatePerk) {
      return false;
    }
    _perkUsed = true;
    _audio?.playUiWhoosh();
    switch (_equippedPerk) {
      case PerkType.steadyHands:
        _perkEffectRemainingSeconds = DrinkVarietyConfig.steadyHandsDurationSeconds;
        _syncLoopTimeScale();
        _juice.spawnCaption('Steady, steady...', mood: CaptionMood.perk);
        break;
      case PerkType.antiFoamPill:
        _perkEffectRemainingSeconds = DrinkVarietyConfig.antiFoamDurationSeconds;
        _sim.clearFoam();
        _sim.foamSuppressionMultiplier = DrinkVarietyConfig.antiFoamGainMultiplier;
        _juice.spawnCaption('Foam cleared!', mood: CaptionMood.perk);
        break;
      case PerkType.coaster:
      case PerkType.none:
        return false;
    }
    notifyListeners();
    return true;
  }

  /// Restores the mid-course 50% checkpoint (if reached) for fast retry.
  void retryFromCheckpoint() {
    final cp = _checkpoint;
    if (cp == null) {
      restart();
      return;
    }
    _sim = LiquidSim.fromShape(
      shape: _activeCup,
      spec: _activeDrink,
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
    _juice.reset();
    _distanceMeters = cp.distanceMeters;
    _elapsedSeconds = cp.elapsedSeconds;
    _sloshAccum = cp.sloshAccum;
    _sloshSamples = cp.sloshSamples;
    _status = LevelRunStatus.playing;
    _finalScore = null;
    _syncLoopTimeScale();
    if (_loop.isPaused) {
      _loop.resume();
    }
    notifyListeners();
  }

  /// Pauses simulation, releases wakelock, and pauses stage audio/haptics.
  void pause() {
    if (!isPlaying) {
      return;
    }
    _status = LevelRunStatus.paused;
    _loop.pause();
    _haptics?.cancelAll();
    _audio?.setGameplayPaused(true);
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
    _audio?.setGameplayPaused(false);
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
    _juice.spawnMoodCaption(CaptionMood.praise);
    _audio?.playUiPop();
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
    if (event is KeyDownEvent) {
      if (event.logicalKey == LogicalKeyboardKey.space) {
        if (alignedRestStop != null) {
          activateRestStop();
          return;
        }
        if (_status == LevelRunStatus.spilledFail ||
            _status == LevelRunStatus.delivered) {
          restart();
          return;
        }
      } else if (event.logicalKey == LogicalKeyboardKey.keyP) {
        activatePerk();
        return;
      }
    }
    _debugTilt?.handleKeyEvent(event);
  }

  /// Deterministic headless runner for unit tests & bot difficulty validation.
  @visibleForTesting
  LevelScore runHeadlessWithBot({
    required BotSkill skill,
    double maxSeconds = 90.0,
    double dt = 1.0 / 120.0,
    bool activatePerkAtStart = false,
  }) {
    _isHeadlessRun = true;
    _botEnabled = true;
    _bot.skill = skill;
    restart();
    if (activatePerkAtStart) {
      activatePerk();
    }

    final maxSteps = (maxSeconds / dt).ceil();
    for (var s = 0; s < maxSteps; s++) {
      if (!isPlaying) {
        break;
      }
      _onSimStep(dt);
      _juice.stepRealFrame(
        rawDt: dt,
        remainingFraction: _sim.effectiveRemainingFraction,
        nearRimRatio: _sim.nearRimRatio,
        trayAngleRad: _hand.state.angle,
        isPlaying: _status == LevelRunStatus.playing,
      );
    }
    _onRender(1.0, dt);
    _isHeadlessRun = false;

    return _finalScore ?? _computeCurrentScore(didSpillFail: _status == LevelRunStatus.spilledFail);
  }

  /// Manual deterministic real-time + sim advance for interactive integration tests.
  @visibleForTesting
  void stepManualForTest(double dt) {
    _onSimStep(dt);
    _onRender(1.0, dt);
  }

  void _syncLoopTimeScale() {
    if (_status == LevelRunStatus.finalDrop || _juice.isInFinalDropSlowMo) {
      _loop.timeScale = JuiceState.finalDropTimeScale;
    } else if (_perkEffectRemainingSeconds > 0.0 &&
        _equippedPerk == PerkType.steadyHands) {
      _loop.timeScale = DrinkVarietyConfig.steadyHandsTimeScale;
    } else {
      _loop.timeScale = GameLoopConfig.defaultTimeScale;
    }
  }

  void _onSimStep(double dt) {
    if (_perkEffectRemainingSeconds > 0.0) {
      _perkEffectRemainingSeconds = math.max(0.0, _perkEffectRemainingSeconds - dt);
      if (_perkEffectRemainingSeconds == 0.0) {
        if (_equippedPerk == PerkType.antiFoamPill) {
          _sim.foamSuppressionMultiplier = 1.0;
        }
        _syncLoopTimeScale();
      }
    }

    if (_coasterWindowSeconds > 0.0) {
      _coasterWindowSeconds = math.max(0.0, _coasterWindowSeconds - dt);
      if (_coasterWindowSeconds == 0.0 && _coasterBudgetVolume > 0.0) {
        // First spill burst ended — lock remaining Coaster budget (one use per level!).
        _coasterBudgetVolume = 0.0;
        _perkUsed = true;
      }
    }

    // Freeze physics cleanly for 60 ms hit-stop impact frames during interactive play.
    if (!_isHeadlessRun && _juice.isInHitStop) {
      return;
    }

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
        tray: _activeTray,
        armLengthEffect: activeCupSpec.armLengthEffect,
        bypassDeadZoneAndAssist: true,
      );
      _sim.step(dt: dt, trayAngle: 0.0, gScale: LiquidSimConfig.defaultGScale);
      if (_restTimerSeconds <= 0.0) {
        _restTimerSeconds = 0.0;
        _status = LevelRunStatus.playing;
      }
      return;
    }

    if (_status == LevelRunStatus.finalDrop) {
      // Liquid & particles continue slow-motion splatter during camera push-in.
      final tray = _hand.step(
        dt: dt,
        rawRollRad: _hand.state.playerAngle,
        tray: _activeTray,
        armLengthEffect: activeCupSpec.armLengthEffect,
        bypassDeadZoneAndAssist: true,
      );
      _sim.step(
        dt: dt,
        trayAngle: tray.angle,
        glassAccelX: tray.glassAccelX,
        glassAccelY: tray.glassAccelY,
        gScale: _activeGScale,
      );
      final geom = GlassPainter.buildGeometry(
        canvasSize: const Size(114.0, 114.0),
        shape: _activeCup,
        heightOccupancy: 0.48,
      );
      _particles.step(
        dt: dt,
        sim: _sim,
        spec: _activeDrink,
        trayAngle: tray.angle,
        glassWidthPx: geom.baseWidthPx,
        rimHeightPx: geom.interiorHeightPx,
        floorY: 96.0,
      );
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
      tray: _activeTray,
      armLengthEffect: activeCupSpec.armLengthEffect,
      bypassDeadZoneAndAssist: bypassDeadZone,
      emergencySipHeld: _emergencySipHeld,
      liquidSim: _sim,
    );

    final speedMetersPerSec =
        _level.baseSpeed * tray.paceMultiplier * PaceConfig.baseWalkSpeedMetersPerSec;
    final deltaMeters = dt * speedMetersPerSec;
    _distanceMeters = math.min(_level.lengthMeters, _distanceMeters + deltaMeters);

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
      _hand.applyImpulse(hOut.impulseTorque, assist: _assist, tray: _activeTray);
      if (hOut.impulseTorque.abs() > 1.2) {
        _juice.addTrauma(0.24);
      }
    }
    if (hOut.lateralForce != 0.0) {
      _hand.applyForce(hOut.lateralForce, assist: _assist, tray: _activeTray);
      if (hOut.lateralForce.abs() > 2.2) {
        _juice.addTrauma(0.22);
      }
    }
    if (hOut.verticalJolt != 0.0) {
      _hand.applyVerticalJolt(hOut.verticalJolt, assist: _assist, tray: _activeTray);
      if (hOut.verticalJolt.abs() > 3.5) {
        _juice.addTrauma(0.26);
      }
    }
    _hand.setContinuous(hOut.continuousTorque);

    // Synchronized footfall impulse, sound, and optional subtle haptic tick.
    final footfall = _walkCycle.step(
      dt: dt,
      paceMultiplier: _level.baseSpeed * tray.paceMultiplier,
      isWalking: _distanceMeters < _level.lengthMeters,
    );
    if (footfall != null) {
      _hand.applyVerticalJolt(
        footfall.impulseMagnitude,
        assist: _assist,
        tray: _activeTray,
      );
      _audio?.playFootstep(_world.groundType, speedMultiplier: tray.paceMultiplier);
      _haptics?.onFootstep();
    }

    final prevSpilled = _sim.totalSpilled;
    _sim.step(
      dt: dt,
      trayAngle: tray.angle,
      glassAccelX: tray.glassAccelX + hOut.directGlassAccelX,
      glassAccelY: tray.glassAccelY + hOut.directGlassAccelY,
      gScale: _activeGScale,
    );

    // Coaster one-use protection: absorbs first spill event/burst up to 5% fill!
    final deltaSpilled = _sim.totalSpilled - prevSpilled;
    if (deltaSpilled > 0.0 &&
        _equippedPerk == PerkType.coaster &&
        _coasterBudgetVolume > 0.0) {
      if (!_coasterTriggered) {
        _coasterTriggered = true;
        _coasterWindowSeconds = 0.25;
        _perkUsed = true;
        _juice.spawnCaption('COASTER SAVED!', mood: CaptionMood.perk);
        _audio?.playUiPop();
      }
      final absorbed = _sim.absorbSpilledVolume(
        math.min(deltaSpilled, _coasterBudgetVolume),
      );
      _coasterAbsorbedVolume += absorbed;
      _coasterBudgetVolume = math.max(0.0, _coasterBudgetVolume - absorbed);
    }

    // Audio / Haptics / Juice reactions on spill or clink or cherry fall.
    final unblockedDeltaSpill = _sim.totalSpilled - prevSpilled;
    if (unblockedDeltaSpill > 0.0) {
      if (_spillMarkCount < _spillMarkSeconds.length &&
          (_spillMarkCount == 0 ||
              _elapsedSeconds - _spillMarkSeconds[_spillMarkCount - 1] >=
                  0.35)) {
        _spillMarkSeconds[_spillMarkCount++] = _elapsedSeconds;
      }
      _haptics?.onSpillStart();
      _audio?.playSpillSplash(
        intensity: (unblockedDeltaSpill / math.max(1e-7, _sim.initialVolume) * 18.0)
            .clamp(0.4, 1.0),
      );
      if (_sim.spillEventCount > 0) {
        _audio?.playDropletPlink(intensity: 0.9);
      }
      if (_spillJuiceCooldown <= 0.0) {
        _spillJuiceCooldown = 0.42;
        _juice.triggerSpillHitStop();
      }
    }

    if (_sim.iceSim.clinkCountThisStep > 0) {
      _audio?.playGlassClink(
        intensity: _sim.iceSim.clinkEventAt(0).intensity,
      );
      _juice.addTrauma(0.06);
    }

    if (_sim.cherryDroppedThisStep) {
      if (_spillMarkCount < _spillMarkSeconds.length) {
        _spillMarkSeconds[_spillMarkCount++] = _elapsedSeconds;
      }
      _haptics?.onSpillStart();
      _audio?.playSpillSplash(intensity: 0.7);
      _juice.addTrauma(0.40);
      _juice.spawnCaption('Bye cherry! (-8%)', mood: CaptionMood.spill);
    }

    _sloshAccum += _sim.sloshEnergy;
    _sloshSamples++;
    if (_elapsedSeconds >= _nextSloshSampleSec) {
      _nextSloshSampleSec += UiConfig.sloshSampleIntervalSeconds;
      if (_sloshHistoryCount < _sloshHistory.length) {
        _sloshHistory[_sloshHistoryCount++] = _sim.sloshEnergy.clamp(0.0, 1.0);
      }
    }

    final geom = GlassPainter.buildGeometry(
      canvasSize: const Size(114.0, 114.0),
      shape: _activeCup,
      heightOccupancy: 0.48,
    );
    _particles.step(
      dt: dt,
      sim: _sim,
      spec: _activeDrink,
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
        _sim.effectiveRemainingFraction > 0.25) {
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
      if (_isHeadlessRun) {
        _finishRun(didSpillFail: true);
      } else {
        _status = LevelRunStatus.finalDrop;
        _juice.startFinalDropSlowMo();
        _syncLoopTimeScale();
        _audio?.playFailSweep();
        _haptics?.onSpillStart();
      }
    } else if (_distanceMeters >= _level.lengthMeters) {
      _finishRun(didSpillFail: false);
    }
  }

  LevelScore _computeCurrentScore({required bool didSpillFail}) {
    final avgSlosh = _sloshSamples > 0 ? (_sloshAccum / _sloshSamples) : 0.0;
    final spilledFrac =
        _sim.totalSpilled / math.max(1e-9, _sim.initialVolume);
    return ScoringCalculator.compute(
      level: _level,
      remainingFraction: _sim.remainingFraction,
      spilledFraction: spilledFrac,
      averageSloshEnergy: avgSlosh,
      elapsedSeconds: _elapsedSeconds,
      sneakySipCount: _hand.sneakySipCount,
      winStreak: _winStreak,
      didSpillFail: didSpillFail,
      cherryPenaltyFraction: _sim.cherryPenaltyFraction,
      cupTipMultiplier: activeCupSpec.tipMultiplier,
      specialOrderMatched: specialOrderMatched,
      coasterAbsorbedFraction: coasterAbsorbedFraction,
    );
  }

  void _finishRun({required bool didSpillFail}) {
    _status = didSpillFail
        ? LevelRunStatus.spilledFail
        : LevelRunStatus.delivered;
    _loop.timeScale = GameLoopConfig.defaultTimeScale;
    _finalScore = _computeCurrentScore(didSpillFail: didSpillFail);

    if (didSpillFail) {
      _audio?.playFailSweep();
      _haptics?.cancelAll();
    } else {
      _audio?.playSuccessArpeggio();
      _haptics?.onDeliverySuccess();
      if (_finalScore!.stars == 3) {
        _juice.spawnCaption('Safi sana! 3★', mood: CaptionMood.praise);
      }
    }
    unawaited(_wakelockToggler(false));
  }

  void _onRender(double alpha, double scaledFrameDt) {
    final scale = _loop.timeScale > 0.05 ? _loop.timeScale : 1.0;
    final rawFrameDt = (scaledFrameDt / scale).clamp(0.0, 0.05);
    _renderTimeSeconds += scaledFrameDt;

    if (_spillJuiceCooldown > 0.0) {
      _spillJuiceCooldown = math.max(0.0, _spillJuiceCooldown - rawFrameDt);
    }

    for (var i = 0; i < _sim.columns; i++) {
      _renderHeights[i] =
          _prevHeights[i] + (_sim.heights[i] - _prevHeights[i]) * alpha;
      _renderFoam[i] = _prevFoam[i] + (_sim.foam[i] - _prevFoam[i]) * alpha;
    }
    _renderTrayAngleRad =
        _prevTrayAngleRad + (_hand.state.angle - _prevTrayAngleRad) * alpha;

    final finishedFinalDrop = _juice.stepRealFrame(
      rawDt: rawFrameDt > 0.0 ? rawFrameDt : GameLoopConfig.fixedDtSeconds,
      remainingFraction: _sim.effectiveRemainingFraction,
      nearRimRatio: _sim.nearRimRatio,
      trayAngleRad: _renderTrayAngleRad,
      isPlaying: isPlaying,
    );

    if (finishedFinalDrop && _status == LevelRunStatus.finalDrop) {
      _finishRun(didSpillFail: true);
    }

    _haptics?.updateFromSim(
      dt: rawFrameDt > 0.0 ? rawFrameDt : GameLoopConfig.fixedDtSeconds,
      sloshEnergy: _sim.sloshEnergy,
      nearRimRatio: _sim.nearRimRatio,
      isActiveGameplay: isPlaying && !_isHeadlessRun,
    );
    _audio?.updatePerFrame(
      dt: rawFrameDt > 0.0 ? rawFrameDt : GameLoopConfig.fixedDtSeconds,
      sloshEnergy: _sim.sloshEnergy,
      trayAngularVelRadPerSec: _hand.state.angularVel,
      timeScale: _loop.timeScale,
      isActiveGameplay: isPlaying && !_isHeadlessRun,
    );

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
    _audio?.stopStageLoops(stopMusic: false);
    _haptics?.cancelAll();
    unawaited(_wakelockToggler(false));
    super.dispose();
  }
}
