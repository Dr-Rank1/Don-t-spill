import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../game/sim_lab_controller.dart';
import '../ui/theme.dart';
import 'drink_accents_painter.dart';

/// Draws the 1D shallow-water height-field as a plain polyline inside a
/// tilted glass outline, plus foam layer and spilled droplets.
class SimLabPainter extends CustomPainter {
  /// Creates a Sim Lab height-field painter driven by [controller] repaints.
  SimLabPainter({required this.controller}) : super(repaint: controller);

  /// Controller providing interpolated column heights, foam, and droplets.
  final SimLabController controller;

  final Path _glassPath = Path();
  final Path _liquidFillPath = Path();
  final Path _surfaceLinePath = Path();
  final Path _foamFillPath = Path();
  final Path _foamLinePath = Path();

  @override
  void paint(Canvas canvas, Size size) {
    final unit = math.min(size.width, size.height);
    final pivot = Offset(size.width * 0.5, size.height * 0.78);

    // Map physical glass meters cleanly regardless of vessel aspect ratio.
    final hScale = (unit * 0.60) / math.max(0.06, controller.rimHeightMeters);
    final wScale = (size.width * 0.62) / math.max(0.06, controller.widthMeters);
    final pxPerMeter = math.min(hScale, wScale);
    final glassWidthPx = controller.widthMeters * pxPerMeter;
    final glassHeightPx = controller.rimHeightMeters * pxPerMeter;
    final halfWidthPx = glassWidthPx * 0.5;
    final rollRad = controller.renderRollRad;

    _paintHorizon(canvas, size, pivot);
    _paintLiveTrayAngleGauge(canvas, size);

    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(rollRad);

    final bounds = Rect.fromLTRB(-halfWidthPx, -glassHeightPx, halfWidthPx, 0.0);
    DrinkAccentsPainter.paintPotionGlow(
      canvas: canvas,
      interiorBounds: bounds,
      spec: controller.spec,
      timeSeconds: controller.sim.iceSim.cubeCount > 0 ? 1.0 : 0.6,
    );

    _paintRimTicks(canvas, halfWidthPx, glassHeightPx);
    _paintLiquidAndFoam(
      canvas: canvas,
      halfWidthPx: halfWidthPx,
      glassWidthPx: glassWidthPx,
      pxPerMeter: pxPerMeter,
    );
    if (controller.sim.iceSim.cubeCount > 0) {
      DrinkAccentsPainter.paintIceCubes(
        canvas: canvas,
        interiorBounds: bounds,
        widthMeters: controller.widthMeters,
        rimHeightMeters: controller.rimHeightMeters,
        iceSim: controller.sim.iceSim,
      );
    }
    DrinkAccentsPainter.paintMilkshakeCherry(
      canvas: canvas,
      interiorBounds: bounds,
      hasCherry: controller.spec.hasCherry,
      cherryAttached: controller.sim.cherryAttached,
      cherryXNorm: controller.sim.cherryXNorm,
      cherryYFrac: controller.sim.cherryYFrac,
      cherryAngleRad: controller.sim.cherryAngleRad,
    );
    _paintGlassOutline(canvas, halfWidthPx, glassHeightPx);
    _paintTrayBase(canvas, halfWidthPx);

    canvas.restore();

    _paintDroplets(canvas, pivot, pxPerMeter);
  }

  void _paintHorizon(Canvas canvas, Size size, Offset pivot) {
    final guidePaint = Paint()
      ..color = AppColors.outlineMuted
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    final span = size.width * 0.42;
    canvas.drawLine(
      Offset(pivot.dx - span, pivot.dy),
      Offset(pivot.dx + span, pivot.dy),
      guidePaint,
    );
  }

  void _paintLiveTrayAngleGauge(Canvas canvas, Size size) {
    final gaugeCenter = Offset(size.width * 0.5, size.height * 0.68);
    final radius = math.min(size.width, size.height) * 0.56;
    final arcRect = Rect.fromCircle(center: gaugeCenter, radius: radius);
    const maxAngle = 0.7853981633974483; // +/-45 deg arc

    // Background gauge track.
    final trackPaint = Paint()
      ..color = AppColors.outlineMuted
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.0
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      arcRect,
      -math.pi / 2 - maxAngle,
      maxAngle * 2,
      false,
      trackPaint,
    );

    // Tick marks every 15 degrees.
    final tickPaint = Paint()..strokeCap = StrokeCap.round;
    for (var deg = -45; deg <= 45; deg += 15) {
      final angle = -math.pi / 2 + deg * (math.pi / 180.0);
      final innerR = radius - (deg == 0 ? 9.0 : 5.0);
      final outerR = radius + 4.0;
      tickPaint.color = deg == 0 ? AppColors.coastalTeal : AppColors.inkMuted;
      tickPaint.strokeWidth = deg == 0 ? 3.0 : 1.6;
      canvas.drawLine(
        Offset(
          gaugeCenter.dx + math.cos(angle) * innerR,
          gaugeCenter.dy + math.sin(angle) * innerR,
        ),
        Offset(
          gaugeCenter.dx + math.cos(angle) * outerR,
          gaugeCenter.dy + math.sin(angle) * outerR,
        ),
        tickPaint,
      );
    }

    // Coral disturbance arc showing external tilt applied to tray.
    final distAngle = controller.renderDisturbanceAngleRad.clamp(
      -maxAngle,
      maxAngle,
    );
    if (distAngle.abs() > 0.005) {
      canvas.drawArc(
        arcRect,
        -math.pi / 2,
        distAngle,
        false,
        Paint()
          ..color = AppColors.coralAlert.withValues(alpha: 0.75)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6.0
          ..strokeCap = StrokeCap.round,
      );
    }

    // Teal dot marking player / bot counter-tilt angle.
    final playerAngle = controller.renderPlayerAngleRad.clamp(
      -maxAngle,
      maxAngle,
    );
    final playerArcAngle = -math.pi / 2 + playerAngle;
    final playerPos = Offset(
      gaugeCenter.dx + math.cos(playerArcAngle) * radius,
      gaugeCenter.dy + math.sin(playerArcAngle) * radius,
    );
    canvas.drawCircle(playerPos, 5.5, Paint()..color = AppColors.coastalTeal);
    canvas.drawCircle(
      playerPos,
      5.5,
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );

    // Bold ink needle showing total tray angle (player + disturbance).
    final totalAngle = controller.renderRollRad.clamp(-maxAngle, maxAngle);
    final totalArcAngle = -math.pi / 2 + totalAngle;
    final tip = Offset(
      gaugeCenter.dx + math.cos(totalArcAngle) * (radius + 9.0),
      gaugeCenter.dy + math.sin(totalArcAngle) * (radius + 9.0),
    );
    final base = Offset(
      gaugeCenter.dx + math.cos(totalArcAngle) * (radius - 10.0),
      gaugeCenter.dy + math.sin(totalArcAngle) * (radius - 10.0),
    );
    canvas.drawLine(
      base,
      tip,
      Paint()
        ..color = AppColors.ink
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );
  }

  void _paintRimTicks(Canvas canvas, double halfWidthPx, double glassHeightPx) {
    final tickPaint = Paint()
      ..color = AppColors.outlineMuted
      ..strokeWidth = 1.5;

    // 50% and 85% reference level marks inside the glass walls.
    for (final frac in const <double>[0.5, 0.85]) {
      final y = -glassHeightPx * frac;
      canvas.drawLine(
        Offset(-halfWidthPx + 4, y),
        Offset(halfWidthPx - 4, y),
        tickPaint,
      );
    }
  }

  void _paintLiquidAndFoam({
    required Canvas canvas,
    required double halfWidthPx,
    required double glassWidthPx,
    required double pxPerMeter,
  }) {
    final heights = controller.renderHeights;
    final foam = controller.renderFoam;
    final n = heights.length;
    if (n < 2) {
      return;
    }

    final dxPx = glassWidthPx / n;
    final colors = controller.spec.colorStops;
    final topColor = Color(colors.first);
    final bottomColor = Color(colors.last);

    _liquidFillPath.reset();
    _surfaceLinePath.reset();
    _foamFillPath.reset();
    _foamLinePath.reset();

    var hasFoam = false;
    final firstX = -halfWidthPx + dxPx * 0.5;
    final firstY = -heights[0] * pxPerMeter;

    _liquidFillPath.moveTo(-halfWidthPx, 0.0);
    _liquidFillPath.lineTo(-halfWidthPx, firstY);
    _surfaceLinePath.moveTo(-halfWidthPx, firstY);

    final firstFoamY = -(heights[0] + foam[0]) * pxPerMeter;
    if (foam[0] > 0.0003) {
      hasFoam = true;
    }
    _foamFillPath.moveTo(-halfWidthPx, firstY);
    _foamFillPath.lineTo(-halfWidthPx, firstFoamY);
    _foamLinePath.moveTo(-halfWidthPx, firstFoamY);

    for (var i = 0; i < n; i++) {
      final x = firstX + i * dxPx;
      final y = -heights[i] * pxPerMeter;
      final fy = -(heights[i] + foam[i]) * pxPerMeter;
      if (foam[i] > 0.0003) {
        hasFoam = true;
      }
      _liquidFillPath.lineTo(x, y);
      _surfaceLinePath.lineTo(x, y);
      _foamFillPath.lineTo(x, fy);
      _foamLinePath.lineTo(x, fy);
    }

    final lastY = -heights[n - 1] * pxPerMeter;
    final lastFoamY = -(heights[n - 1] + foam[n - 1]) * pxPerMeter;

    _liquidFillPath.lineTo(halfWidthPx, lastY);
    _liquidFillPath.lineTo(halfWidthPx, 0.0);
    _liquidFillPath.close();

    _surfaceLinePath.lineTo(halfWidthPx, lastY);

    _foamFillPath.lineTo(halfWidthPx, lastFoamY);
    _foamFillPath.lineTo(halfWidthPx, lastY);
    for (var i = n - 1; i >= 0; i--) {
      final x = firstX + i * dxPx;
      final y = -heights[i] * pxPerMeter;
      _foamFillPath.lineTo(x, y);
    }
    _foamFillPath.close();
    _foamLinePath.lineTo(halfWidthPx, lastFoamY);

    final liquidBounds = Rect.fromLTRB(
      -halfWidthPx,
      -controller.rimHeightMeters * pxPerMeter,
      halfWidthPx,
      0.0,
    );
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          topColor.withValues(alpha: 0.72),
          bottomColor.withValues(alpha: 0.88),
        ],
      ).createShader(liquidBounds)
      ..style = PaintingStyle.fill;
    canvas.drawPath(_liquidFillPath, fillPaint);

    if (hasFoam) {
      final foamFillPaint = Paint()
        ..color = AppColors.cardWhite.withValues(alpha: 0.85)
        ..style = PaintingStyle.fill;
      canvas.drawPath(_foamFillPath, foamFillPaint);

      final foamLinePaint = Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(_foamLinePath, foamLinePaint);
    }

    // Plain crisp surface height-field polyline (core Sim Lab requirement).
    final polylinePaint = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(_surfaceLinePath, polylinePaint);

    // Subtle node dots so column discretization (12..48) is readable.
    final nodePaint = Paint()
      ..color = bottomColor
      ..style = PaintingStyle.fill;
    for (var i = 0; i < n; i++) {
      canvas.drawCircle(
        Offset(firstX + i * dxPx, -heights[i] * pxPerMeter),
        2.2,
        nodePaint,
      );
    }
  }

  void _paintGlassOutline(
    Canvas canvas,
    double halfWidthPx,
    double glassHeightPx,
  ) {
    _glassPath.reset();
    _glassPath.moveTo(-halfWidthPx, -glassHeightPx);
    _glassPath.lineTo(-halfWidthPx, 0.0);
    _glassPath.lineTo(halfWidthPx, 0.0);
    _glassPath.lineTo(halfWidthPx, -glassHeightPx);

    final glassStroke = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = GlassPreviewConfig.outlineWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(_glassPath, glassStroke);

    if (controller.cupSpec.hasLid) {
      final lidBar = RRect.fromRectAndRadius(
        Rect.fromLTRB(-halfWidthPx - 5.0, -glassHeightPx - 8.0, halfWidthPx + 5.0, -glassHeightPx + 3.0),
        const Radius.circular(4.0),
      );
      canvas.drawRRect(lidBar, Paint()..color = const Color(0xFFFDF8EE));
      canvas.drawRRect(lidBar, glassStroke..strokeWidth = 3.0);
    }
  }

  void _paintTrayBase(Canvas canvas, double halfWidthPx) {
    final trayHalf = halfWidthPx + 24.0;
    final trayRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(-trayHalf, 2.0, trayHalf, 15.0),
      const Radius.circular(7.0),
    );
    final isDanger = controller.sim.nearRimRatio >= 0.94;
    final tray = controller.traySpec;
    final trayFill = Paint()
      ..color = isDanger ? AppColors.coralAlert : Color(tray.colorArgb);
    final trayStroke = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;
    canvas.drawRRect(trayRect, trayFill);
    if (tray.hasGripPattern && !isDanger) {
      final grip = Paint()..color = Color(tray.accentArgb);
      for (var gx = -trayHalf + 12.0; gx <= trayHalf - 12.0; gx += 12.0) {
        canvas.drawCircle(Offset(gx, 8.5), 1.8, grip);
      }
    }
    canvas.drawRRect(trayRect, trayStroke);
  }

  void _paintDroplets(Canvas canvas, Offset pivot, double pxPerMeter) {
    final dropFill = Paint()..color = Color(controller.spec.colorStops.first);
    final dropStroke = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    for (final d in controller.droplets) {
      if (!d.active) {
        continue;
      }
      final pos = Offset(
        pivot.dx + d.xMeters * pxPerMeter,
        pivot.dy - d.yMeters * pxPerMeter,
      );
      canvas.drawCircle(pos, d.radiusPx, dropFill);
      canvas.drawCircle(pos, d.radiusPx, dropStroke);
    }
  }

  @override
  bool shouldRepaint(covariant SimLabPainter oldDelegate) {
    return oldDelegate.controller != controller;
  }
}
