import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../sim/liquid_spec.dart';
import '../ui/theme.dart';

/// Loader signature for compiling [FragmentProgram] assets (injectable for tests).
typedef FragmentProgramLoader = Future<FragmentProgram> Function(String key);

/// Caches the Tier B `liquid.frag` [FragmentProgram] and handles safe fallback.
class LiquidShaderCache {
  /// Creates a shader cache using [FragmentProgram.fromAsset] by default.
  LiquidShaderCache({FragmentProgramLoader? loader})
    : _loader = loader ?? FragmentProgram.fromAsset;

  final FragmentProgramLoader _loader;
  FragmentShader? _shader;
  bool _loading = false;
  bool _failed = false;
  bool _warmedUp = false;

  /// Whether Tier B fragment shader is compiled and ready to draw.
  bool get isReady => _shader != null && !_failed;

  /// Whether at least one warm-up compile/draw pass has completed cleanly.
  bool get isWarmedUp => _warmedUp;

  /// Whether shader compilation or loading failed (triggers silent Tier A fallback).
  bool get hasFailed => _failed;

  /// Cached reusable shader instance when ready.
  FragmentShader? get shader => _failed ? null : _shader;

  /// Forces shader failure state for deterministic fallback testing or dev toggles.
  void forceFailure() {
    _failed = true;
    _shader?.dispose();
    _shader = null;
  }

  /// Attempts to load and compile [RenderQualityConfig.liquidShaderAsset].
  ///
  /// Returns `true` on success and `false` silently if compilation fails.
  Future<bool> load() async {
    if (_shader != null && !_failed) {
      return true;
    }
    if (_failed || _loading) {
      return false;
    }
    _loading = true;
    try {
      final program = await _loader(RenderQualityConfig.liquidShaderAsset);
      _shader = program.fragmentShader();
      return true;
    } catch (_) {
      _failed = true;
      _shader = null;
      return false;
    } finally {
      _loading = false;
    }
  }

  /// Loads `shaders/liquid.frag` and optionally records a tiny 8x8 offscreen
  /// warm-up pass once at Splash so Level 1 incurs zero first-frame compile hitch.
  Future<bool> warmUp({bool renderOffscreenPass = true}) async {
    final loaded = await load();
    if (!loaded || _warmedUp) {
      return loaded;
    }
    if (renderOffscreenPass && _shader != null) {
      Picture? pic;
      try {
        final shader = _shader!;
        shader
          ..setFloat(0, 0.0)
          ..setFloat(1, 0.0)
          ..setFloat(2, 8.0)
          ..setFloat(3, 8.0)
          ..setFloat(4, 0.0)
          ..setFloat(5, 0.0)
          ..setFloat(6, 0.0)
          ..setFloat(7, 0.0);
        for (var i = 8; i < 24 + RenderQualityConfig.shaderPackedHeightCount; i++) {
          shader.setFloat(i, 0.5);
        }
        final recorder = PictureRecorder();
        final canvas = Canvas(recorder, const Rect.fromLTWH(0.0, 0.0, 8.0, 8.0));
        final paint = Paint()..shader = shader;
        canvas.drawRect(const Rect.fromLTWH(0.0, 0.0, 8.0, 8.0), paint);
        pic = recorder.endRecording();
      } catch (_) {
        // Ignore headless shader backend restrictions; runtime Tier A fallback handles it.
      } finally {
        pic?.dispose();
      }
    }
    _warmedUp = true;
    return true;
  }

  /// Resets failure flag and reloads shader (used by dev toggles).
  Future<bool> retryLoad() async {
    _failed = false;
    _shader?.dispose();
    _shader = null;
    return load();
  }

  /// Releases the cached [FragmentShader].
  void dispose() {
    _shader?.dispose();
    _shader = null;
  }
}

/// Renders simulated liquid columns as a smoothed Catmull-Rom body (Tier A) or
/// enhanced GLSL fragment shader (Tier B) with zero `saveLayer` or `BackdropFilter`.
class LiquidPainter {
  /// Creates a reusable liquid painter with pre-allocated path & uniform buffers.
  LiquidPainter()
    : _surfacePts = List<Offset>.filled(
        LiquidSimConfig.maxColumns + 2,
        Offset.zero,
        growable: false,
      ),
      _foamPts = List<Offset>.filled(
        LiquidSimConfig.maxColumns + 2,
        Offset.zero,
        growable: false,
      ),
      _packedHeights = Float64List(RenderQualityConfig.shaderPackedHeightCount);

  final List<Offset> _surfacePts;
  final List<Offset> _foamPts;
  final Float64List _packedHeights;

  final Path _liquidFillPath = Path();
  final Path _surfaceLinePath = Path();
  final Path _foamBandPath = Path();
  final Path _foamTopLinePath = Path();

  final Paint _milkSkinPaint = Paint()
    ..color = const Color(0xCCFFF2D8)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4.0
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final Paint _foamFillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _foamEdgePaint = Paint()
    ..color = AppColors.ink.withValues(alpha: 0.45)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..strokeJoin = StrokeJoin.round;
  final Paint _meniscusPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.2
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final Paint _tierAFillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _shaderPaint = Paint()..style = PaintingStyle.fill;

  Rect? _cachedTierABounds;
  int _cachedTopArgb = 0;
  int _cachedMidArgb = 0;
  int _cachedBotArgb = 0;

  bool _lastDrawUsedShader = false;

  /// Whether the most recent [paint] call rendered via Tier B fragment shader.
  bool get lastDrawUsedShader => _lastDrawUsedShader;

  /// Draws the liquid inside [interiorBounds] (caller clips to glass interior).
  void paint({
    required Canvas canvas,
    required Rect interiorBounds,
    required Float64List heights,
    required Float64List foam,
    required LiquidSpec spec,
    required double rimHeightMeters,
    required double sloshEnergy,
    required double timeSeconds,
    required QualityTier qualityTier,
    LiquidShaderCache? shaderCache,
    bool forceTierA = false,
    void Function(Canvas canvas)? paintInteriorBubbles,
  }) {
    final n = heights.length;
    if (n < 2 || rimHeightMeters <= 0.0 || interiorBounds.isEmpty) {
      _lastDrawUsedShader = false;
      return;
    }

    final ptCount = math.min(n + 2, _surfacePts.length);
    final usableCols = ptCount - 2;
    final colStepX = interiorBounds.width / usableCols;
    final pxPerMeter = interiorBounds.height / rimHeightMeters;

    var maxHeightM = 0.0;
    var maxFoamM = 0.0;
    var foamSumM = 0.0;

    // Build extended surface & foam sample points across glass walls.
    for (var k = 0; k < ptCount; k++) {
      final colIdx = (k - 1).clamp(0, n - 1);
      final hVal = heights[colIdx];
      final fVal = foam[colIdx];
      if (hVal > maxHeightM) {
        maxHeightM = hVal;
      }
      if (fVal > maxFoamM) {
        maxFoamM = fVal;
      }
      foamSumM += fVal;

      final double x;
      if (k == 0) {
        x = interiorBounds.left - 3.0;
      } else if (k == ptCount - 1) {
        x = interiorBounds.right + 3.0;
      } else {
        x = interiorBounds.left + (colIdx + 0.5) * colStepX;
      }

      // Animated top-edge ripple scaled by sloshEnergy (suppressed on dry floor).
      final isWet = hVal > LiquidSimConfig.dryHeightEpsilon;
      final ripplePx = isWet
          ? sloshEnergy *
                RenderQualityConfig.topRippleAmplitudePx *
                (0.68 * math.sin(timeSeconds * 8.5 + k * 0.9) +
                    0.32 * math.cos(timeSeconds * 13.5 - k * 1.4))
          : 0.0;

      final y = (interiorBounds.bottom - hVal * pxPerMeter + ripplePx).clamp(
        interiorBounds.top - 4.0,
        interiorBounds.bottom + 1.0,
      );
      _surfacePts[k] = Offset(x, y);

      final fy = (interiorBounds.bottom - (hVal + fVal) * pxPerMeter + ripplePx * 0.65)
          .clamp(interiorBounds.top - 6.0, y);
      _foamPts[k] = Offset(x, fy);
    }

    if (maxHeightM <= LiquidSimConfig.dryHeightEpsilon &&
        maxFoamM <= LiquidSimConfig.dryHeightEpsilon) {
      _lastDrawUsedShader = false;
      return;
    }

    _buildCatmullRomPaths(
      ptCount: ptCount,
      bottomY: interiorBounds.bottom + 4.0,
      hasFoam: maxFoamM > 0.0004,
    );

    final topColor = Color(spec.colorStops[0]);
    final midColor = Color(
      spec.colorStops.length > 1 ? spec.colorStops[1] : spec.colorStops[0],
    );
    final botColor = Color(spec.colorStops.last);

    final shader = (!forceTierA &&
            RenderQualityConfig.usesShader(qualityTier) &&
            shaderCache != null &&
            shaderCache.isReady)
        ? shaderCache.shader
        : null;

    var drewShader = false;
    if (shader != null) {
      drewShader = _tryPaintTierBShader(
        canvas: canvas,
        shader: shader,
        bounds: interiorBounds,
        heights: heights,
        rimHeightMeters: rimHeightMeters,
        timeSeconds: timeSeconds,
        sloshEnergy: sloshEnergy,
        foamNorm: (foamSumM / (ptCount * rimHeightMeters * 0.18)).clamp(
          0.0,
          1.0,
        ),
        fizz: spec.fizz,
        topColor: topColor,
        midColor: midColor,
        botColor: botColor,
        foamColor: _foamColorForSpec(spec),
      );
    }

    if (!drewShader) {
      _paintTierABody(
        canvas: canvas,
        bounds: interiorBounds,
        topColor: topColor,
        midColor: midColor,
        botColor: botColor,
      );
    }
    _lastDrawUsedShader = drewShader;

    // Clipped interior bubbles drawn strictly inside liquid body.
    if (paintInteriorBubbles != null) {
      canvas.save();
      canvas.clipPath(_liquidFillPath);
      paintInteriorBubbles(canvas);
      canvas.restore();
    }

    // Chai milk-skin highlight band along top surface.
    if (spec.hasMilkSkin) {
      canvas.drawPath(_surfaceLinePath, _milkSkinPaint);
    }

    // Soft foam band whose thickness follows foam[i].
    if (maxFoamM > 0.0004) {
      _foamFillPaint.color = _foamColorForSpec(spec);
      canvas.drawPath(_foamBandPath, _foamFillPaint);
      canvas.drawPath(_foamTopLinePath, _foamEdgePaint);
    }

    // Crisp thin meniscus highlight line on liquid surface.
    _meniscusPaint.color = _meniscusColorForSpec(spec);
    canvas.drawPath(_surfaceLinePath, _meniscusPaint);
  }

  void _paintTierABody({
    required Canvas canvas,
    required Rect bounds,
    required Color topColor,
    required Color midColor,
    required Color botColor,
  }) {
    final topA = topColor.toARGB32();
    final midA = midColor.toARGB32();
    final botA = botColor.toARGB32();
    if (_cachedTierABounds != bounds ||
        _cachedTopArgb != topA ||
        _cachedMidArgb != midA ||
        _cachedBotArgb != botA ||
        _tierAFillPaint.shader == null) {
      _tierAFillPaint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[topColor, midColor, botColor],
        stops: const <double>[0.0, 0.45, 1.0],
      ).createShader(bounds);
      _cachedTierABounds = bounds;
      _cachedTopArgb = topA;
      _cachedMidArgb = midA;
      _cachedBotArgb = botA;
    }
    canvas.drawPath(_liquidFillPath, _tierAFillPaint);
  }

  bool _tryPaintTierBShader({
    required Canvas canvas,
    required FragmentShader shader,
    required Rect bounds,
    required Float64List heights,
    required double rimHeightMeters,
    required double timeSeconds,
    required double sloshEnergy,
    required double foamNorm,
    required double fizz,
    required Color topColor,
    required Color midColor,
    required Color botColor,
    required Color foamColor,
  }) {
    try {
      // Pack arbitrary column count (12..48) into 32 uniform floats (8 vec4s).
      final n = heights.length;
      const packedLen = RenderQualityConfig.shaderPackedHeightCount;
      for (var i = 0; i < packedLen; i++) {
        final fIdx = (i / (packedLen - 1)) * (n - 1);
        final i0 = fIdx.floor().clamp(0, n - 1);
        final i1 = math.min(i0 + 1, n - 1);
        final frac = fIdx - i0;
        final hInterp = heights[i0] + (heights[i1] - heights[i0]) * frac;
        _packedHeights[i] = (hInterp / rimHeightMeters).clamp(0.0, 1.0);
      }

      // u_bounds (0..3)
      shader
        ..setFloat(0, bounds.left)
        ..setFloat(1, bounds.top)
        ..setFloat(2, bounds.width)
        ..setFloat(3, bounds.height)
        // u_params (4..7)
        ..setFloat(4, timeSeconds)
        ..setFloat(5, sloshEnergy)
        ..setFloat(6, foamNorm)
        ..setFloat(7, fizz)
        // u_top_color (8..11)
        ..setFloat(8, topColor.r)
        ..setFloat(9, topColor.g)
        ..setFloat(10, topColor.b)
        ..setFloat(11, topColor.a)
        // u_mid_color (12..15)
        ..setFloat(12, midColor.r)
        ..setFloat(13, midColor.g)
        ..setFloat(14, midColor.b)
        ..setFloat(15, midColor.a)
        // u_bot_color (16..19)
        ..setFloat(16, botColor.r)
        ..setFloat(17, botColor.g)
        ..setFloat(18, botColor.b)
        ..setFloat(19, botColor.a)
        // u_foam_color (20..23)
        ..setFloat(20, foamColor.r)
        ..setFloat(21, foamColor.g)
        ..setFloat(22, foamColor.b)
        ..setFloat(23, foamColor.a);

      // u_h0 .. u_h7 (24..55)
      for (var i = 0; i < packedLen; i++) {
        shader.setFloat(24 + i, _packedHeights[i]);
      }

      _shaderPaint.shader = shader;
      canvas.drawPath(_liquidFillPath, _shaderPaint);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _buildCatmullRomPaths({
    required int ptCount,
    required double bottomY,
    required bool hasFoam,
  }) {
    _surfaceLinePath.reset();
    _liquidFillPath.reset();

    final p0 = _surfacePts[0];
    _surfaceLinePath.moveTo(p0.dx, p0.dy);
    _liquidFillPath.moveTo(p0.dx, bottomY);
    _liquidFillPath.lineTo(p0.dx, p0.dy);

    for (var i = 0; i < ptCount - 1; i++) {
      final pPrev = _surfacePts[i > 0 ? i - 1 : 0];
      final pCurr = _surfacePts[i];
      final pNext = _surfacePts[i + 1];
      final pNext2 = _surfacePts[i + 2 < ptCount ? i + 2 : ptCount - 1];

      final c1x = pCurr.dx + (pNext.dx - pPrev.dx) / 6.0;
      final c1y = pCurr.dy + (pNext.dy - pPrev.dy) / 6.0;
      final c2x = pNext.dx - (pNext2.dx - pCurr.dx) / 6.0;
      final c2y = pNext.dy - (pNext2.dy - pCurr.dy) / 6.0;

      _surfaceLinePath.cubicTo(c1x, c1y, c2x, c2y, pNext.dx, pNext.dy);
      _liquidFillPath.cubicTo(c1x, c1y, c2x, c2y, pNext.dx, pNext.dy);
    }

    final pLast = _surfacePts[ptCount - 1];
    _liquidFillPath.lineTo(pLast.dx, bottomY);
    _liquidFillPath.close();

    if (hasFoam) {
      _foamBandPath.reset();
      _foamTopLinePath.reset();

      final f0 = _foamPts[0];
      _foamTopLinePath.moveTo(f0.dx, f0.dy);
      _foamBandPath.moveTo(f0.dx, f0.dy);

      for (var i = 0; i < ptCount - 1; i++) {
        final fPrev = _foamPts[i > 0 ? i - 1 : 0];
        final fCurr = _foamPts[i];
        final fNext = _foamPts[i + 1];
        final fNext2 = _foamPts[i + 2 < ptCount ? i + 2 : ptCount - 1];

        final c1x = fCurr.dx + (fNext.dx - fPrev.dx) / 6.0;
        final c1y = fCurr.dy + (fNext.dy - fPrev.dy) / 6.0;
        final c2x = fNext.dx - (fNext2.dx - fCurr.dx) / 6.0;
        final c2y = fNext.dy - (fNext2.dy - fCurr.dy) / 6.0;

        _foamTopLinePath.cubicTo(c1x, c1y, c2x, c2y, fNext.dx, fNext.dy);
        _foamBandPath.cubicTo(c1x, c1y, c2x, c2y, fNext.dx, fNext.dy);
      }

      // Close bottom of foam band smoothly back along the liquid surface.
      for (var i = ptCount - 1; i >= 0; i--) {
        _foamBandPath.lineTo(_surfacePts[i].dx, _surfacePts[i].dy + 1.2);
      }
      _foamBandPath.close();
    }
  }

  static Color _foamColorForSpec(LiquidSpec spec) {
    return switch (spec.id) {
      'soda' => const Color(0xEBFFF0D4),
      'chai' => const Color(0xEDFFF6E8),
      'honey_tea' => const Color(0xE8FFEEC7),
      'milkshake' => const Color(0xF8FFF7FC),
      'mango_juice' => const Color(0xE8FFE39C),
      'glowing_potion' => const Color(0xE6BFFFF5),
      _ => const Color(0xDCFFFFFF),
    };
  }

  static Color _meniscusColorForSpec(LiquidSpec spec) {
    return switch (spec.id) {
      'water' => const Color(0xE8E9FBFF),
      'chai' => const Color(0xF0FFF8EC),
      'soda' => const Color(0xE0F5B882),
      'honey_tea' => const Color(0xF0FFEFA8),
      'mango_juice' => const Color(0xF0FFE59E),
      'milkshake' => const Color(0xF2FFFFFF),
      'glowing_potion' => const Color(0xF5D9FFFF),
      'iced_drink' => const Color(0xEBFFE0AD),
      _ => const Color(0xE6FFFFFF),
    };
  }
}
