import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../sim/hazards.dart';
import '../ui/theme.dart';

/// Renders unmistakable hazard telegraphs ahead of Baraka (`pothole` "!" ellipse,
/// speed bumps, stairs, Perlin wind streaks & arrow, approaching crowd shover,
/// matatu brake/launch banner, wave crest, swinging monkey, orbit pulse halo,
/// and clickable rest-stop tables) using precreated [Paint] instances.
class HazardTelegraphPainter extends CustomPainter {
  /// Creates a hazard telegraph overlay painter.
  HazardTelegraphPainter({
    required this.telegraphs,
    required this.timeSeconds,
    this.groundTopRatio = 0.76,
    super.repaint,
  });

  final List<ActiveHazardTelegraph> telegraphs;
  final double timeSeconds;
  final double groundTopRatio;

  static final Paint _darkFill = Paint()
    ..color = AppColors.ink.withValues(alpha: 0.78)
    ..style = PaintingStyle.fill;
  static final Paint _goldFill = Paint()
    ..color = AppColors.chaiGold
    ..style = PaintingStyle.fill;
  static final Paint _coralFill = Paint()
    ..color = AppColors.coralAlert
    ..style = PaintingStyle.fill;
  static final Paint _tealFill = Paint()
    ..color = AppColors.coastalTeal
    ..style = PaintingStyle.fill;
  static final Paint _whiteFill = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.fill;
  static final Paint _streakPaint = Paint()
    ..color = const Color(0xFF4ADFD0)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.2
    ..strokeCap = StrokeCap.round;
  static final Paint _outlinePaint = Paint()
    ..color = AppColors.ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.4
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    if (telegraphs.isEmpty) {
      return;
    }

    final barakaX = size.width * 0.36;
    final groundY = size.height * groundTopRatio + 8.0;
    const pxPerMeter =
        StageConfig.baseWalkPixelsPerSec / PaceConfig.baseWalkSpeedMetersPerSec;

    for (final tel in telegraphs) {
      final anchorX = barakaX + tel.distanceAheadMeters * pxPerMeter;
      if (anchorX < -70.0 || anchorX > size.width + 70.0) {
        continue;
      }

      switch (tel.spec.type) {
        case HazardType.pothole:
          _paintPothole(canvas, anchorX, groundY, tel);
          break;
        case HazardType.speedBump:
          _paintSpeedBump(canvas, anchorX, groundY);
          break;
        case HazardType.stairs:
          _paintStairs(canvas, anchorX, groundY);
          break;
        case HazardType.gust:
          _paintGust(canvas, size, tel);
          break;
        case HazardType.shove:
          _paintApproachingShover(canvas, anchorX, groundY, tel);
          break;
        case HazardType.brake:
        case HazardType.launch:
          _paintMatatuAlert(canvas, size, tel);
          break;
        case HazardType.waveRoll:
          _paintWaveRoll(canvas, size, groundY, tel);
          break;
        case HazardType.monkeyAmbush:
          _paintMonkeyAmbush(canvas, anchorX, groundY, tel);
          break;
        case HazardType.lowGPulse:
          _paintLowGPulse(canvas, barakaX, groundY, tel);
          break;
        case HazardType.tremor:
          break;
        case HazardType.restStop:
          _paintRestTable(canvas, anchorX, groundY, tel);
          break;
      }
    }
  }

  void _paintPothole(
    Canvas canvas,
    double x,
    double groundY,
    ActiveHazardTelegraph tel,
  ) {
    canvas.drawOval(
      Rect.fromCenter(center: Offset(x, groundY + 2.0), width: 34.0, height: 11.0),
      _darkFill,
    );
    // Floating "!" alert badge above pothole.
    final bounce = math.sin(timeSeconds * 9.0 + tel.eventIndex) * 3.0;
    final badgeCenter = Offset(x, groundY - 26.0 + bounce);
    canvas.drawCircle(badgeCenter, 10.0, _coralFill);
    canvas.drawCircle(badgeCenter, 10.0, _outlinePaint);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(x, badgeCenter.dy - 1.5), width: 3.0, height: 6.5),
        const Radius.circular(1.5),
      ),
      _whiteFill,
    );
    canvas.drawCircle(Offset(x, badgeCenter.dy + 4.5), 1.7, _whiteFill);
  }

  void _paintSpeedBump(Canvas canvas, double x, double groundY) {
    final bumpRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(x - 18.0, groundY - 10.0, 36.0, 12.0),
      topLeft: const Radius.circular(12.0),
      topRight: const Radius.circular(12.0),
    );
    canvas.drawRRect(bumpRect, _goldFill);
    canvas.drawRRect(bumpRect, _outlinePaint);
    canvas.drawRect(Rect.fromLTWH(x - 6.0, groundY - 9.0, 12.0, 9.0), _darkFill);
  }

  void _paintStairs(Canvas canvas, double x, double groundY) {
    for (var step = 0; step < 3; step++) {
      final sx = x + step * 16.0;
      final sy = groundY - (3 - step) * 5.0;
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(sx, sy, 18.0, groundY - sy + 4.0),
        const Radius.circular(3.0),
      );
      canvas.drawRRect(r, _goldFill);
      canvas.drawRRect(r, _outlinePaint);
    }
  }

  void _paintGust(Canvas canvas, Size size, ActiveHazardTelegraph tel) {
    final dir = tel.resolvedDirection.toDouble();
    final sweep = (timeSeconds * 160.0) % size.width;
    for (var i = 0; i < 4; i++) {
      final y = size.height * (0.28 + i * 0.11);
      final baseX = ((sweep + i * 95.0) % (size.width + 60.0)) - 30.0;
      final x0 = dir > 0 ? baseX : size.width - baseX;
      final x1 = x0 + dir * 44.0;
      canvas.drawLine(Offset(x0, y), Offset(x1, y), _streakPaint);
    }
    // Direction indicator pill upper center.
    final centerX = size.width * 0.5;
    final yPill = size.height * 0.16;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(centerX, yPill), width: 76.0, height: 22.0),
        const Radius.circular(11.0),
      ),
      _tealFill,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(centerX, yPill), width: 76.0, height: 22.0),
        const Radius.circular(11.0),
      ),
      _outlinePaint,
    );
    canvas.drawLine(
      Offset(centerX - dir * 16.0, yPill),
      Offset(centerX + dir * 16.0, yPill),
      _outlinePaint,
    );
    canvas.drawCircle(Offset(centerX + dir * 16.0, yPill), 4.0, _goldFill);
  }

  void _paintApproachingShover(
    Canvas canvas,
    double x,
    double groundY,
    ActiveHazardTelegraph tel,
  ) {
    // Shover darts visibly closer vertically & horizontally right before contact.
    final approachX = x + (1.0 - tel.warningProgress) * 26.0 * tel.resolvedDirection;
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(approachX - 13.0, groundY - 46.0, 26.0, 44.0),
      const Radius.circular(12.0),
    );
    canvas.drawRRect(body, _coralFill);
    canvas.drawRRect(body, _outlinePaint);
    canvas.drawCircle(Offset(approachX, groundY - 56.0), 12.0, _goldFill);
    canvas.drawCircle(Offset(approachX, groundY - 56.0), 12.0, _outlinePaint);
  }

  void _paintMatatuAlert(
    Canvas canvas,
    Size size,
    ActiveHazardTelegraph tel,
  ) {
    final isBrake = tel.spec.type == HazardType.brake;
    final colorPaint = isBrake ? _coralFill : _goldFill;
    final banner = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width * 0.5, size.height * 0.14),
        width: 118.0,
        height: 24.0,
      ),
      const Radius.circular(12.0),
    );
    canvas.drawRRect(banner, colorPaint);
    canvas.drawRRect(banner, _outlinePaint);

    // Direction pulse bar inside banner (`->` for launch, `<-` stop for brake).
    final dir = isBrake ? 1.0 : -1.0;
    final y = size.height * 0.14;
    canvas.drawLine(
      Offset(size.width * 0.5 - dir * 24.0, y),
      Offset(size.width * 0.5 + dir * 24.0, y),
      _outlinePaint,
    );
    canvas.drawCircle(Offset(size.width * 0.5 + dir * 24.0, y), 4.5, _whiteFill);
  }

  void _paintWaveRoll(
    Canvas canvas,
    Size size,
    double groundY,
    ActiveHazardTelegraph tel,
  ) {
    final waveY = groundY + 12.0;
    for (var i = 0; i < 4; i++) {
      final wx = size.width * (0.2 + i * 0.2);
      final offset = math.sin(timeSeconds * 4.0 + i) * 5.0;
      canvas.drawCircle(Offset(wx, waveY + offset), 7.0, _tealFill);
    }
  }

  void _paintMonkeyAmbush(
    Canvas canvas,
    double x,
    double groundY,
    ActiveHazardTelegraph tel,
  ) {
    final arcY = groundY - 96.0 - math.sin(tel.warningProgress * math.pi) * 28.0;
    canvas.drawCircle(Offset(x, arcY), 11.0, _coralFill);
    canvas.drawCircle(Offset(x, arcY), 11.0, _outlinePaint);
    canvas.drawCircle(Offset(x - 10.0, arcY), 4.0, _goldFill);
    canvas.drawCircle(Offset(x + 10.0, arcY), 4.0, _goldFill);
  }

  void _paintLowGPulse(
    Canvas canvas,
    double barakaX,
    double groundY,
    ActiveHazardTelegraph tel,
  ) {
    final r = 46.0 + math.sin(timeSeconds * 5.0) * 8.0;
    canvas.drawCircle(
      Offset(barakaX + 18.0, groundY - 58.0),
      r,
      _streakPaint,
    );
  }

  void _paintRestTable(
    Canvas canvas,
    double x,
    double groundY,
    ActiveHazardTelegraph tel,
  ) {
    final aligned = tel.distanceAheadMeters.abs() <= LevelConfig.restStopAlignRadiusMeters;
    final leg = RRect.fromRectAndRadius(
      Rect.fromLTWH(x - 4.0, groundY - 40.0, 8.0, 40.0),
      const Radius.circular(3.0),
    );
    canvas.drawRRect(leg, _goldFill);
    canvas.drawRRect(leg, _outlinePaint);
    final top = RRect.fromRectAndRadius(
      Rect.fromLTWH(x - 24.0, groundY - 48.0, 48.0, 10.0),
      const Radius.circular(5.0),
    );
    canvas.drawRRect(top, aligned ? _tealFill : _goldFill);
    canvas.drawRRect(top, _outlinePaint);
  }

  @override
  bool shouldRepaint(covariant HazardTelegraphPainter oldDelegate) => true;
}
