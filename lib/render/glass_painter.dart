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

  /// Draws soft ground shadow directly under the tilted tray pivot.
  void paintGroundShadow(
    Canvas canvas,
    Offset trayPivot,
    GlassGeometry geometry,
  ) {
    final shadowPaint = Paint()
      ..color = AppColors.ink.withValues(alpha: 0.12)
      ..style = PaintingStyle.fill;
    final shadowRect = Rect.fromCenter(
      center: Offset(trayPivot.dx, trayPivot.dy + 14.0),
      width: geometry.trayHalfWidthPx * 1.9,
      height: 14.0,
    );
    canvas.drawOval(shadowRect, shadowPaint);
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
    final wallPaint = Paint()
      ..color = wallColor
      ..style = PaintingStyle.fill;
    canvas.drawPath(geometry.outerBodyPath, wallPaint);

    // Recessed back interior tone so translucent drinks show depth.
    final backInteriorColor = spec.isOpaqueWall
        ? const Color(0xFFEBDCC4)
        : const Color(0xB8FFFFFF);
    final backPaint = Paint()
      ..color = backInteriorColor
      ..style = PaintingStyle.fill;
    canvas.drawPath(geometry.interiorClipPath, backPaint);

    // Subtle internal 85% / 50% glass etch lines on transparent vessels.
    if (!spec.isOpaqueWall) {
      final etchPaint = Paint()
        ..color = AppColors.outlineMuted.withValues(alpha: 0.65)
        ..strokeWidth = 1.4;
      final y85 = bounds.bottom - bounds.height * 0.85;
      final w85 = geometry.interiorWidthAtYNorm(0.85) * 0.36;
      canvas.drawLine(Offset(-w85, y85), Offset(w85, y85), etchPaint);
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
    final trayFill = Paint()
      ..color = isCaution ? AppColors.coralAlert : Color(tray.colorArgb)
      ..style = PaintingStyle.fill;
    final trayStroke = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;
    canvas.drawRRect(trayRect, trayFill);

    if (tray.hasGripPattern && !isCaution) {
      final gripPaint = Paint()
        ..color = Color(tray.accentArgb)
        ..style = PaintingStyle.fill;
      for (var gx = -halfWidthPx + 12.0; gx <= halfWidthPx - 12.0; gx += 12.0) {
        canvas.drawCircle(Offset(gx, 3.0), 1.9, gripPaint);
      }
    }

    if (tray.hasOrnateRim && !isCaution) {
      final brassTrim = Paint()
        ..color = Color(tray.accentArgb)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;
      canvas.drawLine(
        Offset(-halfWidthPx + 6.0, -1.0),
        Offset(halfWidthPx - 6.0, -1.0),
        brassTrim,
      );
    }

    canvas.drawRRect(trayRect, trayStroke);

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
      final rightInnerShadow = Paint()
        ..color = AppColors.ink.withValues(alpha: 0.07)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.0
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(geometry.topHalfWidthPx - 5.0, bounds.top + 12.0),
        Offset(geometry.bottomHalfWidthPx - 5.0, bounds.bottom - 12.0),
        rightInnerShadow,
      );

      // Bold sunlit specular reflection on left wall.
      final leftHighlight = Paint()
        ..color = AppColors.cardWhite.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(-geometry.topHalfWidthPx * 0.72, bounds.top + 16.0),
        Offset(-geometry.bottomHalfWidthPx * 0.68, bounds.bottom - 18.0),
        leftHighlight,
      );

      // Secondary slim reflection streak on right.
      final rightHighlight = Paint()
        ..color = AppColors.cardWhite.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(geometry.topHalfWidthPx * 0.78, bounds.top + 24.0),
        Offset(geometry.bottomHalfWidthPx * 0.74, bounds.bottom - 28.0),
        rightHighlight,
      );
    } else if (spec.shape == GlassShape.mug || spec.shape == GlassShape.wideBowl) {
      // Ceramic highlight band on left side of mug / wide bowl.
      final mugGloss = Paint()
        ..color = AppColors.cardWhite.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.5
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(-geometry.topHalfWidthPx * 0.72, bounds.top + 14.0),
        Offset(-geometry.bottomHalfWidthPx * 0.72, bounds.bottom - 16.0),
        mugGloss,
      );
      if (spec.shape == GlassShape.wideBowl) {
        final bowlStripe = Paint()
          ..color = AppColors.coastalTeal.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          Offset(-geometry.topHalfWidthPx - 1.0, bounds.top + 9.0),
          Offset(geometry.topHalfWidthPx + 1.0, bounds.top + 9.0),
          bowlStripe,
        );
      }
    }

    // Thick soft warm-espresso outer outline.
    final outlinePaint = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = wall >= 5.5 ? 4.2 : 3.6
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(geometry.outerBodyPath, outlinePaint);

    // Snap-on takeaway dome lid (`Lidded Paper Cup`), rolled lip, or rim sheen.
    if (spec.hasLid) {
      _paintTakeawayLid(canvas, geometry, bounds, wall, outlinePaint);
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
      canvas.drawRRect(rimLip, Paint()..color = AppColors.cardWhite);
      canvas.drawRRect(rimLip, outlinePaint..strokeWidth = 3.2);
    } else {
      final rimHighlight = Paint()
        ..color = AppColors.cardWhite.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(-geometry.topHalfWidthPx + 4.0, bounds.top + 3.5),
        Offset(geometry.topHalfWidthPx - 4.0, bounds.top + 3.5),
        rimHighlight,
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
      canvas.drawCircle(
        beadCenter,
        4.2,
        Paint()..color = dripColor.withValues(alpha: 0.95),
      );
      canvas.drawCircle(
        beadCenter,
        4.2,
        Paint()
          ..color = AppColors.ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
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

    final handlePath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(handleLoop)
      ..addRRect(innerHole);

    canvas.drawPath(handlePath, Paint()..color = const Color(0xFFF6ECDC));
    canvas.drawRRect(
      handleLoop,
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.8,
    );
    canvas.drawRRect(
      innerHole,
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0,
    );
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

    final sleevePath = Path()
      ..moveTo(-wTop, yTop)
      ..lineTo(wTop, yTop)
      ..lineTo(wBot, yBot)
      ..lineTo(-wBot, yBot)
      ..close();

    canvas.drawPath(sleevePath, Paint()..color = const Color(0xFFD99B58));
    canvas.drawPath(
      sleevePath,
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeJoin = StrokeJoin.round,
    );

    // Simple emblem circle on sleeve (clean daylight style).
    final centerY = (yTop + yBot) * 0.5;
    canvas.drawCircle(
      Offset(0.0, centerY),
      9.0,
      Paint()..color = AppColors.coastalTeal,
    );
    canvas.drawCircle(
      Offset(0.0, centerY),
      9.0,
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  void _paintTakeawayLid(
    Canvas canvas,
    GlassGeometry geometry,
    Rect bounds,
    double wall,
    Paint outlinePaint,
  ) {
    final lidStroke = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeJoin = StrokeJoin.round;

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
    canvas.drawRRect(dome, Paint()..color = const Color(0xFFFDF8EE));
    canvas.drawRRect(dome, lidStroke);
    canvas.drawRRect(collar, Paint()..color = Colors.white);
    canvas.drawRRect(collar, lidStroke);

    // Small raised sip spout on right side of lid.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(geometry.topHalfWidthPx * 0.42, bounds.top - 18.0, 9.0, 4.0),
        const Radius.circular(2.0),
      ),
      Paint()..color = AppColors.ink,
    );
  }

  void _paintRubberDuckProp(Canvas canvas, Offset baseCenter, {required double scale}) {
    canvas.save();
    canvas.translate(baseCenter.dx, baseCenter.dy);
    canvas.scale(scale);

    final yellow = Paint()..color = const Color(0xFFFFD83B);
    final orange = Paint()..color = AppColors.coralAlert;
    final stroke = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    // Plump oval duck body perched on tray rim.
    final body = Rect.fromCenter(center: const Offset(0.0, -5.5), width: 15.0, height: 11.0);
    canvas.drawOval(body, yellow);
    canvas.drawOval(body, stroke);

    // Duck head + orange bill + bright ink eye.
    const headCenter = Offset(3.5, -13.0);
    canvas.drawCircle(headCenter, 5.2, yellow);
    canvas.drawCircle(headCenter, 5.2, stroke);
    final bill = Rect.fromCenter(center: const Offset(9.0, -12.5), width: 5.5, height: 3.0);
    canvas.drawOval(bill, orange);
    canvas.drawOval(bill, stroke);
    canvas.drawCircle(const Offset(5.0, -14.0), 1.2, Paint()..color = AppColors.ink);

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
    final geometry = GlassPainter.buildGeometry(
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
    final haloPaint = Paint()
      ..color = AppColors.warmSand.withValues(alpha: 0.7)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, unit * 0.41, haloPaint);

    final innerHaloPaint = Paint()
      ..color = AppColors.cardWhite.withValues(alpha: 0.72)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, unit * 0.31, innerHaloPaint);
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

    final trackPaint = Paint()
      ..color = AppColors.outlineMuted
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round;

    const maxSweep = 0.72;
    canvas.drawArc(
      arcRect,
      -math.pi / 2 - maxSweep,
      maxSweep * 2,
      false,
      trackPaint,
    );

    if (rollRad.abs() > 0.005) {
      final activePaint = Paint()
        ..color = isCaution ? AppColors.coralAlert : AppColors.coastalTeal
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7.0
        ..strokeCap = StrokeCap.round;
      final clampedSweep = rollRad.clamp(-maxSweep, maxSweep);
      canvas.drawArc(arcRect, -math.pi / 2, clampedSweep, false, activePaint);
    }

    final tickPaint = Paint()
      ..color = AppColors.inkMuted
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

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
      tickPaint.color = i == 0 ? AppColors.coastalTeal : AppColors.inkMuted;
      tickPaint.strokeWidth = i == 0 ? 3.5 : 2.0;
      canvas.drawLine(inner, outer, tickPaint);
    }
  }

  void _paintHorizonGuide(Canvas canvas, Size size, Offset center) {
    final guidePaint = Paint()
      ..color = AppColors.outlineMuted
      ..strokeWidth = GlassPreviewConfig.guideStrokeWidth
      ..strokeCap = StrokeCap.round;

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
        guidePaint,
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
    final glassPath = Path()
      ..moveTo(-topHalfWidth, glassTopY)
      ..lineTo(topHalfWidth, glassTopY)
      ..lineTo(bottomHalfWidth, glassBottomY)
      ..lineTo(-bottomHalfWidth, glassBottomY)
      ..close();

    final glassFillPaint = Paint()
      ..color = AppColors.cardWhite.withValues(alpha: 0.78)
      ..style = PaintingStyle.fill;
    canvas.drawPath(glassPath, glassFillPaint);

    canvas.save();
    canvas.clipPath(glassPath);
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
    final liquidFillPaint = Paint()
      ..color = isCaution
          ? AppColors.coralAlert.withValues(alpha: 0.38)
          : AppColors.chaiGold.withValues(alpha: 0.42)
      ..style = PaintingStyle.fill;
    canvas.drawRect(liquidRect, liquidFillPaint);

    final meniscusPaint = Paint()
      ..color = isCaution ? AppColors.coralAlert : AppColors.chaiGoldDark
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(-unit * 0.4, 0),
      Offset(unit * 0.4, 0),
      meniscusPaint,
    );
    canvas.restore();
    canvas.restore();

    final outlinePaint = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = GlassPreviewConfig.outlineWidth
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(glassPath, outlinePaint);

    final rimPaint = Paint()
      ..color = isCaution ? AppColors.coralAlert : AppColors.coastalTeal
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(-topHalfWidth + 6, glassTopY + 7),
      Offset(topHalfWidth - 6, glassTopY + 7),
      rimPaint,
    );

    final streakPaint = Paint()
      ..color = AppColors.cardWhite
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(-topHalfWidth * 0.68, glassTopY + 22),
      Offset(-bottomHalfWidth * 0.62, glassBottomY - 18),
      streakPaint,
    );

    final trayRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(-trayHalfWidth, -10.0, trayHalfWidth, 8.0),
      const Radius.circular(9.0),
    );
    final trayFillPaint = Paint()
      ..color = isCaution ? AppColors.coralAlert : AppColors.coastalTeal
      ..style = PaintingStyle.fill;
    canvas.drawRRect(trayRect, trayFillPaint);
    canvas.drawRRect(trayRect, outlinePaint);

    final hubFill = Paint()..color = AppColors.chaiGold;
    canvas.drawCircle(const Offset(0, -1), 5.0, hubFill);
    canvas.drawCircle(
      const Offset(0, -1),
      5.0,
      outlinePaint..strokeWidth = 2.5,
    );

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

    final trackPaint = Paint()
      ..color = AppColors.outlineMuted
      ..strokeWidth = 5.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(gaugeX, gaugeTop),
      Offset(gaugeX, gaugeBottom),
      trackPaint,
    );

    final normPitch = (pitchRad / TiltConfig.maxDebugPitchRad).clamp(-1.0, 1.0);
    final dotY = gaugeMid - normPitch * ((gaugeBottom - gaugeTop) * 0.5);

    final dotPaint = Paint()..color = AppColors.chaiGold;
    final dotStroke = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawCircle(Offset(gaugeX, dotY), 7.0, dotPaint);
    canvas.drawCircle(Offset(gaugeX, dotY), 7.0, dotStroke);
  }

  @override
  bool shouldRepaint(covariant GlassOutlinePainter oldDelegate) {
    return oldDelegate.controller != controller;
  }
}
