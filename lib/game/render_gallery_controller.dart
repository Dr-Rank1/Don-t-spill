import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/game_loop.dart';
import '../render/glass_painter.dart';
import '../render/liquid_painter.dart';
import '../render/particles.dart';
import '../sim/liquid_sim.dart';
import '../sim/liquid_spec.dart';
import '../sim/tray_spec.dart';

/// Measured paint-time stats for a single [QualityTier].
class TierPaintStats {
  /// Creates immutable paint-time benchmark statistics.
  const TierPaintStats({
    required this.tier,
    required this.usedShader,
    required this.avgMs,
    required this.p95Ms,
    required this.sampleFrames,
  });

  /// Quality tier benchmarked.
  final QualityTier tier;

  /// Whether Tier B fragment shader actually executed (false if Tier A / fallback).
  final bool usedShader;

  /// Mean paint time per frame in milliseconds.
  final double avgMs;

  /// 95th-percentile paint time per frame in milliseconds.
  final double p95Ms;

  /// Number of frames sampled.
  final int sampleFrames;
}

/// One angle preview slot (`0°`, `15°`, `30°`, or `-30°`) in [RenderGalleryScreen].
class AnglePreviewSlot {
  AnglePreviewSlot({
    required this.angleDeg,
    required GlassShape shape,
    required LiquidSpec spec,
    required QualityTier qualityTier,
    required int seed,
  }) : angleRad = angleDeg * (math.pi / 180.0),
       sim = LiquidSim.fromShape(
         shape: shape,
         spec: spec,
         qualityTier: qualityTier,
         initialFillFraction: 0.80,
       ),
       particles = ParticleSystem(qualityTier: qualityTier, seed: seed),
       liquidPainter = LiquidPainter();

  final int angleDeg;
  final double angleRad;
  LiquidSim sim;
  final ParticleSystem particles;
  final LiquidPainter liquidPainter;
}

/// Drives the 4-angle (`0`, `15`, `30`, `-30` deg) liquid & glass render gallery
/// and logs per-tier paint times.
class RenderGalleryController extends ChangeNotifier {
  /// Creates the render gallery controller.
  RenderGalleryController({
    LiquidShaderCache? shaderCache,
    TickerFactory? tickerFactory,
    GlassShape initialShape = GlassShape.tallGlass,
    LiquidSpec initialSpec = LiquidSpec.water,
    QualityTier initialTier = QualityTier.high,
  }) : _shaderCache = shaderCache ?? LiquidShaderCache(),
       _shape = initialShape,
       _spec = initialSpec,
       _qualityTier = initialTier {
    _slots = <AnglePreviewSlot>[
      for (var i = 0; i < angleDegrees.length; i++)
        AnglePreviewSlot(
          angleDeg: angleDegrees[i],
          shape: _shape,
          spec: _spec,
          qualityTier: _qualityTier,
          seed: 100 + i,
        ),
    ];
    _loop = GameLoop(
      onSimStep: _onSimStep,
      onRender: _onRender,
      tickerFactory: tickerFactory,
    );
  }

  /// Fixed gallery tray angles in degrees.
  static const List<int> angleDegrees = <int>[0, 15, 30, -30];

  final LiquidShaderCache _shaderCache;
  late final GameLoop _loop;
  late List<AnglePreviewSlot> _slots;

  GlassShape _shape;
  LiquidSpec _spec;
  TraySpec _tray = TraySpec.standard;
  QualityTier _qualityTier;
  bool _forceShaderFail = false;
  double _elapsedSeconds = 0.0;
  double _lastLivePaintMs = 0.0;
  Size _lastPreviewSize = const Size(196.0, 196.0);
  final Map<QualityTier, TierPaintStats> _benchmarkResults =
      <QualityTier, TierPaintStats>{};
  bool _disposed = false;

  /// Active cup shape across all 4 preview panels.
  GlassShape get shape => _shape;

  /// Active drink preset across all 4 preview panels.
  LiquidSpec get spec => _spec;

  /// Active serving tray preset across all 4 preview panels.
  TraySpec get tray => _tray;

  /// Active quality tier.
  QualityTier get qualityTier => _qualityTier;

  /// Whether shader failure fallback is manually forced for inspection.
  bool get forceShaderFail => _forceShaderFail;

  /// Shared Tier B shader cache.
  LiquidShaderCache get shaderCache => _shaderCache;

  /// Whether Tier B shader is loaded and active on the current tier.
  bool get isShaderActive =>
      !_forceShaderFail &&
      RenderQualityConfig.usesShader(_qualityTier) &&
      _shaderCache.isReady;

  /// The 4 preview panels (`0°`, `15°`, `30°`, `-30°`).
  List<AnglePreviewSlot> get slots => _slots;

  /// Elapsed animation time in seconds.
  double get elapsedSeconds => _elapsedSeconds;

  /// Latest measured live paint duration across one gallery frame (ms).
  double get lastLivePaintMs => _lastLivePaintMs;

  /// Recorded paint-time benchmark results keyed by [QualityTier].
  Map<QualityTier, TierPaintStats> get benchmarkResults => _benchmarkResults;

  /// Starts shader compilation, runs initial benchmark, and starts 120 Hz loop.
  Future<void> start() async {
    if (_disposed) {
      return;
    }
    await _shaderCache.load();
    if (_disposed) {
      return;
    }
    runTierBenchmark();
    _loop.start();
    notifyListeners();
  }

  void selectShape(GlassShape nextShape) {
    if (_shape == nextShape) {
      return;
    }
    _shape = nextShape;
    _rebuildSlots();
    notifyListeners();
  }

  void selectSpec(LiquidSpec nextSpec) {
    if (_spec.id == nextSpec.id) {
      return;
    }
    _spec = nextSpec;
    _rebuildSlots();
    notifyListeners();
  }

  void selectTray(TraySpec nextTray) {
    if (_tray.id == nextTray.id) {
      return;
    }
    _tray = nextTray;
    notifyListeners();
  }

  void selectQualityTier(QualityTier tier) {
    if (_qualityTier == tier) {
      return;
    }
    _qualityTier = tier;
    _rebuildSlots();
    notifyListeners();
  }

  Future<void> toggleForceShaderFail() async {
    _forceShaderFail = !_forceShaderFail;
    if (_forceShaderFail) {
      _shaderCache.forceFailure();
    } else {
      await _shaderCache.retryLoad();
    }
    runTierBenchmark();
    notifyListeners();
  }

  /// Applies a brisk horizontal shake to all 4 angle slots for live inspection.
  void shakeAll() {
    for (final slot in _slots) {
      slot.sim.step(
        dt: 0.04,
        trayAngle: slot.angleRad,
        glassAccelX: 4.5,
        glassAccelY: 16.0,
      );
    }
    notifyListeners();
  }

  /// Resets all 4 slots cleanly to 80% fill.
  void resetAll() {
    _rebuildSlots();
    notifyListeners();
  }

  /// Reports latest live paint duration and card size from the UI frame painter.
  void recordLivePaintStats(int elapsedMicroseconds, Size cardSize) {
    _lastLivePaintMs = elapsedMicroseconds / 1000.0;
    if (!cardSize.isEmpty) {
      _lastPreviewSize = cardSize;
    }
  }

  /// Benchmarks frame paint time for [QualityTier.high], [QualityTier.medium],
  /// and [QualityTier.low] using offscreen [ui.PictureRecorder] passes and logs results.
  void runTierBenchmark({int framesPerTier = 45}) {
    const canvasSize = Size(180.0, 220.0);
    for (final tier in QualityTier.values) {
      final sim = LiquidSim.fromShape(
        shape: _shape,
        spec: _spec,
        qualityTier: tier,
        initialFillFraction: 0.85,
      );
      final particles = ParticleSystem(qualityTier: tier, seed: 42);
      final painter = LiquidPainter();
      final geometry = GlassPainter.buildGeometry(
        canvasSize: canvasSize,
        shape: _shape,
        heightOccupancy: 0.54,
      );

      // Warm up & inject active slosh/droplets/bubbles for realistic workload.
      for (var s = 0; s < 30; s++) {
        sim.step(
          dt: 1.0 / 120.0,
          trayAngle: 0.28 * math.sin(s * 0.2),
          glassAccelY: (s % 6 == 0) ? 14.0 : 0.0,
        );
        particles.step(
          dt: 1.0 / 120.0,
          sim: sim,
          spec: _spec,
          trayAngle: 0.25,
          glassWidthPx: geometry.baseWidthPx,
          rimHeightPx: geometry.interiorHeightPx,
          floorY: canvasSize.height * 0.15,
        );
      }

      final scenePainter = DrinkScenePainter(
        shape: _shape,
        spec: _spec,
        heights: sim.heights,
        foam: sim.foam,
        trayAngleRad: 0.25,
        sloshEnergy: sim.sloshEnergy,
        nearRimRatio: sim.nearRimRatio,
        totalSpilled: sim.totalSpilled,
        rimVolume: sim.rimVolume,
        timeSeconds: 1.0,
        qualityTier: tier,
        liquidPainter: painter,
        shaderCache: _shaderCache,
        particles: particles,
        forceTierA: _forceShaderFail,
      );

      final timingsUs = <int>[];
      final sw = Stopwatch();
      for (var f = 0; f < framesPerTier; f++) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        sw
          ..reset()
          ..start();
        scenePainter.paint(canvas, canvasSize);
        sw.stop();
        final pic = recorder.endRecording();
        pic.dispose();
        timingsUs.add(sw.elapsedMicroseconds);
      }

      timingsUs.sort();
      final totalUs = timingsUs.fold<int>(0, (a, b) => a + b);
      final avgMs = (totalUs / framesPerTier) / 1000.0;
      final p95Index = ((framesPerTier - 1) * 0.95).round();
      final p95Ms = timingsUs[p95Index] / 1000.0;
      final usedShader = painter.lastDrawUsedShader;

      _benchmarkResults[tier] = TierPaintStats(
        tier: tier,
        usedShader: usedShader,
        avgMs: avgMs,
        p95Ms: p95Ms,
        sampleFrames: framesPerTier,
      );

      developer.log(
        'PaintBenchmark tier=${tier.name} shader=$usedShader '
        'avg=${avgMs.toStringAsFixed(3)}ms '
        'p95=${p95Ms.toStringAsFixed(3)}ms '
        '(cols=${sim.columns}, cap=${particles.activeCap})',
        name: 'dont_spill.render',
      );
    }
  }

  void _rebuildSlots() {
    for (var i = 0; i < _slots.length; i++) {
      final slot = _slots[i];
      slot.sim = LiquidSim.fromShape(
        shape: _shape,
        spec: _spec,
        qualityTier: _qualityTier,
        initialFillFraction: 0.80,
      );
      slot.particles
        ..clear()
        ..qualityTier = _qualityTier;
    }
  }

  void _onSimStep(double fixedDt) {
    _elapsedSeconds += fixedDt;
    final previewSize = _lastPreviewSize;
    final geometry = GlassPainter.buildGeometry(
      canvasSize: previewSize,
      shape: _shape,
      heightOccupancy: 0.54,
    );
    final rimWidthPx = geometry.topHalfWidthPx * 2.0;
    final rimYUpPx = -geometry.interiorBounds.top;

    for (final slot in _slots) {
      slot.sim.step(dt: fixedDt, trayAngle: slot.angleRad);
      slot.particles.step(
        dt: fixedDt,
        sim: slot.sim,
        spec: _spec,
        trayAngle: slot.angleRad,
        glassWidthPx: rimWidthPx,
        rimHeightPx: rimYUpPx,
        floorY: previewSize.height * 0.15,
      );
    }
  }

  void _onRender(double alpha, double _) {
    if (_disposed) {
      return;
    }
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
    super.dispose();
  }
}
