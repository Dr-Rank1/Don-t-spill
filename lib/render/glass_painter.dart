import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../game/hello_glass_controller.dart';
import '../sim/glass_shape.dart';
import '../sim/ice_floater_sim.dart';
import '../sim/juice_state.dart';
import '../sim/liquid_spec.dart';
import '../sim/tray_spec.dart';
import '../ui/theme.dart';
import 'drink_accents_painter.dart';
import 'liquid_painter.dart';
import 'particles.dart';

export '../sim/glass_shape.dart' show GlassShape, GlassShapeSpec;

/// Precomputed pixel geometry for a [GlassShapeSpec] in tray-local coordinates.
class GlassGeometry {
  /// Builds vessel paths scaled from [spec] physical meters using [pxPerMeter].
  GlassGeometry({
    required this.spec,
    required this.pxPerMeter,
    double trayPaddingPx = 26.0,
  }) : interiorHeightPx = spec.rimHeightMeters * pxPerMeter,
       baseWidthPx = spec.interiorWidthMeters * pxPerMeter,
       topHalfWidthPx =
           (spec.interiorWidthMeters * spec.topWidthFactor * pxPerMeter) * 0.5,
       bottomHalfWidthPx =
           (spec.interiorWidthMeters * spec.bottomWidthFactor * pxPerMeter) *
           0.5 {
    final topY = -interiorHeightPx - 8.0;
    const bottomY = -8.0;
    final cornerR = (bottomHalfWidthPx * 2.0 * spec.bottomCornerRatio).clamp(
      3.0,
      18.0,
    );

    interiorBounds = Rect.fromLTRB(
      -topHalfWidthPx,
      topY,
      topHalfWidthPx,
      bottomY,
    );

    interiorClipPath = Path()
      ..moveTo(-topHalfWidthPx, topY)
      ..lineTo(topHalfWidthPx, topY)
      ..lineTo(bottomHalfWidthPx, bottomY - cornerR)
      ..quadraticBezierTo(
        bottomHalfWidthPx,
        bottomY,
        bottomHalfWidthPx - cornerR,
        bottomY,
      )
      ..lineTo(-bottomHalfWidthPx + cornerR, bottomY)
      ..quadraticBezierTo(
        -bottomHalfWidthPx,
        bottomY,
        -bottomHalfWidthPx,
        bottomY - cornerR,
      )
      ..close();

    final wallPad = spec.wallThicknessPx;
    final outerBottomR = cornerR + wallPad * 0.6;
    outerBodyPath = Path()
      ..moveTo(-topHalfWidthPx - wallPad, topY)
      ..lineTo(topHalfWidthPx + wallPad, topY)
      ..lineTo(bottomHalfWidthPx + wallPad, bottomY + wallPad - outerBottomR)
      ..quadraticBezierTo(
        bottomHalfWidthPx + wallPad,
        bottomY + wallPad,
        bottomHalfWidthPx + wallPad - outerBottomR,
        bottomY + wallPad,
      )
      ..lineTo(-bottomHalfWidthPx - wallPad + outerBottomR, bottomY + wallPad)
      ..quadraticBezierTo(
        -bottomHalfWidthPx - wallPad,
        bottomY + wallPad,
        -bottomHalfWidthPx - wallPad,
        bottomY + wallPad - outerBottomR,
      )
      ..close();

    trayHalfWidthPx = math.max(topHalfWidthPx, bottomHalfWidthPx) + trayPaddingPx;
  }

  /// Source shape specification.
  final GlassShapeSpec spec;

  /// Scale factor mapping physical meters to logical pixels.
  final double pxPerMeter;

  /// Interior height of the vessel in pixels.
  final double interiorHeightPx;

  /// Nominal interior width in pixels.
  final double baseWidthPx;

  /// Interior half-width at the top rim.
  final double topHalfWidthPx;

  /// Interior half-width at the base floor.
  final double bottomHalfWidthPx;

  /// Tray coaster half-width beneath the vessel.
  late final double trayHalfWidthPx;

  /// Axis-aligned bounding rectangle of the clipped interior liquid region.
  late final Rect interiorBounds;

  /// Clipped interior path defining the fluid container.
  late final Path interiorClipPath;

  /// Outer silhouette path including wall thickness.
  late final Path outerBodyPath;

  /// Interpolates interior width (px) at normalized height [yNorm] in `[0, 1]`.
  double interiorWidthAtYNorm(double yNorm) {
    final t = yNorm.clamp(0.0, 1.0);
    final half = bottomHalfWidthPx + (topHalfWidthPx - bottomHalfWidthPx) * t;
    return half * 2.0;
  }
}

/// Renders any of the 4 playable [GlassShape]s in three clean passes:
/// back wall -> clipped liquid + interior bubbles -> front glass highlights,
/// wall thickness, and soft shadow (zero `saveLayer`, zero `BackdropFilter`).
class GlassPainter {
  /// Creates a reusable glass vessel painter.
  const GlassPainter();

  static final Map<int, GlassGeometry> _geometryCache = <int, GlassGeometry>{};

  static final Paint _shadowPaint = Paint()
    ..color = AppColors.ink.withValues(alpha: 0.12)
    ..style = PaintingStyle.fill;
  static final Paint _fillScratch = Paint()..style = PaintingStyle.fill;
  static final Paint _strokeScratch = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  static final Paint _strokeButtPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.butt
    ..strokeJoin = StrokeJoin.miter;
  static final Path _handleScratchPath = Path()..fillType = PathFillType.evenOdd;
  static final Path _sleeveScratchPath = Path();

  /// Computes [GlassGeometry] fitting comfortably inside [canvasSize].
  static GlassGeometry buildGeometry({
    required Size canvasSize,
    required GlassShape shape,
    double heightOccupancy = 0.56,
    double trayPaddingPx = 26.0,
  }) {
    final shapeSpec = GlassShapeSpec.forShape(shape);
    final unit = math.min(canvasSize.width, canvasSize.height);
    final heightScale =
        (unit * heightOccupancy) / math.max(0.08, shapeSpec.rimHeightMeters);
    final maxWidthMeters =
        shapeSpec.interiorWidthMeters * math.max(1.0, shapeSpec.topWidthFactor);
    final widthScale = (unit * 0.66) / math.max(0.06, maxWidthMeters);
    final pxPerMeter = math.min(heightScale, widthScale);
    return GlassGeometry(
      spec: shapeSpec,
      pxPerMeter: pxPerMeter,
      trayPaddingPx: trayPaddingPx,
    );
  }

  /// Cached variant of [buildGeometry] avoiding per-frame [Path] allocation.
  static GlassGeometry buildGeometryCached({
    required Size canvasSize,
    required GlassShape shape,
    double heightOccupancy = 0.56,
    double trayPaddingPx = 26.0,
  }) {
    final key = Object.hash(
      canvasSize.width.roundToDouble(),
      canvasSize.height.roundToDouble(),
      shape,
      heightOccupancy,
      trayPaddingPx,
    );
    final cached = _geometryCache[key];
    if (cached != null) {
      return cached;
    }
    if (_geometryCache.length >= 24) {
      _geometryCache.clear();
    }
    final built = buildGeometry(
      canvasSize: canvasSize,
      shape: shape,
      heightOccupancy: heightOccupancy,
      trayPaddingPx: trayPaddingPx,
    );
    _geometryCache[key] = built;
    return built;
  }

  /// Draws soft ground shadow directly under the tilted tray pivot.
  void paintGroundShadow(
    Canvas canvas,
    Offset trayPivot,
    GlassGeometry geometry,
  ) {
    final shadowRect = Rect.fromCenter(
      center: Offset(trayPivot.dx, trayPivot.dy + 14.0),
      width: geometry.trayHalfWidthPx * 1.9,
      height: 14.0,
    );
    canvas.drawOval(shadowRect, _shadowPaint);
  }

  /// Pass 1: Draws tray base (when [paintTray] is true), mug handle back, and vessel back wall.
  void paintBackWall(
    Canvas canvas,
    GlassGeometry geometry, {
    bool isCaution = false,
    TraySpec tray = TraySpec.standard,
    bool paintTray = true,
  }) {
    final spec = geometry.spec;
    final bounds = geometry.interiorBounds;

    if (spec.hasHandle) {
      _paintMugHandle(canvas, geometry, bounds);
    }

    // Outer glass/ceramic wall thickness silhouette.
    final wallColor = switch (spec.shape) {
      GlassShape.mug => const Color(0xFFF6ECDC),
      GlassShape.wideBowl => const Color(0xFFF3E4CE),
      GlassShape.paperCup => const Color(0xFFF8F1E3),
      GlassShape.tumbler || GlassShape.tallGlass => const Color(0xFFEAF7FA),
    };
    _fillScratch.color = wallColor;
    canvas.drawPath(geometry.outerBodyPath, _fillScratch);

    // Recessed back interior tone so translucent drinks show depth.
    _fillScratch.color = spec.isOpaqueWall
        ? const Color(0xFFEBDCC4)
        : const Color(0xB8FFFFFF);
    canvas.drawPath(geometry.interiorClipPath, _fillScratch);

    // Subtle internal 85% / 50% glass etch lines on transparent vessels.
    if (!spec.isOpaqueWall) {
      _strokeButtPaint
        ..color = AppColors.outlineMuted.withValues(alpha: 0.65)
        ..strokeWidth = 1.4;
      final y85 = bounds.bottom - bounds.height * 0.85;
      final w85 = geometry.interiorWidthAtYNorm(0.85) * 0.36;
      canvas.drawLine(Offset(-w85, y85), Offset(w85, y85), _strokeButtPaint);
    }

    if (paintTray) {
      paintTrayPlatter(
        canvas,
        halfWidthPx: geometry.trayHalfWidthPx,
        bottomHalfWidthPx: geometry.bottomHalfWidthPx,
        isCaution: isCaution,
        tray: tray,
      );
    }
  }

  /// Paints the tray platter centered horizontally under single or triple cups.
  void paintTrayPlatter(
    Canvas canvas, {
    required double halfWidthPx,
    double bottomHalfWidthPx = 24.0,
    bool isCaution = false,
    TraySpec tray = TraySpec.standard,
  }) {
    final trayRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(-halfWidthPx, -4.0, halfWidthPx, 10.0),
      const Radius.circular(7.0),
    );
    _fillScratch.color = isCaution ? AppColors.coralAlert : Color(tray.colorArgb);
    canvas.drawRRect(trayRect, _fillScratch);

    if (tray.hasGripPattern && !isCaution) {
      _fillScratch.color = Color(tray.accentArgb);
      for (var gx = -halfWidthPx + 12.0; gx <= halfWidthPx - 12.0; gx += 12.0) {
        canvas.drawCircle(Offset(gx, 3.0), 1.9, _fillScratch);
      }
    }

    if (tray.hasOrnateRim && !isCaution) {
      _strokeScratch
        ..color = Color(tray.accentArgb)
        ..strokeWidth = 2.0;
      canvas.drawLine(
        Offset(-halfWidthPx + 6.0, -1.0),
        Offset(halfWidthPx - 6.0, -1.0),
        _strokeScratch,
      );
    }

    _strokeScratch
      ..color = AppColors.ink
      ..strokeWidth = 3.5;
    canvas.drawRRect(trayRect, _strokeScratch);

    if (tray.hasDuckProp) {
      _paintRubberDuckProp(
        canvas,
        Offset(math.max(bottomHalfWidthPx + 13.0, halfWidthPx - 11.0), -4.0),
        scale: (halfWidthPx / 64.0).clamp(0.75, 1.15),
      );
    }
  }

  /// Pass 3: Draws front glass highlights, thickness, paper sleeve/rolled rim,
  /// soft inner rim shading, crisp ink outline, and near-rim edge drip bead.
  void paintFrontGlass(
    Canvas canvas,
    GlassGeometry geometry, {
    required double nearRimRatio,
    LiquidSpec? liquidSpec,
  }) {
    final spec = geometry.spec;
    final bounds = geometry.interiorBounds;
    final wall = spec.wallThicknessPx;

    // Soft translucent sleeve band on Paper Cup (in front of liquid like real cup).
    if (spec.hasSleeve) {
      _paintPaperCupSleeve(canvas, geometry, bounds);
    }

    // Inner glass wall specular & thickness highlights (translucent vessels).
    if (!spec.isOpaqueWall) {
      // Soft right-side inner thickness shadow.
      _strokeScratch
        ..color = AppColors.ink.withValues(alpha: 0.07)
        ..strokeWidth = 5.0;
      canvas.drawLine(
        Offset(geometry.topHalfWidthPx - 5.0, bounds.top + 12.0),
        Offset(geometry.bottomHalfWidthPx - 5.0, bounds.bottom - 12.0),
        _strokeScratch,
      );

      // Bold sunlit specular reflection on left wall.
      _strokeScratch
        ..color = AppColors.cardWhite.withValues(alpha: 0.65)
        ..strokeWidth = 4.5;
      canvas.drawLine(
        Offset(-geometry.topHalfWidthPx * 0.72, bounds.top + 16.0),
        Offset(-geometry.bottomHalfWidthPx * 0.68, bounds.bottom - 18.0),
        _strokeScratch,
      );

      // Secondary slim reflection streak on right.
      _strokeScratch
        ..color = AppColors.cardWhite.withValues(alpha: 0.35)
        ..strokeWidth = 2.2;
      canvas.drawLine(
        Offset(geometry.topHalfWidthPx * 0.78, bounds.top + 24.0),
        Offset(geometry.bottomHalfWidthPx * 0.74, bounds.bottom - 28.0),
        _strokeScratch,
      );
    } else if (spec.shape == GlassShape.mug || spec.shape == GlassShape.wideBowl) {
      // Ceramic highlight band on left side of mug / wide bowl.
      _strokeScratch
        ..color = AppColors.cardWhite.withValues(alpha: 0.55)
        ..strokeWidth = 5.5;
      canvas.drawLine(
        Offset(-geometry.topHalfWidthPx * 0.72, bounds.top + 14.0),
        Offset(-geometry.bottomHalfWidthPx * 0.72, bounds.bottom - 16.0),
        _strokeScratch,
      );
      if (spec.shape == GlassShape.wideBowl) {
        _strokeScratch
          ..color = AppColors.coastalTeal.withValues(alpha: 0.85)
          ..strokeWidth = 3.2;
        canvas.drawLine(
          Offset(-geometry.topHalfWidthPx - 1.0, bounds.top + 9.0),
          Offset(geometry.topHalfWidthPx + 1.0, bounds.top + 9.0),
          _strokeScratch,
        );
      }
    }

    // Thick soft warm-espresso outer outline.
    _strokeScratch
      ..color = AppColors.ink
      ..strokeWidth = wall >= 5.5 ? 4.2 : 3.6;
    canvas.drawPath(geometry.outerBodyPath, _strokeScratch);

    // Snap-on takeaway dome lid (`Lidded Paper Cup`), rolled lip, or rim sheen.
    if (spec.hasLid) {
      _paintTakeawayLid(canvas, geometry, bounds, wall);
    } else if (spec.hasRolledRim) {
      final rimLip = RRect.fromRectAndRadius(
        Rect.fromLTRB(
          -geometry.topHalfWidthPx - wall - 3.5,
          bounds.top - 5.0,
          geometry.topHalfWidthPx + wall + 3.5,
          bounds.top + 4.5,
        ),
        const Radius.circular(5.0),
      );
      _fillScratch.color = AppColors.cardWhite;
      canvas.drawRRect(rimLip, _fillScratch);
      _strokeScratch
        ..color = AppColors.ink
        ..strokeWidth = 3.2;
      canvas.drawRRect(rimLip, _strokeScratch);
    } else {
      _strokeScratch
        ..color = AppColors.cardWhite.withValues(alpha: 0.85)
        ..strokeWidth = 2.6;
      canvas.drawLine(
        Offset(-geometry.topHalfWidthPx + 4.0, bounds.top + 3.5),
        Offset(geometry.topHalfWidthPx - 4.0, bounds.top + 3.5),
        _strokeScratch,
      );
    }

    // Rim drip bead indicator while liquid exceeds 90% of rim height.
    if (nearRimRatio > RenderQualityConfig.edgeDripThresholdRatio &&
        liquidSpec != null) {
      final dripColor = Color(liquidSpec.colorStops.first);
      final beadCenter = Offset(
        geometry.topHalfWidthPx + wall * 0.7,
        bounds.top + 12.0,
      );
      _fillScratch.color = dripColor.withValues(alpha: 0.95);
      canvas.drawCircle(beadCenter, 4.2, _fillScratch);
      _strokeScratch
        ..color = AppColors.ink
        ..strokeWidth = 1.6;
      canvas.drawCircle(beadCenter, 4.2, _strokeScratch);
    }
  }

  void _paintMugHandle(
    Canvas canvas,
    GlassGeometry geometry,
    Rect bounds,
  ) {
    final rightX = geometry.topHalfWidthPx + geometry.spec.wallThicknessPx;
    final topY = bounds.top + bounds.height * 0.18;
    final botY = bounds.bottom - bounds.height * 0.20;
    final handleLoop = RRect.fromRectAndRadius(
      Rect.fromLTRB(rightX - 6.0, topY, rightX + 26.0, botY),
      const Radius.circular(14.0),
    );
    final innerHole = RRect.fromRectAndRadius(
      Rect.fromLTRB(rightX + 2.0, topY + 11.0, rightX + 16.0, botY - 11.0),
      const Radius.circular(8.0),
    );

    _handleScratchPath
      ..reset()
      ..fillType = PathFillType.evenOdd
      ..addRRect(handleLoop)
      ..addRRect(innerHole);

    _fillScratch.color = const Color(0xFFF6ECDC);
    canvas.drawPath(_handleScratchPath, _fillScratch);
    _strokeButtPaint
      ..color = AppColors.ink
      ..strokeWidth = 3.8;
    canvas.drawRRect(handleLoop, _strokeButtPaint);
    _strokeButtPaint.strokeWidth = 3.0;
    canvas.drawRRect(innerHole, _strokeButtPaint);
  }

  void _paintPaperCupSleeve(
    Canvas canvas,
    GlassGeometry geometry,
    Rect bounds,
  ) {
    const topFrac = 0.64;
    const botFrac = 0.24;
    final yTop = bounds.bottom - bounds.height * topFrac;
    final yBot = bounds.bottom - bounds.height * botFrac;
    final wTop = geometry.interiorWidthAtYNorm(topFrac) * 0.5 + 3.5;
    final wBot = geometry.interiorWidthAtYNorm(botFrac) * 0.5 + 3.5;

    _sleeveScratchPath
      ..reset()
      ..moveTo(-wTop, yTop)
      ..lineTo(wTop, yTop)
      ..lineTo(wBot, yBot)
      ..lineTo(-wBot, yBot)
      ..close();

    _fillScratch.color = const Color(0xFFD99B58);
    canvas.drawPath(_sleeveScratchPath, _fillScratch);
    _strokeScratch
      ..color = AppColors.ink
      ..strokeWidth = 2.6;
    canvas.drawPath(_sleeveScratchPath, _strokeScratch);

    // Simple emblem circle on sleeve (clean daylight style).
    final centerY = (yTop + yBot) * 0.5;
    _fillScratch.color = AppColors.coastalTeal;
    canvas.drawCircle(Offset(0.0, centerY), 9.0, _fillScratch);
    _strokeScratch.strokeWidth = 2.0;
    canvas.drawCircle(Offset(0.0, centerY), 9.0, _strokeScratch);
  }

  void _paintTakeawayLid(
    Canvas canvas,
    GlassGeometry geometry,
    Rect bounds,
    double wall,
  ) {
    final collar = RRect.fromRectAndRadius(
      Rect.fromLTRB(
        -geometry.topHalfWidthPx - wall - 4.0,
        bounds.top - 6.0,
        geometry.topHalfWidthPx + wall + 4.0,
        bounds.top + 4.0,
      ),
      const Radius.circular(4.5),
    );
    final dome = RRect.fromRectAndCorners(
      Rect.fromLTRB(
        -geometry.topHalfWidthPx - 1.0,
        bounds.top - 15.0,
        geometry.topHalfWidthPx + 1.0,
        bounds.top - 4.0,
      ),
      topLeft: const Radius.circular(7.0),
      topRight: const Radius.circular(7.0),
    );
    _fillScratch.color = const Color(0xFFFDF8EE);
    canvas.drawRRect(dome, _fillScratch);
    _strokeScratch
      ..color = AppColors.ink
      ..strokeWidth = 3.0;
    canvas.drawRRect(dome, _strokeScratch);
    _fillScratch.color = Colors.white;
    canvas.drawRRect(collar, _fillScratch);
    canvas.drawRRect(collar, _strokeScratch);

    // Small raised sip spout on right side of lid.
    _fillScratch.color = AppColors.ink;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(geometry.topHalfWidthPx * 0.42, bounds.top - 18.0, 9.0, 4.0),
        const Radius.circular(2.0),
      ),
      _fillScratch,
    );
  }

  void _paintRubberDuckProp(Canvas canvas, Offset baseCenter, {required double scale}) {
    canvas.save();
    canvas.translate(baseCenter.dx, baseCenter.dy);
    canvas.scale(scale);

    _strokeScratch
      ..color = AppColors.ink
      ..strokeWidth = 2.0;

    // Plump oval duck body perched on tray rim.
    final body = Rect.fromCenter(center: const Offset(0.0, -5.5), width: 15.0, height: 11.0);
    _fillScratch.color = const Color(0xFFFFD83B);
    canvas.drawOval(body, _fillScratch);
    canvas.drawOval(body, _strokeScratch);

    // Duck head + orange bill + bright ink eye.
    const headCenter = Offset(3.5, -13.0);
    canvas.drawCircle(headCenter, 5.2, _fillScratch);
    canvas.drawCircle(headCenter, 5.2, _strokeScratch);
    final bill = Rect.fromCenter(center: const Offset(9.0, -12.5), width: 5.5, height: 3.0);
    _fillScratch.color = AppColors.coralAlert;
    canvas.drawOval(bill, _fillScratch);
    canvas.drawOval(bill, _strokeScratch);
    _fillScratch.color = AppColors.ink;
    canvas.drawCircle(const Offset(5.0, -14.0), 1.2, _fillScratch);

    canvas.restore();
  }
}

/// Complete scene CustomPainter combining [GlassPainter], [LiquidPainter],
/// [ParticleSystem], and [PuddlePainter] in one zero-`saveLayer` pipeline.
class DrinkScenePainter extends CustomPainter {
  /// Creates a composite drink scene painter.
  DrinkScenePainter({
    required this.shape,
    required this.spec,
    required this.heights,
    required this.foam,
    required this.trayAngleRad,
    required this.sloshEnergy,
    required this.nearRimRatio,
    required this.totalSpilled,
    required this.rimVolume,
    required this.timeSeconds,
    required this.qualityTier,
    required this.liquidPainter,
    this.tray = TraySpec.standard,
    this.iceSim,
    this.cherryAttached = false,
    this.cherryXNorm = 0.5,
    this.cherryYFrac = 0.85,
    this.cherryAngleRad = 0.0,
    this.trailSamples,
    this.shaderCache,
    this.particles,
    this.forceTierA = false,
    super.repaint,
  });

  final GlassShape shape;
  final LiquidSpec spec;
  final Float64List heights;
  final Float64List foam;
  final double trayAngleRad;
  final double sloshEnergy;
  final double nearRimRatio;
  final double totalSpilled;
  final double rimVolume;
  final double timeSeconds;
  final QualityTier qualityTier;
  final LiquidPainter liquidPainter;
  final TraySpec tray;
  final IceFloaterSim? iceSim;
  final bool cherryAttached;
  final double cherryXNorm;
  final double cherryYFrac;
  final double cherryAngleRad;
  final List<TrayTrailSample>? trailSamples;
  final LiquidShaderCache? shaderCache;
  final ParticleSystem? particles;
  final bool forceTierA;

  static const GlassPainter _glassPainter = GlassPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final geometry = GlassPainter.buildGeometryCached(
      canvasSize: size,
      shape: shape,
      heightOccupancy: 0.54,
    );
    final pivot = Offset(size.width * 0.5, size.height * 0.72);
    final floorY = size.height * 0.87;

    // Floor puddle underneath the tray/character.
    PuddlePainter.paint(
      canvas: canvas,
      floorCenter: Offset(pivot.dx, floorY),
      totalSpilled: totalSpilled,
      rimVolume: rimVolume,
      spec: spec,
    );

    _glassPainter.paintGroundShadow(canvas, pivot, geometry);

    if (trailSamples != null) {
      canvas.save();
      canvas.translate(pivot.dx, pivot.dy);
      DrinkAccentsPainter.paintTrayGhostTrail(
        canvas: canvas,
        samples: trailSamples!,
        nowSeconds: timeSeconds,
        arcRadiusPx: geometry.trayHalfWidthPx,
      );
      canvas.restore();
    }

    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(trayAngleRad);

    // Glowing Potion soft aura behind vessel (zero saveLayer).
    DrinkAccentsPainter.paintPotionGlow(
      canvas: canvas,
      interiorBounds: geometry.interiorBounds,
      spec: spec,
      timeSeconds: timeSeconds,
    );

    // 1. Back wall + tray.
    _glassPainter.paintBackWall(
      canvas,
      geometry,
      isCaution: nearRimRatio >= 0.92,
      tray: tray,
    );

    // 2. Clipped liquid (Tier A or Tier B) + clipped bubbles/pulp/sparkles + 1D ice cubes.
    canvas.save();
    canvas.clipPath(geometry.interiorClipPath);
    liquidPainter.paint(
      canvas: canvas,
      interiorBounds: geometry.interiorBounds,
      heights: heights,
      foam: foam,
      spec: spec,
      rimHeightMeters: geometry.spec.rimHeightMeters,
      sloshEnergy: sloshEnergy,
      timeSeconds: timeSeconds,
      qualityTier: qualityTier,
      shaderCache: shaderCache,
      forceTierA: forceTierA,
      paintInteriorBubbles: (c) {
        particles?.paintInterior(
          canvas: c,
          interiorBounds: geometry.interiorBounds,
          widthAtYNorm: geometry.interiorWidthAtYNorm,
        );
        if (iceSim != null && iceSim!.cubeCount > 0) {
          DrinkAccentsPainter.paintIceCubes(
            canvas: c,
            interiorBounds: geometry.interiorBounds,
            widthMeters: geometry.spec.interiorWidthMeters,
            rimHeightMeters: geometry.spec.rimHeightMeters,
            iceSim: iceSim!,
          );
        }
      },
    );
    canvas.restore();

    // Milkshake surface cherry drawn cleanly right on whipped cream crown.
    DrinkAccentsPainter.paintMilkshakeCherry(
      canvas: canvas,
      interiorBounds: geometry.interiorBounds,
      hasCherry: spec.hasCherry,
      cherryAttached: cherryAttached,
      cherryXNorm: cherryXNorm,
      cherryYFrac: cherryYFrac,
      cherryAngleRad: cherryAngleRad,
    );

    // 3. Front glass highlights, thickness, rolled rim / lid / sleeve, outline.
    _glassPainter.paintFrontGlass(
      canvas,
      geometry,
      nearRimRatio: nearRimRatio,
      liquidSpec: spec,
    );

    canvas.restore();

    // 4. Exterior particles (droplets, floor splats, steam wisps, foam blobs).
    if (particles != null) {
      canvas.save();
      canvas.translate(pivot.dx, pivot.dy);
      particles!.paintExterior(canvas);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant DrinkScenePainter oldDelegate) {
    return oldDelegate.shape != shape ||
        oldDelegate.spec != spec ||
        oldDelegate.tray.id != tray.id ||
        oldDelegate.trayAngleRad != trayAngleRad ||
        oldDelegate.sloshEnergy != sloshEnergy ||
        oldDelegate.nearRimRatio != nearRimRatio ||
        oldDelegate.totalSpilled != totalSpilled ||
        oldDelegate.cherryAttached != cherryAttached ||
        oldDelegate.cherryXNorm != cherryXNorm ||
        oldDelegate.timeSeconds != timeSeconds ||
        oldDelegate.qualityTier != qualityTier ||
        oldDelegate.forceTierA != forceTierA;
  }
}

/// Procedural CustomPainter for the "Hello Glass" calibration screen.
///
/// Renders a bright daylight protractor horizon, a serving tray base, and a
/// bold tapered glass outline with thick soft ink lines that tilt smoothly
/// with [HelloGlassController.renderRollRad] and lean with pitch.
class GlassOutlinePainter extends CustomPainter {
  /// Creates a glass outline painter listening to [controller] repaints.
  GlassOutlinePainter({required this.controller}) : super(repaint: controller);

  /// Controller providing interpolated roll and pitch angles.
  final HelloGlassController controller;

  final Paint _fillScratch = Paint()..style = PaintingStyle.fill;
  final Paint _strokeScratch = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final Path _glassScratchPath = Path();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.54);
    final unit = math.min(size.width, size.height);
    final rollRad = controller.renderRollRad;
    final pitchRad = controller.renderPitchRad;
    final isCaution = rollRad.abs() >= TiltConfig.tiltCautionRad;

    _paintBackdropHalo(canvas, center, unit);
    _paintProtractorArc(canvas, center, unit, rollRad, isCaution);
    _paintHorizonGuide(canvas, size, center);
    _paintTiltedTrayAndGlass(canvas, center, unit, rollRad, pitchRad, isCaution);
    _paintPitchPaceGauge(canvas, center, unit, pitchRad);
  }

  void _paintBackdropHalo(Canvas canvas, Offset center, double unit) {
    _fillScratch.color = AppColors.warmSand.withValues(alpha: 0.7);
    canvas.drawCircle(center, unit * 0.41, _fillScratch);

    _fillScratch.color = AppColors.cardWhite.withValues(alpha: 0.72);
    canvas.drawCircle(center, unit * 0.31, _fillScratch);
  }

  void _paintProtractorArc(
    Canvas canvas,
    Offset center,
    double unit,
    double rollRad,
    bool isCaution,
  ) {
    final radius = unit * 0.39;
    final arcRect = Rect.fromCircle(center: center, radius: radius);

    _strokeScratch
      ..color = AppColors.outlineMuted
      ..strokeWidth = 6.0;

    const maxSweep = 0.72;
    canvas.drawArc(
      arcRect,
      -math.pi / 2 - maxSweep,
      maxSweep * 2,
      false,
      _strokeScratch,
    );

    if (rollRad.abs() > 0.005) {
      _strokeScratch
        ..color = isCaution ? AppColors.coralAlert : AppColors.coastalTeal
        ..strokeWidth = 7.0;
      final clampedSweep = rollRad.clamp(-maxSweep, maxSweep);
      canvas.drawArc(arcRect, -math.pi / 2, clampedSweep, false, _strokeScratch);
    }

    for (var i = -3; i <= 3; i++) {
      final angle = -math.pi / 2 + (i / 3.0) * maxSweep;
      final outer = Offset(
        center.dx + math.cos(angle) * (radius + 6.0),
        center.dy + math.sin(angle) * (radius + 6.0),
      );
      final inner = Offset(
        center.dx + math.cos(angle) * (radius - (i == 0 ? 10.0 : 5.0)),
        center.dy + math.sin(angle) * (radius - (i == 0 ? 10.0 : 5.0)),
      );
      _strokeScratch
        ..color = i == 0 ? AppColors.coastalTeal : AppColors.inkMuted
        ..strokeWidth = i == 0 ? 3.5 : 2.0;
      canvas.drawLine(inner, outer, _strokeScratch);
    }
  }

  void _paintHorizonGuide(Canvas canvas, Size size, Offset center) {
    _strokeScratch
      ..color = AppColors.outlineMuted
      ..strokeWidth = GlassPreviewConfig.guideStrokeWidth;

    final span = size.width * 0.38;
    const dashWidth = 8.0;
    const dashGap = 7.0;
    var x = center.dx - span;
    final endX = center.dx + span;
    while (x < endX) {
      final segmentEnd = math.min(x + dashWidth, endX);
      canvas.drawLine(
        Offset(x, center.dy + 78),
        Offset(segmentEnd, center.dy + 78),
        _strokeScratch,
      );
      x += dashWidth + dashGap;
    }
  }

  void _paintTiltedTrayAndGlass(
    Canvas canvas,
    Offset center,
    double unit,
    double rollRad,
    double pitchRad,
    bool isCaution,
  ) {
    final glassHeight = unit * 0.44;
    final topHalfWidth = unit * 0.145;
    final bottomHalfWidth = unit * 0.105;
    final trayHalfWidth = unit * 0.23;

    final pitchShiftY =
        -pitchRad * GlassPreviewConfig.pitchVerticalOffsetPxPerRad;
    final scaleY =
        (1.0 - pitchRad.abs() * GlassPreviewConfig.pitchScaleCompressFactor)
            .clamp(0.84, 1.0);
    final pivot = Offset(center.dx, center.dy + 78.0 + pitchShiftY);

    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(rollRad);
    canvas.scale(1.0, scaleY);

    final glassTopY = -glassHeight - 10.0;
    const glassBottomY = -10.0;
    _glassScratchPath
      ..reset()
      ..moveTo(-topHalfWidth, glassTopY)
      ..lineTo(topHalfWidth, glassTopY)
      ..lineTo(bottomHalfWidth, glassBottomY)
      ..lineTo(-bottomHalfWidth, glassBottomY)
      ..close();

    _fillScratch.color = AppColors.cardWhite.withValues(alpha: 0.78);
    canvas.drawPath(_glassScratchPath, _fillScratch);

    canvas.save();
    canvas.clipPath(_glassScratchPath);
    final liquidSurfaceY =
        glassBottomY - glassHeight * GlassPreviewConfig.previewFillFraction;
    canvas.save();
    canvas.translate(0, liquidSurfaceY);
    canvas.rotate(-rollRad);

    final liquidRect = Rect.fromLTRB(
      -unit * 0.4,
      0,
      unit * 0.4,
      glassHeight * 1.4,
    );
    _fillScratch.color = isCaution
        ? AppColors.coralAlert.withValues(alpha: 0.38)
        : AppColors.chaiGold.withValues(alpha: 0.42);
    canvas.drawRect(liquidRect, _fillScratch);

    _strokeScratch
      ..color = isCaution ? AppColors.coralAlert : AppColors.chaiGoldDark
      ..strokeWidth = 3.0;
    canvas.drawLine(
      Offset(-unit * 0.4, 0),
      Offset(unit * 0.4, 0),
      _strokeScratch,
    );
    canvas.restore();
    canvas.restore();

    _strokeScratch
      ..color = AppColors.ink
      ..strokeWidth = GlassPreviewConfig.outlineWidth;
    canvas.drawPath(_glassScratchPath, _strokeScratch);

    _strokeScratch
      ..color = isCaution ? AppColors.coralAlert : AppColors.coastalTeal
      ..strokeWidth = 3.0;
    canvas.drawLine(
      Offset(-topHalfWidth + 6, glassTopY + 7),
      Offset(topHalfWidth - 6, glassTopY + 7),
      _strokeScratch,
    );

    _strokeScratch
      ..color = AppColors.cardWhite
      ..strokeWidth = 4.0;
    canvas.drawLine(
      Offset(-topHalfWidth * 0.68, glassTopY + 22),
      Offset(-bottomHalfWidth * 0.62, glassBottomY - 18),
      _strokeScratch,
    );

    final trayRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(-trayHalfWidth, -10.0, trayHalfWidth, 8.0),
      const Radius.circular(9.0),
    );
    _fillScratch.color = isCaution ? AppColors.coralAlert : AppColors.coastalTeal;
    canvas.drawRRect(trayRect, _fillScratch);
    _strokeScratch
      ..color = AppColors.ink
      ..strokeWidth = GlassPreviewConfig.outlineWidth;
    canvas.drawRRect(trayRect, _strokeScratch);

    _fillScratch.color = AppColors.chaiGold;
    canvas.drawCircle(const Offset(0, -1), 5.0, _fillScratch);
    _strokeScratch.strokeWidth = 2.5;
    canvas.drawCircle(const Offset(0, -1), 5.0, _strokeScratch);

    canvas.restore();
  }

  void _paintPitchPaceGauge(
    Canvas canvas,
    Offset center,
    double unit,
    double pitchRad,
  ) {
    final gaugeX = center.dx + unit * 0.43;
    final gaugeTop = center.dy - unit * 0.14;
    final gaugeBottom = center.dy + unit * 0.14;
    final gaugeMid = (gaugeTop + gaugeBottom) * 0.5;

    _strokeScratch
      ..color = AppColors.outlineMuted
      ..strokeWidth = 5.0;
    canvas.drawLine(
      Offset(gaugeX, gaugeTop),
      Offset(gaugeX, gaugeBottom),
      _strokeScratch,
    );

    final normPitch = (pitchRad / TiltConfig.maxDebugPitchRad).clamp(-1.0, 1.0);
    final dotY = gaugeMid - normPitch * ((gaugeBottom - gaugeTop) * 0.5);

    _fillScratch.color = AppColors.chaiGold;
    _strokeScratch
      ..color = AppColors.ink
      ..strokeWidth = 2.5;
    canvas.drawCircle(Offset(gaugeX, dotY), 7.0, _fillScratch);
    canvas.drawCircle(Offset(gaugeX, dotY), 7.0, _strokeScratch);
  }

  @override
  bool shouldRepaint(covariant GlassOutlinePainter oldDelegate) {
    return oldDelegate.controller != controller;
  }
}
