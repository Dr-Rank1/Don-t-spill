import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../game/hello_glass_controller.dart';
import '../ui/theme.dart';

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

    // Build tapered glass silhouette sitting cleanly atop the tray.
    final glassTopY = -glassHeight - 10.0;
    const glassBottomY = -10.0;
    final glassPath = Path()
      ..moveTo(-topHalfWidth, glassTopY)
      ..lineTo(topHalfWidth, glassTopY)
      ..lineTo(bottomHalfWidth, glassBottomY)
      ..lineTo(-bottomHalfWidth, glassBottomY)
      ..close();

    // Subtle interior glass tint so the outline pops cleanly on daylight cream.
    final glassFillPaint = Paint()
      ..color = AppColors.cardWhite.withValues(alpha: 0.78)
      ..style = PaintingStyle.fill;
    canvas.drawPath(glassPath, glassFillPaint);

    // Decorative preview chai waterline inside clipped glass (stays world-level).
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

    // Soft thick glass outline.
    final outlinePaint = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = GlassPreviewConfig.outlineWidth
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(glassPath, outlinePaint);

    // Crisp rim highlight lip.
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

    // Specular reflection streak on the left glass wall.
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

    // Serving tray beneath the glass.
    final trayRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(-trayHalfWidth, -10.0, trayHalfWidth, 8.0),
      const Radius.circular(9.0),
    );
    final trayFillPaint = Paint()
      ..color = isCaution ? AppColors.coralAlert : AppColors.coastalTeal
      ..style = PaintingStyle.fill;
    canvas.drawRRect(trayRect, trayFillPaint);
    canvas.drawRRect(trayRect, outlinePaint);

    // Pivot hub dot.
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
