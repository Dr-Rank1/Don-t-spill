import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../ui/theme.dart';

/// Paints a vertical liquid vial gauge on the left side of the HUD with a 25%
/// danger notch and gentle top wave (shape + mark cues, not color alone).
class LiquidVialPainter extends CustomPainter {
  /// Creates a vertical liquid vial gauge painter.
  LiquidVialPainter({
    required this.fillFraction,
    required this.liquidTopColor,
    required this.liquidBottomColor,
    required this.phaseSeconds,
  });

  /// Current remaining liquid ratio in `[0, 1]`.
  final double fillFraction;

  /// Top drink color.
  final Color liquidTopColor;

  /// Deep drink color.
  final Color liquidBottomColor;

  /// Clock for meniscus ripple motion.
  final double phaseSeconds;

  @override
  void paint(Canvas canvas, Size size) {
    final tubeRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(2.0, 2.0, size.width - 4.0, size.height - 4.0),
      Radius.circular(size.width * 0.45),
    );

    canvas.drawRRect(
      tubeRect,
      Paint()..color = AppColors.cardWhite.withValues(alpha: 0.90),
    );

    final clamped = fillFraction.clamp(0.0, 1.0);
    if (clamped > 0.0) {
      canvas.save();
      canvas.clipRRect(tubeRect);
      final inner = tubeRect.outerRect;
      final surfaceY = inner.bottom - inner.height * clamped;
      final wavePath = Path()..moveTo(inner.left, inner.bottom);
      const steps = 8;
      for (var i = 0; i <= steps; i++) {
        final fx = i / steps;
        final x = inner.left + inner.width * fx;
        final wy =
            surfaceY + math.sin(fx * math.pi * 2.0 + phaseSeconds * 5.0) * 1.6;
        wavePath.lineTo(x, wy);
      }
      wavePath
        ..lineTo(inner.right, inner.bottom)
        ..close();

      canvas.drawPath(
        wavePath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[liquidTopColor, liquidBottomColor],
          ).createShader(inner),
      );
      canvas.drawLine(
        Offset(inner.left, surfaceY),
        Offset(inner.right, surfaceY),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.78)
          ..strokeWidth = 2.0,
      );
      canvas.restore();
    }

    // 25% danger tick mark (triangle notch + hairline so low state doesn't rely on red color).
    final outer = tubeRect.outerRect;
    final dangerY = outer.bottom - outer.height * 0.25;
    canvas.drawLine(
      Offset(outer.left + 2.0, dangerY),
      Offset(outer.right - 2.0, dangerY),
      Paint()
        ..color = AppColors.ink.withValues(alpha: 0.48)
        ..strokeWidth = 1.6,
    );
    final notch = Path()
      ..moveTo(outer.right + 1.0, dangerY)
      ..lineTo(outer.right - 5.0, dangerY - 3.5)
      ..lineTo(outer.right - 5.0, dangerY + 3.5)
      ..close();
    canvas.drawPath(
      notch,
      Paint()
        ..color = clamped < 0.25 ? AppColors.coralAlert : AppColors.inkMuted,
    );

    canvas.drawRRect(
      tubeRect,
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
  }

  @override
  bool shouldRepaint(covariant LiquidVialPainter oldDelegate) =>
      (oldDelegate.fillFraction - fillFraction).abs() > 0.002 ||
      (oldDelegate.phaseSeconds - phaseSeconds).abs() > 0.04 ||
      oldDelegate.liquidTopColor != liquidTopColor;
}

/// Paints the spirit-level "Steady-o-meter" capsule with safe-zone brackets,
/// sliding bubble puck, and non-color-only geometric status markings.
class SteadyOMeterPainter extends CustomPainter {
  /// Creates a spirit-level bar painter.
  SteadyOMeterPainter({
    required this.trayAngleRad,
    this.safeHalfDeg = UiConfig.steadyLevelHalfAngleDeg,
  });

  /// Active total tray angle in radians.
  final double trayAngleRad;

  /// Safe "level" center half-width in degrees.
  final double safeHalfDeg;

  @override
  void paint(Canvas canvas, Size size) {
    final deg = trayAngleRad * 180.0 / math.pi;
    const maxDeg = HandConfig.maxPlayerAngleRad * 180.0 / math.pi;
    final normX = (deg / maxDeg).clamp(-1.0, 1.0);
    final safeHalfFrac = (safeHalfDeg / maxDeg).clamp(0.08, 0.45);
    final inSafeZone = deg.abs() <= safeHalfDeg;
    final inCaution = deg.abs() > safeHalfDeg && deg.abs() <= 20.0;

    final capsule = RRect.fromRectAndRadius(
      Rect.fromLTWH(2.0, 2.0, size.width - 4.0, size.height - 4.0),
      Radius.circular((size.height - 4.0) * 0.5),
    );
    final inner = capsule.outerRect;

    canvas.drawRRect(capsule, Paint()..color = AppColors.warmSand);

    canvas.save();
    canvas.clipRRect(capsule);

    // Center safe zone strip + distinct tick rails (accessibility shape cue).
    final safeHalfPx = (inner.width * 0.5) * safeHalfFrac;
    final centerX = inner.center.dx;
    final safeRect = Rect.fromLTWH(
      centerX - safeHalfPx,
      inner.top,
      safeHalfPx * 2.0,
      inner.height,
    );
    canvas.drawRect(
      safeRect,
      Paint()..color = AppColors.tealMist,
    );
    final railPaint = Paint()
      ..color = AppColors.coastalTealDark
      ..strokeWidth = 2.0;
    canvas.drawLine(
      Offset(safeRect.left, inner.top),
      Offset(safeRect.left, inner.bottom),
      railPaint,
    );
    canvas.drawLine(
      Offset(safeRect.right, inner.top),
      Offset(safeRect.right, inner.bottom),
      railPaint,
    );

    // Center alignment diamond mark at top/bottom.
    final topDiamond = Path()
      ..moveTo(centerX, inner.top + 6.0)
      ..lineTo(centerX - 4.0, inner.top)
      ..lineTo(centerX + 4.0, inner.top)
      ..close();
    canvas.drawPath(topDiamond, Paint()..color = AppColors.ink);

    // Sliding bubble puck.
    final radius = (inner.height - 8.0) * 0.44;
    final usableHalfW = inner.width * 0.5 - radius - 6.0;
    final bubbleX = centerX + normX * usableHalfW;
    final bubbleCenter = Offset(bubbleX, inner.center.dy);
    final bubbleColor = inSafeZone
        ? AppColors.coastalTeal
        : (inCaution ? AppColors.chaiGold : AppColors.coralAlert);

    canvas.drawCircle(
      bubbleCenter,
      radius,
      Paint()..color = bubbleColor,
    );
    canvas.drawCircle(
      bubbleCenter,
      radius,
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );

    // Non-color status glyph inside bubble (check dot vs directional chevron).
    final glyphPaint = Paint()
      ..color = AppColors.cardWhite
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (inSafeZone) {
      final check = Path()
        ..moveTo(bubbleX - radius * 0.38, bubbleCenter.dy)
        ..lineTo(bubbleX - radius * 0.08, bubbleCenter.dy + radius * 0.30)
        ..lineTo(bubbleX + radius * 0.38, bubbleCenter.dy - radius * 0.28);
      canvas.drawPath(check, glyphPaint);
    } else {
      final dir = deg > 0 ? -1.0 : 1.0; // Suggest tilting opposite direction.
      final arrow = Path()
        ..moveTo(bubbleX - dir * radius * 0.25, bubbleCenter.dy - radius * 0.34)
        ..lineTo(bubbleX + dir * radius * 0.32, bubbleCenter.dy)
        ..lineTo(bubbleX - dir * radius * 0.25, bubbleCenter.dy + radius * 0.34);
      canvas.drawPath(arrow, glyphPaint);
    }

    canvas.restore();

    canvas.drawRRect(
      capsule,
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
  }

  @override
  bool shouldRepaint(covariant SteadyOMeterPainter oldDelegate) =>
      (oldDelegate.trayAngleRad - trayAngleRad).abs() > 0.002;
}

/// Plots sampled slosh energy over elapsed run duration with vertical spill marks.
class SloshHistoryChartPainter extends CustomPainter {
  /// Creates a slosh history sparkline + spill markers painter.
  SloshHistoryChartPainter({
    required this.sloshHistory,
    required this.sampleCount,
    required this.spillMarkSeconds,
    required this.spillMarkCount,
    required this.elapsedSeconds,
  });

  final Float64List sloshHistory;
  final int sampleCount;
  final Float64List spillMarkSeconds;
  final int spillMarkCount;
  final double elapsedSeconds;

  @override
  void paint(Canvas canvas, Size size) {
    final plotRect = Rect.fromLTWH(6.0, 6.0, size.width - 12.0, size.height - 12.0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(plotRect, const Radius.circular(10.0)),
      Paint()..color = AppColors.warmSand.withValues(alpha: 0.72),
    );

    // Caution guide line at slosh = 0.65.
    final guideY = plotRect.bottom - plotRect.height * 0.65;
    canvas.drawLine(
      Offset(plotRect.left, guideY),
      Offset(plotRect.right, guideY),
      Paint()
        ..color = AppColors.inkMuted.withValues(alpha: 0.30)
        ..strokeWidth = 1.2,
    );

    // Spill markers (vertical lines + top droplet diamond).
    final totalDur = math.max(0.5, elapsedSeconds);
    for (var i = 0; i < spillMarkCount; i++) {
      final frac = (spillMarkSeconds[i] / totalDur).clamp(0.0, 1.0);
      final x = plotRect.left + plotRect.width * frac;
      canvas.drawLine(
        Offset(x, plotRect.top + 2.0),
        Offset(x, plotRect.bottom - 2.0),
        Paint()
          ..color = AppColors.coralAlert.withValues(alpha: 0.55)
          ..strokeWidth = 1.8,
      );
      canvas.drawCircle(
        Offset(x, plotRect.top + 6.0),
        3.6,
        Paint()..color = AppColors.coralAlert,
      );
    }

    if (sampleCount >= 2) {
      final line = Path();
      final fill = Path()..moveTo(plotRect.left, plotRect.bottom);
      for (var i = 0; i < sampleCount; i++) {
        final fx = i / math.max(1, sampleCount - 1);
        final val = sloshHistory[i].clamp(0.0, 1.0);
        final x = plotRect.left + plotRect.width * fx;
        final y = plotRect.bottom - 4.0 - val * (plotRect.height - 10.0);
        if (i == 0) {
          line.moveTo(x, y);
        } else {
          line.lineTo(x, y);
        }
        fill.lineTo(x, y);
      }
      fill
        ..lineTo(plotRect.right, plotRect.bottom)
        ..close();

      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              AppColors.coastalTeal.withValues(alpha: 0.42),
              AppColors.coastalTeal.withValues(alpha: 0.06),
            ],
          ).createShader(plotRect),
      );
      canvas.drawPath(
        line,
        Paint()
          ..color = AppColors.coastalTealDark
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    } else {
      canvas.drawLine(
        Offset(plotRect.left, plotRect.bottom - 6.0),
        Offset(plotRect.right, plotRect.bottom - 6.0),
        Paint()
          ..color = AppColors.coastalTealDark
          ..strokeWidth = 2.2,
      );
    }

    canvas.drawRRect(
      RRect.fromRectAndRadius(plotRect, const Radius.circular(10.0)),
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(covariant SloshHistoryChartPainter oldDelegate) =>
      oldDelegate.sampleCount != sampleCount ||
      oldDelegate.spillMarkCount != spillMarkCount;
}
