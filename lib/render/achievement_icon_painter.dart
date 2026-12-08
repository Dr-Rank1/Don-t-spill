/// Procedural vector icon renderer for all 20 Achievement badges.
///
/// Built strictly from crisp geometric Flutter canvas primitives (circles,
/// rounded rects, paths, arcs, strokes) so zero downloaded assets are needed.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../game/achievements.dart';

/// Paints a deterministic geometric badge emblem for [emblem].
class AchievementIconPainter extends CustomPainter {
  /// Creates a badge painter.
  const AchievementIconPainter({
    required this.emblem,
    required this.accentColor,
    required this.unlocked,
  });

  /// Which geometric emblem shape to draw.
  final AchievementEmblem emblem;

  /// Badge brand tint.
  final Color accentColor;

  /// Whether the badge is unlocked (muted charcoal silhouette when locked).
  final bool unlocked;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width * 0.5, size.height * 0.5);
    final r = math.min(size.width, size.height) * 0.44;
    final tint = unlocked ? accentColor : const Color(0xFF8C8277);
    final fg = unlocked ? const Color(0xFFFFF7E6) : const Color(0xFFDBD3C9);
    final strokeCol = unlocked
        ? const Color(0xFF26211D)
        : const Color(0xFF6B6259);

    // Outer hexagonal/circle coin base + inner rim.
    final bgPaint = Paint()..color = tint.withValues(alpha: unlocked ? 0.94 : 0.35);
    canvas.drawCircle(c, r, bgPaint);

    final ringPaint = Paint()
      ..color = strokeCol
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, r * 0.11);
    canvas.drawCircle(c, r * 0.92, ringPaint);

    final innerPaint = Paint()
      ..color = fg.withValues(alpha: unlocked ? 0.95 : 0.85)
      ..style = PaintingStyle.fill;
    final innerStroke = Paint()
      ..color = strokeCol
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = math.max(1.4, r * 0.10);

    switch (emblem) {
      case AchievementEmblem.cupStar:
        _drawCup(canvas, c, r * 0.65, innerPaint, innerStroke);
        _drawStar(canvas, c.translate(0, -r * 0.04), r * 0.24, bgPaint);
      case AchievementEmblem.dropletZero:
        final drop = Path()
          ..moveTo(c.dx, c.dy - r * 0.52)
          ..quadraticBezierTo(
            c.dx + r * 0.52,
            c.dy + r * 0.10,
            c.dx,
            c.dy + r * 0.48,
          )
          ..quadraticBezierTo(
            c.dx - r * 0.52,
            c.dy + r * 0.10,
            c.dx,
            c.dy - r * 0.52,
          );
        canvas.drawPath(drop, innerPaint);
        canvas.drawPath(drop, innerStroke);
      case AchievementEmblem.crownOne:
      case AchievementEmblem.crownTwo:
      case AchievementEmblem.crownThree:
        _drawCrown(
          canvas,
          c,
          r * 0.60,
          innerPaint,
          innerStroke,
          points: emblem == AchievementEmblem.crownOne
              ? 3
              : emblem == AchievementEmblem.crownTwo
              ? 4
              : 5,
        );
      case AchievementEmblem.bossMedal:
        _drawStar(canvas, c, r * 0.56, innerPaint);
        _drawStar(canvas, c, r * 0.56, innerStroke);
      case AchievementEmblem.strawSip:
        _drawCup(canvas, c.translate(0, r * 0.10), r * 0.50, innerPaint, innerStroke);
        final straw = Path()
          ..moveTo(c.dx + r * 0.06, c.dy + r * 0.18)
          ..lineTo(c.dx + r * 0.22, c.dy - r * 0.46)
          ..lineTo(c.dx + r * 0.44, c.dy - r * 0.52);
        canvas.drawPath(straw, innerStroke);
      case AchievementEmblem.monkeyZen:
        // Geometric monkey ears + calm eyes face.
        canvas.drawCircle(c.translate(-r * 0.44, -r * 0.04), r * 0.18, innerPaint);
        canvas.drawCircle(c.translate(r * 0.44, -r * 0.04), r * 0.18, innerPaint);
        canvas.drawCircle(c, r * 0.40, innerPaint);
        canvas.drawCircle(c, r * 0.40, innerStroke);
        canvas.drawCircle(c.translate(-r * 0.14, -r * 0.06), r * 0.06, ringPaint..style = PaintingStyle.fill);
        canvas.drawCircle(c.translate(r * 0.14, -r * 0.06), r * 0.06, ringPaint);
      case AchievementEmblem.sunCalendar:
        final cal = RRect.fromRectAndRadius(
          Rect.fromCenter(center: c.translate(0, r * 0.06), width: r * 0.94, height: r * 0.80),
          Radius.circular(r * 0.14),
        );
        canvas.drawRRect(cal, innerPaint);
        canvas.drawRRect(cal, innerStroke);
        canvas.drawCircle(c.translate(0, r * 0.14), r * 0.18, bgPaint);
      case AchievementEmblem.flameSeven:
        final flame = Path()
          ..moveTo(c.dx, c.dy - r * 0.54)
          ..quadraticBezierTo(c.dx + r * 0.52, c.dy - r * 0.02, c.dx + r * 0.22, c.dy + r * 0.44)
          ..quadraticBezierTo(c.dx, c.dy + r * 0.56, c.dx - r * 0.24, c.dy + r * 0.42)
          ..quadraticBezierTo(c.dx - r * 0.48, c.dy + r * 0.04, c.dx, c.dy - r * 0.54);
        canvas.drawPath(flame, innerPaint);
        canvas.drawPath(flame, innerStroke);
      case AchievementEmblem.tripleTray:
        // Three mini tumblers sitting side-by-side on a horizontal bar.
        canvas.drawLine(
          Offset(c.dx - r * 0.62, c.dy + r * 0.34),
          Offset(c.dx + r * 0.62, c.dy + r * 0.34),
          innerStroke..strokeWidth = r * 0.13,
        );
        for (final dx in <double>[-0.38, 0.0, 0.38]) {
          _drawCup(
            canvas,
            c.translate(r * dx, r * 0.04),
            r * 0.28,
            innerPaint,
            innerStroke..strokeWidth = math.max(1.2, r * 0.08),
          );
        }
      case AchievementEmblem.roadSign200:
      case AchievementEmblem.roadRunner:
        final sign = Path()
          ..moveTo(c.dx, c.dy - r * 0.54)
          ..lineTo(c.dx + r * 0.54, c.dy)
          ..lineTo(c.dx, c.dy + r * 0.54)
          ..lineTo(c.dx - r * 0.54, c.dy)
          ..close();
        canvas.drawPath(sign, innerPaint);
        canvas.drawPath(sign, innerStroke);
        if (emblem == AchievementEmblem.roadRunner) {
          canvas.drawLine(
            c.translate(-r * 0.24, 0),
            c.translate(r * 0.24, 0),
            innerStroke,
          );
        }
      case AchievementEmblem.goldenCup:
        _drawCup(canvas, c.translate(0, -r * 0.06), r * 0.62, innerPaint, innerStroke);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c.translate(0, r * 0.44), width: r * 0.66, height: r * 0.16),
            Radius.circular(r * 0.06),
          ),
          innerPaint,
        );
      case AchievementEmblem.dualBatons:
        canvas.drawCircle(c.translate(-r * 0.26, 0), r * 0.28, innerPaint);
        canvas.drawCircle(c.translate(-r * 0.26, 0), r * 0.28, innerStroke);
        canvas.drawCircle(c.translate(r * 0.26, 0), r * 0.28, innerPaint);
        canvas.drawCircle(c.translate(r * 0.26, 0), r * 0.28, innerStroke);
      case AchievementEmblem.cherryFruit:
        final stem = Path()
          ..moveTo(c.dx - r * 0.14, c.dy + r * 0.10)
          ..quadraticBezierTo(c.dx + r * 0.06, c.dy - r * 0.44, c.dx + r * 0.34, c.dy - r * 0.36);
        canvas.drawPath(stem, innerStroke);
        canvas.drawCircle(c.translate(-r * 0.16, r * 0.22), r * 0.26, innerPaint);
        canvas.drawCircle(c.translate(-r * 0.16, r * 0.22), r * 0.26, innerStroke);
        canvas.drawCircle(c.translate(r * 0.24, r * 0.26), r * 0.22, innerPaint);
        canvas.drawCircle(c.translate(r * 0.24, r * 0.26), r * 0.22, innerStroke);
      case AchievementEmblem.sparkleHeart:
        final heart = Path()
          ..moveTo(c.dx, c.dy + r * 0.44)
          ..cubicTo(
            c.dx - r * 0.72,
            c.dy + r * 0.02,
            c.dx - r * 0.44,
            c.dy - r * 0.54,
            c.dx,
            c.dy - r * 0.16,
          )
          ..cubicTo(
            c.dx + r * 0.44,
            c.dy - r * 0.54,
            c.dx + r * 0.72,
            c.dy + r * 0.02,
            c.dx,
            c.dy + r * 0.44,
          );
        canvas.drawPath(heart, innerPaint);
        canvas.drawPath(heart, innerStroke);
      case AchievementEmblem.wovenCoaster:
        final sq = RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: r * 0.92, height: r * 0.92),
          Radius.circular(r * 0.18),
        );
        canvas.drawRRect(sq, innerPaint);
        canvas.drawRRect(sq, innerStroke);
        canvas.drawLine(c.translate(-r * 0.32, 0), c.translate(r * 0.32, 0), innerStroke);
        canvas.drawLine(c.translate(0, -r * 0.32), c.translate(0, r * 0.32), innerStroke);
      case AchievementEmblem.iceCubeCrystal:
        final cube = RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: r * 0.86, height: r * 0.86),
          Radius.circular(r * 0.18),
        );
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(0.26);
        canvas.translate(-c.dx, -c.dy);
        canvas.drawRRect(cube, innerPaint);
        canvas.drawRRect(cube, innerStroke);
        canvas.restore();
      case AchievementEmblem.orbitRing:
        canvas.drawCircle(c, r * 0.28, innerPaint);
        canvas.drawCircle(c, r * 0.28, innerStroke);
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(-0.42);
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: r * 1.38, height: r * 0.48),
          innerStroke,
        );
        canvas.restore();
    }
  }

  void _drawCup(
    Canvas canvas,
    Offset center,
    double radius,
    Paint fill,
    Paint stroke,
  ) {
    final topHalf = radius * 0.78;
    final botHalf = radius * 0.52;
    final h = radius * 0.88;
    final path = Path()
      ..moveTo(center.dx - topHalf, center.dy - h)
      ..lineTo(center.dx + topHalf, center.dy - h)
      ..lineTo(center.dx + botHalf, center.dy + h)
      ..lineTo(center.dx - botHalf, center.dy + h)
      ..close();
    canvas.drawPath(path, fill);
    canvas.drawPath(path, stroke);
  }

  void _drawStar(Canvas canvas, Offset center, double outerRadius, Paint paint) {
    final inner = outerRadius * 0.45;
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final rad = (i.isEven ? outerRadius : inner);
      final angle = -math.pi * 0.5 + i * math.pi / 5.0;
      final pt = Offset(
        center.dx + math.cos(angle) * rad,
        center.dy + math.sin(angle) * rad,
      );
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  void _drawCrown(
    Canvas canvas,
    Offset center,
    double radius,
    Paint fill,
    Paint stroke, {
    required int points,
  }) {
    final left = center.dx - radius * 0.92;
    final right = center.dx + radius * 0.92;
    final bottom = center.dy + radius * 0.56;
    final top = center.dy - radius * 0.56;
    final valley = center.dy + radius * 0.04;
    final path = Path()..moveTo(left, bottom)..lineTo(left, top);
    final step = (right - left) / ((points - 1) * 2);
    for (var i = 1; i <= (points - 1) * 2; i++) {
      final x = left + step * i;
      final y = i.isOdd ? valley : top;
      path.lineTo(x, y);
    }
    path
      ..lineTo(right, bottom)
      ..close();
    canvas.drawPath(path, fill);
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(covariant AchievementIconPainter oldDelegate) {
    return oldDelegate.emblem != emblem ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.unlocked != unlocked;
  }
}
