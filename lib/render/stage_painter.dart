import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../data/world_spec.dart';

/// Budgeted single-pass draw tracker for verifying `<= 40` draw operations
/// per parallax layer across every world.
class _LayerDrawCounter {
  int count = 0;

  void reset() => count = 0;

  @pragma('vm:prefer-inline')
  void drawPath(Canvas canvas, Path path, Paint paint) {
    assert(count < StageConfig.maxDrawOpsPerParallaxLayer);
    count++;
    canvas.drawPath(path, paint);
  }

  @pragma('vm:prefer-inline')
  void drawRect(Canvas canvas, Rect rect, Paint paint) {
    assert(count < StageConfig.maxDrawOpsPerParallaxLayer);
    count++;
    canvas.drawRect(rect, paint);
  }

  @pragma('vm:prefer-inline')
  void drawRRect(Canvas canvas, RRect rrect, Paint paint) {
    assert(count < StageConfig.maxDrawOpsPerParallaxLayer);
    count++;
    canvas.drawRRect(rrect, paint);
  }

  @pragma('vm:prefer-inline')
  void drawCircle(Canvas canvas, Offset center, double radius, Paint paint) {
    assert(count < StageConfig.maxDrawOpsPerParallaxLayer);
    count++;
    canvas.drawCircle(center, radius, paint);
  }

  @pragma('vm:prefer-inline')
  void drawOval(Canvas canvas, Rect rect, Paint paint) {
    assert(count < StageConfig.maxDrawOpsPerParallaxLayer);
    count++;
    canvas.drawOval(rect, paint);
  }

  @pragma('vm:prefer-inline')
  void drawLine(Canvas canvas, Offset p1, Offset p2, Paint paint) {
    assert(count < StageConfig.maxDrawOpsPerParallaxLayer);
    count++;
    canvas.drawLine(p1, p2, paint);
  }
}

/// Renders the world sky gradient, sun/planet orb, and atmospheric glow
/// using precreated [Paint] instances.
class StageBackdropPainter extends CustomPainter {
  /// Creates a backdrop painter for [world].
  StageBackdropPainter({required this.world, super.repaint});

  /// Active world specification.
  final WorldSpec world;

  static final Paint _skyPaint = Paint();
  static final Paint _celestialHaloPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _celestialPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _celestialStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.5;
  static final Paint _hazePaint = Paint()..style = PaintingStyle.fill;

  static Size? _cachedShaderSize;
  static String? _cachedWorldId;

  @override
  void paint(Canvas canvas, Size size) {
    final palette = world.palette;
    if (_cachedShaderSize != size || _cachedWorldId != world.id) {
      _skyPaint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          Color(palette.skyTopArgb),
          Color(palette.skyBottomArgb),
        ],
      ).createShader(Offset.zero & size);
      _cachedShaderSize = size;
      _cachedWorldId = world.id;
    }

    canvas.drawRect(Offset.zero & size, _skyPaint);

    // Sun, sunset orb, or golden planet disc resting comfortably upper-right.
    final orbRadius = math.min(size.width, size.height) * 0.105;
    final orbCenter = Offset(size.width * 0.78, size.height * 0.20);
    final celestialColor = Color(palette.celestialArgb);

    _celestialHaloPaint.color = celestialColor.withValues(alpha: 0.25);
    canvas.drawCircle(orbCenter, orbRadius * 1.48, _celestialHaloPaint);

    _celestialPaint.color = celestialColor;
    canvas.drawCircle(orbCenter, orbRadius, _celestialPaint);

    _celestialStrokePaint.color = Color(palette.inkArgb).withValues(alpha: 0.35);
    canvas.drawCircle(orbCenter, orbRadius, _celestialStrokePaint);

    // Subtle sunlit horizon band right above ground plane.
    _hazePaint.color = Color(palette.skyBottomArgb).withValues(alpha: 0.45);
    canvas.drawRect(
      Rect.fromLTRB(0.0, size.height * 0.62, size.width, size.height * 0.80),
      _hazePaint,
    );
  }

  @override
  bool shouldRepaint(covariant StageBackdropPainter oldDelegate) =>
      oldDelegate.world.id != world.id;
}

/// Renders one infinitely tiling parallax layer strictly within
/// `StageConfig.maxDrawOpsPerParallaxLayer` (40 draw calls) using batched
/// [Path] geometry and precreated [Paint] objects.
class ParallaxLayerPainter extends CustomPainter {
  /// Creates a parallax layer painter wrapped in a `RepaintBoundary` in [StageViewport].
  ParallaxLayerPainter({
    required this.layer,
    required this.inkArgb,
    required this.cameraWorldX,
    this.groundTopRatio = 0.76,
    super.repaint,
  });

  /// Layer configuration & procedural generator seed.
  final ParallaxLayerSpec layer;

  /// World outline ink color ARGB.
  final int inkArgb;

  /// Current camera horizontal world coordinate (px).
  final double cameraWorldX;

  /// Vertical fraction where ground starts (props anchor to ground horizon).
  final double groundTopRatio;

  /// Latest measured draw call count for test assertions (`<= 40`).
  @visibleForTesting
  int lastDrawOpCount = 0;

  final _LayerDrawCounter _ops = _LayerDrawCounter();
  static final Paint _mainFillPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _windowPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _trimPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _trimStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  static final Paint _outlinePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.4
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static final Path _mainPath = Path();
  static final Path _windowPath = Path();
  static final Path _trimPath = Path();
  static final Path _strokePath = Path();

  @override
  void paint(Canvas canvas, Size size) {
    _ops.reset();
    _mainFillPaint.color = Color(layer.colorArgb);
    _windowPaint.color = Color(layer.windowColorArgb);
    _trimPaint.color = Color(layer.trimColorArgb);
    _trimStrokePaint
      ..color = Color(layer.trimColorArgb)
      ..strokeWidth = 4.0;
    _outlinePaint.color = Color(inkArgb).withValues(alpha: 0.78);

    final horizonY = size.height * groundTopRatio;
    final tileW = math.max(220.0, layer.tileWidth);
    final rawScroll = cameraWorldX * layer.scrollFactor;
    final wrapOffset = rawScroll - (rawScroll / tileW).floorToDouble() * tileW;
    final tilesNeeded = (size.width / tileW).ceil() + 2;

    // Reset batched reusable paths (zero allocation across all repeated tiles!).
    _mainPath.reset();
    _windowPath.reset();
    _trimPath.reset();
    _strokePath.reset();

    for (var tileIdx = 0; tileIdx < tilesNeeded; tileIdx++) {
      final tileStartX = tileIdx * tileW - wrapOffset;
      _appendGeneratorGeometry(
        generator: layer.generator,
        tileStartX: tileStartX,
        tileW: tileW,
        horizonY: horizonY,
        layerHeight: size.height * layer.baseHeightFrac,
        seed: layer.seed,
        count: layer.count,
      );
      if (layer.secondaryGenerator != null) {
        _appendGeneratorGeometry(
          generator: layer.secondaryGenerator!,
          tileStartX: tileStartX + tileW * 0.18,
          tileW: tileW,
          horizonY: horizonY,
          layerHeight: size.height * (layer.baseHeightFrac * 0.72),
          seed: layer.seed + 37,
          count: math.max(1, layer.count ~/ 2),
        );
      }
    }

    // Flush merged geometry in at most 5 draw calls regardless of prop count!
    if (!_mainPath.getBounds().isEmpty) {
      _ops.drawPath(canvas, _mainPath, _mainFillPaint);
      _ops.drawPath(canvas, _mainPath, _outlinePaint);
    }
    if (!_trimPath.getBounds().isEmpty) {
      _ops.drawPath(canvas, _trimPath, _trimPaint);
      _ops.drawPath(canvas, _trimPath, _outlinePaint);
    }
    if (!_windowPath.getBounds().isEmpty) {
      _ops.drawPath(canvas, _windowPath, _windowPaint);
    }
    if (!_strokePath.getBounds().isEmpty) {
      _ops.drawPath(canvas, _strokePath, _trimStrokePaint);
    }

    lastDrawOpCount = _ops.count;
  }

  void _appendGeneratorGeometry({
    required PropGeneratorType generator,
    required double tileStartX,
    required double tileW,
    required double horizonY,
    required double layerHeight,
    required int seed,
    required int count,
  }) {
    final rng = math.Random(seed);
    final itemCount = math.max(1, count);

    switch (generator) {
      case PropGeneratorType.hillSkyline:
        final step = tileW / itemCount;
        _mainPath.moveTo(tileStartX - 2.0, horizonY + 8.0);
        for (var i = 0; i < itemCount; i++) {
          final x0 = tileStartX + i * step;
          final xMid = x0 + step * 0.5;
          final x1 = x0 + step;
          final peak = horizonY - layerHeight * (0.48 + rng.nextDouble() * 0.45);
          _mainPath.quadraticBezierTo(xMid, peak, x1, horizonY - 14.0);
        }
        _mainPath
          ..lineTo(tileStartX + tileW + 2.0, horizonY + 8.0)
          ..close();

        // Soft stylized flat cloud pill inside trimPath (no internal seam overlap).
        final cloudX = tileStartX + tileW * 0.28;
        final cloudY = horizonY - layerHeight * 1.15;
        _trimPath.addRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(cloudX, cloudY, 74.0, 22.0),
            topLeft: const Radius.circular(14.0),
            topRight: const Radius.circular(14.0),
            bottomLeft: const Radius.circular(8.0),
            bottomRight: const Radius.circular(8.0),
          ),
        );
        break;

      case PropGeneratorType.buildings:
        final slotW = tileW / itemCount;
        for (var i = 0; i < itemCount; i++) {
          final w = slotW * (0.72 + rng.nextDouble() * 0.22);
          final h = layerHeight * (0.48 + rng.nextDouble() * 0.48);
          final x = tileStartX + i * slotW + 4.0;
          final topY = horizonY - h;

          _mainPath.addRRect(
            RRect.fromRectAndCorners(
              Rect.fromLTWH(x, topY, w, h + 4.0),
              topLeft: const Radius.circular(5.0),
              topRight: const Radius.circular(5.0),
            ),
          );
          // Roofline trim parapet.
          _trimPath.addRect(Rect.fromLTWH(x - 2.0, topY - 6.0, w + 4.0, 8.0));

          // Window grid batched onto single _windowPath!
          final cols = w >= 66 ? 3 : 2;
          final rows = (h / 34.0).floor().clamp(2, 5);
          final padX = (w - cols * 12.0) / (cols + 1);
          for (var r = 0; r < rows; r++) {
            final wy = topY + 12.0 + r * 26.0;
            if (wy + 14.0 > horizonY - 10.0) {
              break;
            }
            for (var c = 0; c < cols; c++) {
              final wx = x + padX + c * (12.0 + padX);
              _windowPath.addRRect(
                RRect.fromRectAndRadius(
                  Rect.fromLTWH(wx, wy, 12.0, 14.0),
                  const Radius.circular(2.5),
                ),
              );
            }
          }
        }
        break;

      case PropGeneratorType.acacia:
        final slotW = tileW / itemCount;
        for (var i = 0; i < itemCount; i++) {
          final cx = tileStartX + (i + 0.5) * slotW + (rng.nextDouble() - 0.5) * 24.0;
          final treeH = layerHeight * (0.58 + rng.nextDouble() * 0.34);
          final canopyW = 86.0 + rng.nextDouble() * 44.0;
          final canopyY = horizonY - treeH;

          // Tapered curved trunk & Y-fork branches into _trimPath.
          _trimPath
            ..moveTo(cx - 7.0, horizonY + 2.0)
            ..lineTo(cx - 4.0, canopyY + 28.0)
            ..lineTo(cx - canopyW * 0.28, canopyY + 8.0)
            ..lineTo(cx - canopyW * 0.22, canopyY + 2.0)
            ..lineTo(cx + 2.0, canopyY + 20.0)
            ..lineTo(cx + canopyW * 0.24, canopyY + 4.0)
            ..lineTo(cx + canopyW * 0.30, canopyY + 10.0)
            ..lineTo(cx + 5.0, canopyY + 30.0)
            ..lineTo(cx + 8.0, horizonY + 2.0)
            ..close();

          // Clean flat savannah umbrella canopy merged as single capsule per tree.
          _mainPath.addRRect(
            RRect.fromRectAndCorners(
              Rect.fromCenter(
                center: Offset(cx, canopyY),
                width: canopyW,
                height: 28.0,
              ),
              topLeft: const Radius.circular(18.0),
              topRight: const Radius.circular(18.0),
              bottomLeft: const Radius.circular(10.0),
              bottomRight: const Radius.circular(10.0),
            ),
          );
        }
        break;

      case PropGeneratorType.palm:
        final slotW = tileW / itemCount;
        for (var i = 0; i < itemCount; i++) {
          final baseX = tileStartX + (i + 0.5) * slotW;
          final treeH = layerHeight * (0.62 + rng.nextDouble() * 0.30);
          final lean = (rng.nextDouble() - 0.5) * 34.0;
          final topX = baseX + lean;
          final topY = horizonY - treeH;

          // Curved palm trunk.
          _trimPath
            ..moveTo(baseX - 6.0, horizonY + 2.0)
            ..quadraticBezierTo(baseX + lean * 0.35 - 4.0, horizonY - treeH * 0.5, topX - 3.0, topY)
            ..lineTo(topX + 3.0, topY)
            ..quadraticBezierTo(baseX + lean * 0.35 + 6.0, horizonY - treeH * 0.5, baseX + 6.0, horizonY + 2.0)
            ..close();

          // 5 drooping fronds radiating from crown.
          for (var f = 0; f < 5; f++) {
            final ang = -math.pi * 0.92 + f * (math.pi * 0.44);
            final tipX = topX + math.cos(ang) * 44.0;
            final tipY = topY + math.sin(ang) * 26.0 + 14.0;
            final ctrlX = topX + math.cos(ang) * 26.0;
            final ctrlY = topY + math.sin(ang) * 24.0 - 10.0;
            _mainPath
              ..moveTo(topX, topY)
              ..quadraticBezierTo(ctrlX, ctrlY, tipX, tipY)
              ..quadraticBezierTo(ctrlX, ctrlY + 11.0, topX, topY + 4.0);
          }
        }
        break;

      case PropGeneratorType.matatu:
        final slotW = tileW / itemCount;
        for (var i = 0; i < itemCount; i++) {
          final x = tileStartX + i * slotW + 24.0;
          const w = 136.0;
          const h = 64.0;
          final y = horizonY - h - 10.0;

          // Main matatu van body.
          _mainPath.addRRect(
            RRect.fromRectAndCorners(
              Rect.fromLTWH(x, y, w, h),
              topLeft: const Radius.circular(18.0),
              topRight: const Radius.circular(24.0),
              bottomLeft: const Radius.circular(10.0),
              bottomRight: const Radius.circular(10.0),
            ),
          );
          // Neon racing stripe & roof luggage rack.
          _trimPath
            ..addRect(Rect.fromLTWH(x + 4.0, y + h * 0.55, w - 8.0, 11.0))
            ..addOval(Rect.fromCircle(center: Offset(x + 28.0, horizonY - 12.0), radius: 13.0))
            ..addOval(Rect.fromCircle(center: Offset(x + w - 28.0, horizonY - 12.0), radius: 13.0));

          // Passenger & front windscreen windows.
          for (var wIdx = 0; wIdx < 4; wIdx++) {
            _windowPath.addRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(x + 12.0 + wIdx * 28.0, y + 10.0, 22.0, 19.0),
                const Radius.circular(4.0),
              ),
            );
          }
        }
        break;

      case PropGeneratorType.tents:
        final slotW = tileW / itemCount;
        for (var i = 0; i < itemCount; i++) {
          final x = tileStartX + i * slotW + 18.0;
          const w = 108.0;
          const h = 74.0;
          final topY = horizonY - h;

          // Tent canopy wall.
          _mainPath.addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x + 6.0, topY + 28.0, w - 12.0, h - 28.0),
              const Radius.circular(6.0),
            ),
          );
          // Peaked striped awning roof.
          _trimPath
            ..moveTo(x - 4.0, topY + 32.0)
            ..lineTo(x + w * 0.5, topY)
            ..lineTo(x + w + 4.0, topY + 32.0)
            ..close();
          // Glowing door flap / chai counter opening.
          _windowPath.addRRect(
            RRect.fromRectAndCorners(
              Rect.fromLTWH(x + w * 0.28, topY + 38.0, w * 0.44, h - 38.0),
              topLeft: const Radius.circular(10.0),
              topRight: const Radius.circular(10.0),
            ),
          );
        }
        break;

      case PropGeneratorType.dhowSails:
        final slotW = tileW / itemCount;
        for (var i = 0; i < itemCount; i++) {
          final cx = tileStartX + (i + 0.5) * slotW;
          final waterY = horizonY - 18.0;
          // Graceful curved triangular lateen sail.
          _mainPath
            ..moveTo(cx - 26.0, waterY - 12.0)
            ..quadraticBezierTo(cx - 4.0, waterY - 84.0, cx + 34.0, waterY - 92.0)
            ..quadraticBezierTo(cx + 12.0, waterY - 38.0, cx + 22.0, waterY - 12.0)
            ..close();
          // Wooden dhow hull & mast.
          _trimPath
            ..moveTo(cx - 32.0, waterY - 8.0)
            ..lineTo(cx + 34.0, waterY - 10.0)
            ..lineTo(cx + 22.0, waterY + 6.0)
            ..lineTo(cx - 20.0, waterY + 6.0)
            ..close();
          _windowPath.addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(cx - 10.0, waterY - 62.0, 22.0, 9.0),
              const Radius.circular(4.0),
            ),
          );
        }
        break;

      case PropGeneratorType.starsAndPlanets:
        // Twinkling four-point stars merged onto _mainPath.
        for (var i = 0; i < itemCount; i++) {
          final sx = tileStartX + rng.nextDouble() * tileW;
          final sy = 22.0 + rng.nextDouble() * (horizonY * 0.72);
          final r = 2.2 + rng.nextDouble() * 3.0;
          _mainPath
            ..moveTo(sx, sy - r)
            ..lineTo(sx + r * 0.45, sy)
            ..lineTo(sx, sy + r)
            ..lineTo(sx - r * 0.45, sy)
            ..close();
        }
        // Iconic ringed mini-planet in cosmic orbit view.
        final px = tileStartX + tileW * 0.34;
        final py = horizonY * 0.28;
        _windowPath.addOval(Rect.fromCircle(center: Offset(px, py), radius: 22.0));
        _strokePath
          ..moveTo(px - 36.0, py + 6.0)
          ..quadraticBezierTo(px, py - 10.0, px + 36.0, py + 6.0);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant ParallaxLayerPainter oldDelegate) {
    return oldDelegate.layer.id != layer.id ||
        (oldDelegate.cameraWorldX - cameraWorldX).abs() > 0.25;
  }
}

/// Renders the foreground walking ground track and surface details matching [groundType].
class StageGroundPainter extends CustomPainter {
  /// Creates a scrolling ground painter.
  StageGroundPainter({
    required this.groundType,
    required this.palette,
    required this.cameraWorldX,
    this.groundTopRatio = 0.76,
    super.repaint,
  });

  final GroundType groundType;
  final WorldPalette palette;
  final double cameraWorldX;
  final double groundTopRatio;

  static final Paint _basePaint = Paint()..style = PaintingStyle.fill;
  static final Paint _secondaryPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _stripePaint = Paint()..style = PaintingStyle.fill;
  static final Paint _inkStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.2
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    final topY = size.height * groundTopRatio;
    final groundH = size.height - topY;
    final primary = Color(palette.groundPrimaryArgb);
    final secondary = Color(palette.groundSecondaryArgb);
    final ink = Color(palette.inkArgb);

    _basePaint.color = primary;
    _secondaryPaint.color = secondary;
    _stripePaint.color = Color(palette.accentPrimaryArgb);
    _inkStrokePaint
      ..color = ink
      ..strokeWidth = 3.2;

    // Lower earth/deck fill.
    canvas.drawRect(Rect.fromLTRB(0.0, topY, size.width, size.height), _basePaint);

    // Sub-surface lip strip near horizon.
    canvas.drawRect(
      Rect.fromLTRB(0.0, topY + 26.0, size.width, size.height),
      _secondaryPaint.withValuesSafe(0.85),
    );

    const tileSpan = 72.0;
    final offset = cameraWorldX - (cameraWorldX / tileSpan).floorToDouble() * tileSpan;
    final count = (size.width / tileSpan).ceil() + 2;

    switch (groundType) {
      case GroundType.sidewalk:
        // Nairobi curbstone joints + chalky tile grooves.
        for (var i = 0; i < count; i++) {
          final x = i * tileSpan - offset;
          canvas.drawLine(
            Offset(x, topY),
            Offset(x - 10.0, topY + 26.0),
            _inkStrokePaint,
          );
          if (i.isEven) {
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(x + 14.0, topY + 38.0, 26.0, 9.0),
                const Radius.circular(4.0),
              ),
              _stripePaint,
            );
          }
        }
        break;

      case GroundType.matatuAisle:
        // Matatu ribbed steel floor + bright yellow caution edge stripe.
        canvas.drawRect(
          Rect.fromLTRB(0.0, topY + 4.0, size.width, topY + 12.0),
          _stripePaint,
        );
        for (var i = 0; i < count; i++) {
          final x = i * tileSpan - offset;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x + 8.0, topY + 20.0, 42.0, 6.0),
              const Radius.circular(3.0),
            ),
            _basePaint,
          );
        }
        break;

      case GroundType.gardenTurf:
        // Lawn tufts + festive wedding dance tiles.
        for (var i = 0; i < count; i++) {
          final x = i * tileSpan - offset;
          if (i.isEven) {
            canvas.drawRect(
              Rect.fromLTWH(x, topY, tileSpan * 0.9, 18.0),
              _stripePaint,
            );
          }
          canvas.drawCircle(Offset(x + 18.0, topY + 34.0), 5.0, _basePaint);
        }
        break;

      case GroundType.dhowDeck:
        // Warm teak timber plank seams & copper rivet dots.
        for (var i = 0; i < count; i++) {
          final x = i * tileSpan - offset;
          canvas.drawLine(
            Offset(x, topY),
            Offset(x - 6.0, topY + groundH),
            _inkStrokePaint,
          );
          canvas.drawCircle(Offset(x + 10.0, topY + 12.0), 2.5, _inkStrokePaint);
        }
        break;

      case GroundType.savannahTrail:
        // Packed red earth pebbles & dry grass tufts.
        for (var i = 0; i < count; i++) {
          final x = i * tileSpan - offset;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x + 14.0, topY + 14.0, 18.0, 7.0),
              const Radius.circular(3.5),
            ),
            _secondaryPaint,
          );
        }
        break;

      case GroundType.orbitStation:
        // Tech deck plates + glowing cyan conduit seams.
        canvas.drawRect(
          Rect.fromLTRB(0.0, topY + 10.0, size.width, topY + 14.0),
          _stripePaint,
        );
        for (var i = 0; i < count; i++) {
          final x = i * tileSpan - offset;
          canvas.drawLine(
            Offset(x, topY),
            Offset(x + 14.0, topY + 26.0),
            _inkStrokePaint,
          );
        }
        break;
    }

    // Crisp horizon ground ink line separating sky/props from walkable ground.
    canvas.drawLine(
      Offset(0.0, topY),
      Offset(size.width, topY),
      _inkStrokePaint..strokeWidth = 3.5,
    );
  }

  @override
  bool shouldRepaint(covariant StageGroundPainter oldDelegate) {
    return oldDelegate.groundType != groundType ||
        (oldDelegate.cameraWorldX - cameraWorldX).abs() > 0.25;
  }
}

extension _PaintCopyHelper on Paint {
  Paint withValuesSafe(double alpha) => this..color = color.withValues(alpha: alpha);
}

class _AmbientMote {
  _AmbientMote({
    required this.xFrac,
    required this.yFrac,
    required this.vx,
    required this.vy,
    required this.radius,
    required this.phase,
    required this.colorIndex,
  });

  double xFrac;
  double yFrac;
  final double vx;
  final double vy;
  final double radius;
  final double phase;
  final int colorIndex;
}

/// Fixed-pool ambient atmosphere particle stepper & painter supporting dust,
/// confetti, sea spray, fireflies, and orbital floating debris.
class AmbientParticleSystem {
  /// Creates an ambient particle field seeded deterministically.
  AmbientParticleSystem({int seed = 55}) {
    final rng = math.Random(seed);
    _motes = List<_AmbientMote>.generate(StageConfig.ambientParticlesHigh, (i) {
      return _AmbientMote(
        xFrac: rng.nextDouble(),
        yFrac: 0.08 + rng.nextDouble() * 0.72,
        vx: -0.04 - rng.nextDouble() * 0.09,
        vy: (rng.nextDouble() - 0.5) * 0.03,
        radius: 2.2 + rng.nextDouble() * 3.0,
        phase: rng.nextDouble() * math.pi * 2.0,
        colorIndex: i % 3,
      );
    }, growable: false);
  }

  late final List<_AmbientMote> _motes;
  double _elapsed = 0.0;

  /// Advances ambient particle drifts over [dt] scaled by camera scroll [pace].
  void step(double dt, {double pace = 1.0}) {
    if (!dt.isFinite || dt <= 0.0) {
      return;
    }
    _elapsed += dt;
    final scrollDrift = pace.clamp(0.4, 2.0);
    for (var i = 0; i < _motes.length; i++) {
      final m = _motes[i];
      m.xFrac += m.vx * dt * scrollDrift;
      m.yFrac += m.vy * dt + math.sin(_elapsed * 2.2 + m.phase) * 0.008 * dt;
      if (m.xFrac < -0.05) {
        m.xFrac += 1.1;
      } else if (m.xFrac > 1.05) {
        m.xFrac -= 1.1;
      }
      if (m.yFrac < 0.06) {
        m.yFrac = 0.76;
      } else if (m.yFrac > 0.78) {
        m.yFrac = 0.08;
      }
    }
  }

  /// Active mote count permitted for [tier].
  static int countForTier(QualityTier tier) => switch (tier) {
    QualityTier.high => StageConfig.ambientParticlesHigh,
    QualityTier.medium => StageConfig.ambientParticlesMedium,
    QualityTier.low => StageConfig.ambientParticlesLow,
  };
}

/// Paints [AmbientParticleSystem] using precreated [Paint] objects.
class AmbientParticlePainter extends CustomPainter {
  /// Creates an ambient atmosphere particle painter.
  AmbientParticlePainter({
    required this.system,
    required this.type,
    required this.palette,
    required this.qualityTier,
    required this.timeSeconds,
    super.repaint,
  });

  final AmbientParticleSystem system;
  final AmbientParticleType type;
  final WorldPalette palette;
  final QualityTier qualityTier;
  final double timeSeconds;

  static final Paint _p0 = Paint()..style = PaintingStyle.fill;
  static final Paint _p1 = Paint()..style = PaintingStyle.fill;
  static final Paint _p2 = Paint()..style = PaintingStyle.fill;

  @override
  void paint(Canvas canvas, Size size) {
    final activeCount = AmbientParticleSystem.countForTier(qualityTier);
    switch (type) {
      case AmbientParticleType.dust:
        _p0.color = const Color(0xFFFFF3CC).withValues(alpha: 0.55);
        _p1.color = Color(palette.accentPrimaryArgb).withValues(alpha: 0.40);
        _p2.color = const Color(0xFFFFFFFF).withValues(alpha: 0.45);
        break;
      case AmbientParticleType.confetti:
        _p0.color = Color(palette.accentPrimaryArgb).withValues(alpha: 0.85);
        _p1.color = Color(palette.accentSecondaryArgb).withValues(alpha: 0.85);
        _p2.color = Color(palette.celestialArgb).withValues(alpha: 0.85);
        break;
      case AmbientParticleType.seaSpray:
        _p0.color = const Color(0xFFFFFFFF).withValues(alpha: 0.72);
        _p1.color = const Color(0xFFD9FBFA).withValues(alpha: 0.62);
        _p2.color = Color(palette.accentPrimaryArgb).withValues(alpha: 0.45);
        break;
      case AmbientParticleType.fireflies:
        _p0.color = const Color(0xFFFFEA61).withValues(alpha: 0.88);
        _p1.color = const Color(0xFFFFB648).withValues(alpha: 0.78);
        _p2.color = const Color(0xFFFFFFFF).withValues(alpha: 0.65);
        break;
      case AmbientParticleType.floatingDebris:
        _p0.color = const Color(0xFF52E5D5).withValues(alpha: 0.72);
        _p1.color = const Color(0xFFFFE082).withValues(alpha: 0.70);
        _p2.color = const Color(0xFFD7ECFF).withValues(alpha: 0.55);
        break;
    }

    for (var i = 0; i < activeCount; i++) {
      final m = system._motes[i];
      final paint = switch (m.colorIndex) {
        0 => _p0,
        1 => _p1,
        _ => _p2,
      };
      final pos = Offset(m.xFrac * size.width, m.yFrac * size.height);
      if (type == AmbientParticleType.confetti) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: pos, width: m.radius * 2.2, height: m.radius * 1.1),
            const Radius.circular(1.5),
          ),
          paint,
        );
      } else if (type == AmbientParticleType.fireflies) {
        final twinkle = 0.5 + 0.5 * math.sin(timeSeconds * 4.5 + m.phase);
        canvas.drawCircle(pos, m.radius * (0.7 + 0.6 * twinkle), paint);
      } else {
        canvas.drawCircle(pos, m.radius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant AmbientParticlePainter oldDelegate) =>
      oldDelegate.timeSeconds != timeSeconds ||
      oldDelegate.type != type ||
      oldDelegate.qualityTier != qualityTier;
}

/// Complete layered stage canvas isolating sky, each parallax layer, ground,
/// character/customer foreground, and ambient particles inside [RepaintBoundary]s
/// while applying smooth [StageCamera] zoom/follow transforms.
class StageViewport extends StatelessWidget {
  /// Creates a multi-layer side-scrolling stage viewport.
  const StageViewport({
    super.key,
    required this.world,
    required this.cameraWorldX,
    required this.cameraZoom,
    required this.qualityTier,
    required this.ambientSystem,
    required this.timeSeconds,
    required this.foregroundPainter,
    this.repaintListenable,
  });

  final WorldSpec world;
  final double cameraWorldX;
  final double cameraZoom;
  final QualityTier qualityTier;
  final AmbientParticleSystem ambientSystem;
  final double timeSeconds;
  final CustomPainter foregroundPainter;
  final Listenable? repaintListenable;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final pivotX = size.width * 0.42;
          final pivotY = size.height * 0.72;
          final zoomedMatrix = Matrix4.identity()
            ..translateByDouble(pivotX, pivotY, 0.0, 1.0)
            ..scaleByDouble(cameraZoom, cameraZoom, 1.0, 1.0)
            ..translateByDouble(-pivotX, -pivotY, 0.0, 1.0);

          return Transform(
            transform: zoomedMatrix,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                RepaintBoundary(
                  child: CustomPaint(
                    painter: StageBackdropPainter(world: world),
                  ),
                ),
                for (final layer in world.layers)
                  RepaintBoundary(
                    child: CustomPaint(
                      painter: ParallaxLayerPainter(
                        layer: layer,
                        inkArgb: world.palette.inkArgb,
                        cameraWorldX: cameraWorldX,
                      ),
                    ),
                  ),
                RepaintBoundary(
                  child: CustomPaint(
                    painter: StageGroundPainter(
                      groundType: world.groundType,
                      palette: world.palette,
                      cameraWorldX: cameraWorldX,
                    ),
                  ),
                ),
                RepaintBoundary(
                  child: CustomPaint(painter: foregroundPainter),
                ),
                RepaintBoundary(
                  child: CustomPaint(
                    painter: AmbientParticlePainter(
                      system: ambientSystem,
                      type: world.ambientParticle,
                      palette: world.palette,
                      qualityTier: qualityTier,
                      timeSeconds: timeSeconds,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
