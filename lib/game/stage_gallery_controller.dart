import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/config.dart';
import '../core/game_loop.dart';
import '../core/tilt_source.dart';
import '../data/world_spec.dart';
import '../render/customer_painter.dart';
import '../render/glass_painter.dart';
import '../render/liquid_painter.dart';
import '../render/particles.dart';
import '../render/stage_painter.dart';
import '../sim/bot_player.dart';
import '../sim/character_state.dart';
import '../sim/hand_model.dart';
import '../sim/liquid_sim.dart';
import '../sim/liquid_spec.dart';
import '../sim/stage_camera.dart';
import '../sim/walk_cycle.dart';

/// Platform wakelock toggle signature for Stage Lab testability.
typedef StageWakelockToggler = Future<void> Function(bool enable);

Future<void> _defaultStageWakelock(bool enable) async {
  try {
    await WakelockPlus.toggle(enable: enable);
  } catch (_) {
    // Ignore desktop/headless platforms.
  }
}

/// Interactive dev stage controller tying together real world JSON specs,
/// parallax rendering layers, [WalkCycle] footfall impulses, [HandModel],
/// [LiquidSim], [BotPlayer], [StageCamera], [WaiterExpression], and
/// [CustomerReaction] previews.
class StageGalleryController extends ChangeNotifier {
  /// Creates a Stage Lab controller with optional injected worlds/tilt for tests.
  StageGalleryController({
    List<WorldSpec>? initialWorlds,
    TiltSource? tiltSource,
    StageWakelockToggler? wakelockToggler,
    TickerFactory? tickerFactory,
    QualityTier? initialQualityTier,
    CalibrationData initialCalibration = CalibrationData.identity,
    AssistSettings initialAssist = const AssistSettings(),
  }) : _wakelockToggler = wakelockToggler ?? _defaultStageWakelock,
       _qualityTier = initialQualityTier ?? RenderQualityConfig.defaultQualityTier,
       _calibration = initialCalibration,
       _assist = initialAssist {
    _tiltSource =
        tiltSource ??
        createTiltSource(
          onFallbackActivated: (_) {
            if (!_disposed) {
              notifyListeners();
            }
          },
        );
    if (initialWorlds != null && initialWorlds.isNotEmpty) {
      _worlds = List<WorldSpec>.unmodifiable(initialWorlds);
    }
    _initSimForCurrentWorld();
    _loop = GameLoop(
      onSimStep: _onSimStep,
      onRender: _onRender,
      tickerFactory: tickerFactory,
    );
  }

  late final TiltSource _tiltSource;
  final StageWakelockToggler _wakelockToggler;
  final HandModel _hand = HandModel(enableWalkingBob: false);
  final WalkCycle _walkCycle = WalkCycle();
  final StageCamera _camera = StageCamera();
  final BotPlayer _bot = BotPlayer(skill: BotSkill.expert);
  final AmbientParticleSystem _ambient = AmbientParticleSystem();
  final LiquidShaderCache _shaderCache = LiquidShaderCache();
  final LiquidPainter _liquidPainter = LiquidPainter();
  late final ParticleSystem _particles = ParticleSystem(qualityTier: _qualityTier);
  late final GameLoop _loop;

  List<WorldSpec> _worlds = _fallbackWorlds;
  int _worldIndex = 0;
  int _skinIndex = 0;
  CustomerArchetype _customerArchetype = CustomerArchetype.patientMzee;
  WaiterExpression? _expressionOverride;
  CustomerReaction? _reactionOverride;
  QualityTier _qualityTier;

  CalibrationData _calibration;
  AssistSettings _assist;

  late LiquidSim _sim;
  late Float64List _prevHeights;
  late Float64List _renderHeights;
  late Float64List _prevFoam;
  late Float64List _renderFoam;

  double _renderTrayAngleRad = 0.0;
  double _prevTrayAngleRad = 0.0;
  double _currentAlpha = 0.0;

  bool _botWalkEnabled = true;
  bool _isWalking = true;
  bool _isScripted30sWalk = true;
  double _walkElapsedSeconds = 0.0;
  double _totalWalkTrackPx =
      StageConfig.world1WalkDurationSeconds * StageConfig.baseWalkPixelsPerSec;
  double _elapsedRenderSeconds = 0.0;
  bool _disposed = false;

  final Map<QualityTier, double> _tierBenchMs = <QualityTier, double>{};

  // --- Public getters ---
  TiltSource get tiltSource => _tiltSource;
  List<WorldSpec> get worlds => _worlds;
  WorldSpec get currentWorld => _worlds[_worldIndex];
  int get worldIndex => _worldIndex;
  QualityTier get qualityTier => _qualityTier;
  bool get isShaderActive => _shaderCache.isReady;
  bool get isDebugSource => _tiltSource.isDebug;
  bool get isPaused => _loop.isPaused;
  bool get isBotWalkEnabled => _botWalkEnabled;
  bool get isScripted30sWalk => _isWalking && _isScripted30sWalk;
  double get walkElapsedSeconds => _walkElapsedSeconds;
  double get walkProgress =>
      (_walkElapsedSeconds / StageConfig.world1WalkDurationSeconds).clamp(0.0, 1.0);
  double get timeSeconds => _elapsedRenderSeconds;

  WaiterOutfitSkin get currentSkin => WaiterOutfitSkin.presets[_skinIndex];
  WaiterExpression? get expressionOverride => _expressionOverride;
  WaiterExpression get effectiveExpression =>
      _expressionOverride ??
      WaiterExpression.fromTelemetry(
        sloshEnergy: _sim.sloshEnergy,
        nearRimRatio: _sim.nearRimRatio,
        remainingFraction: _sim.remainingFraction,
      );

  CustomerArchetype get customerArchetype => _customerArchetype;
  CustomerReaction? get reactionOverride => _reactionOverride;
  CustomerReaction get effectiveReaction =>
      _reactionOverride ??
      CustomerReaction.fromRemainingFraction(_sim.remainingFraction);

  WalkCycleState get walkState => _walkCycle.state;
  StageCameraState get cameraState => _camera.state;
  TrayState get trayState => _hand.state;
  LiquidSim get sim => _sim;
  LiquidSpec get drinkSpec => currentWorld.defaultDrink;
  GlassShape get glassShape => currentWorld.defaultShape;
  Float64List get renderHeights => _renderHeights;
  Float64List get renderFoam => _renderFoam;
  double get renderTrayAngleRad => _renderTrayAngleRad;
  LiquidPainter get liquidPainter => _liquidPainter;
  LiquidShaderCache get shaderCache => _shaderCache;
  ParticleSystem get particles => _particles;
  AmbientParticleSystem get ambientSystem => _ambient;

  double get customerDistancePx {
    final remainingTrack = _totalWalkTrackPx - _walkCycle.state.worldDistancePx;
    return math.max(92.0, remainingTrack);
  }

  bool get isAtDelivery =>
      _walkElapsedSeconds >= StageConfig.world1WalkDurationSeconds ||
      _walkCycle.state.worldDistancePx >= _totalWalkTrackPx - 92.0;

  Map<QualityTier, double> get tierBenchmarkMs =>
      Map<QualityTier, double>.unmodifiable(_tierBenchMs);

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

  /// Syncs assist/calibration from settings without rebuilding sim state.
  void updatePlayerSettings({
    required CalibrationData calibration,
    required AssistSettings assist,
  }) {
    _calibration = calibration;
    _assist = assist;
  }

  /// Loads JSON worlds from assets, initializes shader cache, and starts loop.
  Future<void> start({AssetBundle? assetBundle}) async {
    await _loadWorldsFromAssets(assetBundle: assetBundle);
    if (_disposed) {
      return;
    }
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
    runWorld1TierBenchmark();
    notifyListeners();
  }

  Future<void> _loadWorldsFromAssets({AssetBundle? assetBundle}) async {
    if (!identical(_worlds, _fallbackWorlds)) {
      return;
    }
    try {
      final loaded = await WorldCatalog.loadAll(bundle: assetBundle);
      if (loaded.isNotEmpty && !_disposed) {
        _worlds = loaded;
        _customerArchetype = currentWorld.defaultCustomer;
        _initSimForCurrentWorld();
      }
    } catch (_) {
      // Fallback defaults stay valid in isolated widget tests without assets.
    }
  }

  void _initSimForCurrentWorld() {
    final world = currentWorld;
    _sim = LiquidSim.fromShape(
      shape: world.defaultShape,
      spec: world.defaultDrink,
      qualityTier: _qualityTier,
      initialFillFraction: 0.85,
    );
    _prevHeights = Float64List.fromList(_sim.heights);
    _renderHeights = Float64List.fromList(_sim.heights);
    _prevFoam = Float64List.fromList(_sim.foam);
    _renderFoam = Float64List.fromList(_sim.foam);
    _hand.reset();
    _bot.reset();
    _walkCycle.reset();
    _camera.reset(characterWorldX: 0.0);
    _particles.qualityTier = _qualityTier;
    _particles.clear();
    _renderTrayAngleRad = 0.0;
    _prevTrayAngleRad = 0.0;
    _walkElapsedSeconds = 0.0;
    _totalWalkTrackPx =
        StageConfig.world1WalkDurationSeconds * StageConfig.baseWalkPixelsPerSec;
  }

  /// Switches stage to world index [index] and updates customer, drink, and cup.
  void selectWorld(int index) {
    final clamped = index.clamp(0, _worlds.length - 1);
    if (clamped == _worldIndex) {
      return;
    }
    _worldIndex = clamped;
    _customerArchetype = currentWorld.defaultCustomer;
    _initSimForCurrentWorld();
    notifyListeners();
  }

  /// Cycles through available waiter outfit color skins.
  void cycleSkin() {
    _skinIndex = (_skinIndex + 1) % WaiterOutfitSkin.presets.length;
    notifyListeners();
  }

  /// Overrides Baraka's expression (`null` = automatic live telemetry mode).
  void setExpressionOverride(WaiterExpression? expr) {
    _expressionOverride = expr;
    notifyListeners();
  }

  /// Selects a customer archetype for delivery & gallery preview.
  void selectCustomer(CustomerArchetype archetype) {
    _customerArchetype = archetype;
    notifyListeners();
  }

  /// Overrides customer reaction (`null` = live reaction from remaining fraction).
  void setReactionOverride(CustomerReaction? reaction) {
    _reactionOverride = reaction;
    notifyListeners();
  }

  /// Changes rendering quality tier and updates simulation columns + pools.
  void selectQualityTier(QualityTier tier) {
    if (_qualityTier == tier) {
      return;
    }
    _qualityTier = tier;
    _initSimForCurrentWorld();
    runWorld1TierBenchmark();
    notifyListeners();
  }

  /// Toggles automatic Bot balance vs manual debug/sensor tilt.
  void toggleBotWalk() {
    _botWalkEnabled = !_botWalkEnabled;
    notifyListeners();
  }

  /// Restarts a clean 30-second walk in World 1 (`Mama's Chai Stall`) with the real sim.
  void restartWorld1Walk30s() {
    _worldIndex = 0;
    _customerArchetype = currentWorld.defaultCustomer;
    _isScripted30sWalk = true;
    _isWalking = true;
    _botWalkEnabled = true;
    _initSimForCurrentWorld();
    notifyListeners();
  }

  /// Triggers an immediate disturbance bump while walking.
  void triggerBump() {
    _hand.applyVerticalJolt(14.0, assist: _assist);
    _hand.applyImpulse(1.35, assist: _assist);
    notifyListeners();
  }

  void togglePause() {
    if (_loop.isPaused) {
      _loop.resume();
    } else {
      _loop.pause();
    }
    notifyListeners();
  }

  void handleKeyEvent(KeyEvent event) => _debugTilt?.handleKeyEvent(event);
  void setDebugRoll(double roll) => _debugTilt?.setRoll(roll);
  void setDebugPitch(double pitch) => _debugTilt?.setPitch(pitch);
  void resetTilt() => _debugTilt?.reset();

  void _onSimStep(double dt) {
    _debugTilt?.step(dt);
    for (var i = 0; i < _sim.columns; i++) {
      _prevHeights[i] = _sim.heights[i];
      _prevFoam[i] = _sim.foam[i];
    }
    _prevTrayAngleRad = _hand.state.angle;

    final double rollInput;
    final double pitchInput;
    final bool bypass;
    if (_botWalkEnabled) {
      rollInput = _bot.step(dt: dt, trayState: _hand.state);
      pitchInput = 0.0; // steady 1.0x walk
      bypass = true;
    } else {
      final sample = _tiltSource.currentSample;
      rollInput = sample.rollRad;
      pitchInput = sample.pitchRad;
      bypass = false;
    }

    final tray = _hand.step(
      dt: dt,
      rawRollRad: rollInput,
      rawPitchRad: pitchInput,
      isDebugSource: _tiltSource.isDebug || _botWalkEnabled,
      calibration: _calibration,
      assist: _assist,
      bypassDeadZoneAndAssist: bypass,
    );

    if (_isScripted30sWalk && _isWalking) {
      _walkElapsedSeconds += dt;
      if (_walkElapsedSeconds >= StageConfig.world1WalkDurationSeconds ||
          isAtDelivery) {
        _walkElapsedSeconds = StageConfig.world1WalkDurationSeconds;
        _isWalking = false;
      }
    }

    // Advance walk phase and emit synchronized speed-scaled vertical footfall impulse!
    final footfall = _walkCycle.step(
      dt: dt,
      paceMultiplier: tray.paceMultiplier,
      isWalking: _isWalking && !isAtDelivery,
    );
    if (footfall != null) {
      _hand.applyVerticalJolt(footfall.impulseMagnitude, assist: _assist);
    }

    _sim.step(
      dt: dt,
      trayAngle: tray.angle,
      glassAccelX: tray.glassAccelX,
      glassAccelY: tray.glassAccelY,
    );

    final geom = GlassPainter.buildGeometry(
      canvasSize: const Size(138.0, 138.0),
      shape: currentWorld.defaultShape,
      heightOccupancy: 0.48,
    );
    _particles.step(
      dt: dt,
      sim: _sim,
      spec: currentWorld.defaultDrink,
      trayAngle: tray.angle,
      glassWidthPx: geom.baseWidthPx,
      rimHeightPx: geom.interiorHeightPx,
      floorY: 96.0,
    );

    _camera.step(
      dt: dt,
      characterWorldX: _walkCycle.state.worldDistancePx,
      paceMultiplier: _isWalking ? tray.paceMultiplier : 0.0,
      sloshEnergy: _sim.sloshEnergy,
      isDelivery: isAtDelivery,
    );

    _ambient.step(
      dt,
      pace: _isWalking ? tray.paceMultiplier : 0.25,
    );
  }

  void _onRender(double alpha, double scaledFrameDt) {
    _currentAlpha = alpha.clamp(0.0, 1.0);
    _elapsedRenderSeconds += GameLoopConfig.fixedDtSeconds;

    for (var i = 0; i < _sim.columns; i++) {
      _renderHeights[i] =
          _prevHeights[i] + (_sim.heights[i] - _prevHeights[i]) * _currentAlpha;
      _renderFoam[i] =
          _prevFoam[i] + (_sim.foam[i] - _prevFoam[i]) * _currentAlpha;
    }
    _renderTrayAngleRad =
        _prevTrayAngleRad +
        (_hand.state.angle - _prevTrayAngleRad) * _currentAlpha;

    notifyListeners();
  }

  /// Advances the full stage + character + sim pipeline manually for deterministic
  /// tests (e.g. hardcoded 30-second walk in World 1).
  @visibleForTesting
  void stepManualSeconds(double totalSeconds, {double dt = 1.0 / 120.0}) {
    final steps = (totalSeconds / dt).round();
    for (var i = 0; i < steps; i++) {
      _onSimStep(dt);
    }
    _onRender(1.0, dt);
  }

  /// Measures World 1 frame paint timing (sky + 4 parallax layers + ground +
  /// waiter + glass + customer + ambient particles) across every [QualityTier].
  Map<QualityTier, double> runWorld1TierBenchmark({int framesPerTier = 24}) {
    final world1 = _worlds.first;
    const stageSize = Size(412.0, 360.0);

    for (final tier in QualityTier.values) {
      final sim = LiquidSim.fromShape(
        shape: world1.defaultShape,
        spec: world1.defaultDrink,
        qualityTier: tier,
        initialFillFraction: 0.85,
      );
      final particles = ParticleSystem(qualityTier: tier);
      final ambient = AmbientParticleSystem();
      final backdropPainter = StageBackdropPainter(world: world1);
      final parallaxPainters = world1.layers
          .map(
            (l) => ParallaxLayerPainter(
              layer: l,
              inkArgb: world1.palette.inkArgb,
              cameraWorldX: 420.0,
            ),
          )
          .toList(growable: false);
      final groundPainter = StageGroundPainter(
        groundType: world1.groundType,
        palette: world1.palette,
        cameraWorldX: 420.0,
      );
      final foregroundPainter = StageForegroundPainter(
        walk: const WalkCycleState(
          walkPhase: 0.12,
          worldDistancePx: 420.0,
          stepCount: 8,
          hipBobPx: -2.0,
          squashX: 1.02,
          squashY: 0.98,
          footImpactPulse: 0.4,
        ),
        trayAngleRad: 0.04,
        expression: WaiterExpression.calm,
        skin: WaiterOutfitSkin.classicChai,
        glassShape: world1.defaultShape,
        liquidSpec: world1.defaultDrink,
        heights: sim.heights,
        foam: sim.foam,
        sloshEnergy: sim.sloshEnergy,
        nearRimRatio: sim.nearRimRatio,
        totalSpilled: sim.totalSpilled,
        rimVolume: sim.rimVolume,
        timeSeconds: 1.5,
        qualityTier: tier,
        liquidPainter: _liquidPainter,
        shaderCache: _shaderCache,
        particles: particles,
        customerArchetype: world1.defaultCustomer,
        customerReaction: CustomerReaction.delighted,
        characterScreenOffsetX: 0.0,
        customerDistancePx: 140.0,
      );
      final ambientPainter = AmbientParticlePainter(
        system: ambient,
        type: world1.ambientParticle,
        palette: world1.palette,
        qualityTier: tier,
        timeSeconds: 1.5,
      );

      // Warmup frame.
      {
        final rec = ui.PictureRecorder();
        final c = Canvas(rec, Offset.zero & stageSize);
        backdropPainter.paint(c, stageSize);
        for (final p in parallaxPainters) {
          p.paint(c, stageSize);
        }
        groundPainter.paint(c, stageSize);
        foregroundPainter.paint(c, stageSize);
        ambientPainter.paint(c, stageSize);
        rec.endRecording().dispose();
      }

      final sw = Stopwatch()..start();
      for (var f = 0; f < framesPerTier; f++) {
        final rec = ui.PictureRecorder();
        final c = Canvas(rec, Offset.zero & stageSize);
        backdropPainter.paint(c, stageSize);
        for (final p in parallaxPainters) {
          p.paint(c, stageSize);
        }
        groundPainter.paint(c, stageSize);
        foregroundPainter.paint(c, stageSize);
        ambientPainter.paint(c, stageSize);
        rec.endRecording().dispose();
      }
      sw.stop();

      final avgMs = sw.elapsedMicroseconds / framesPerTier / 1000.0;
      _tierBenchMs[tier] = avgMs;
      developer.log(
        'World 1 frame paint timing [${tier.name}]: '
        '${avgMs.toStringAsFixed(3)} ms/frame',
        name: 'dont_spill.stage',
      );
    }

    return tierBenchmarkMs;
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

  /// Fallback World 1 definition matching `assets/worlds/mama_chai_stall.json`.
  static final List<WorldSpec> _fallbackWorlds = <WorldSpec>[
    WorldSpec.fromJsonString('''
{
  "id": "mama_chai_stall",
  "worldNumber": 1,
  "name": "Mama's Chai Stall",
  "subtitle": "Sunlit Nairobi sidewalks, street awnings & morning dust",
  "defaultDrinkId": "chai",
  "defaultShapeId": "tallGlass",
  "defaultCustomer": "patientMzee",
  "groundType": "sidewalk",
  "ambientParticle": "dust",
  "palette": {
    "skyTop": "#7FD6DE",
    "skyBottom": "#FFF5DB",
    "celestial": "#FFE074",
    "accentPrimary": "#F4A922",
    "accentSecondary": "#169E8E",
    "groundPrimary": "#E9D6B6",
    "groundSecondary": "#D4B88C",
    "ink": "#26211D"
  },
  "layers": [
    {
      "id": "sky_hills",
      "scrollFactor": 0.12,
      "tileWidth": 520.0,
      "baseHeightFrac": 0.42,
      "colorHex": "#BFE5DC",
      "windowColorHex": "#FFE074",
      "trimColorHex": "#9CCDC4",
      "generator": "hill_skyline",
      "seed": 101,
      "count": 4
    },
    {
      "id": "city_blocks",
      "scrollFactor": 0.28,
      "tileWidth": 460.0,
      "baseHeightFrac": 0.56,
      "colorHex": "#E8C38E",
      "windowColorHex": "#FFF5D6",
      "trimColorHex": "#D18D4E",
      "generator": "buildings",
      "seed": 102,
      "count": 5
    },
    {
      "id": "street_canopy",
      "scrollFactor": 0.48,
      "tileWidth": 440.0,
      "baseHeightFrac": 0.48,
      "colorHex": "#3E8E6E",
      "windowColorHex": "#F4A922",
      "trimColorHex": "#E85D3F",
      "generator": "acacia",
      "secondaryGenerator": "tents",
      "seed": 103,
      "count": 4
    },
    {
      "id": "passing_matatus",
      "scrollFactor": 0.68,
      "tileWidth": 540.0,
      "baseHeightFrac": 0.22,
      "colorHex": "#169E8E",
      "windowColorHex": "#FFF9E6",
      "trimColorHex": "#F4A922",
      "generator": "matatu",
      "seed": 104,
      "count": 2
    }
  ]
}
'''),
  ];
}
