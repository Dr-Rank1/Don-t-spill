import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ui/theme.dart';

/// Draws the "DON'T SPILL" title where every letter is a chunky mini glass
/// container filled with liquid that tilts and sloshes with device roll.
class LiquidTitlePainter extends CustomPainter {
  /// Creates a liquid-filled glyph title painter.
  LiquidTitlePainter({
    required this.rollRad,
    required this.phaseSeconds,
    this.swahiliSubtitle = false,
  });

  /// Current tray/device roll angle in radians.
  final double rollRad;

  /// Continuous animation clock for gentle surface wave oscillation.
  final double phaseSeconds;

  /// Optional tint variance (keeps golden chai & coastal teal palette unified).
  final bool swahiliSubtitle;

  @override
  void paint(Canvas canvas, Size size) {
    const row1 = <_GlyphSpec>[
      _GlyphSpec('D', AppColors.chaiGold),
      _GlyphSpec('O', AppColors.amberGlow),
      _GlyphSpec('N', AppColors.coastalTeal),
      _GlyphSpec("'", AppColors.chaiGold, narrow: true),
      _GlyphSpec('T', AppColors.chaiGold),
    ];
    const row2 = <_GlyphSpec>[
      _GlyphSpec('S', AppColors.coastalTeal),
      _GlyphSpec('P', AppColors.chaiGold),
      _GlyphSpec('I', AppColors.amberGlow, narrow: true),
      _GlyphSpec('L', AppColors.chaiGold),
      _GlyphSpec('L', AppColors.coastalTeal),
    ];

    final rowHeight = size.height * 0.44;
    final gapY = size.height * 0.08;
    _paintRow(canvas, row1, top: 2.0, width: size.width, height: rowHeight, rowOffset: 0);
    _paintRow(
      canvas,
      row2,
      top: 2.0 + rowHeight + gapY,
      width: size.width,
      height: rowHeight,
      rowOffset: 5,
    );
  }

  void _paintRow(
    Canvas canvas,
    List<_GlyphSpec> glyphs, {
    required double top,
    required double width,
    required double height,
    required int rowOffset,
  }) {
    var totalUnits = 0.0;
    for (final g in glyphs) {
      totalUnits += g.narrow ? 0.42 : 1.0;
    }
    const spacingUnits = 0.16;
    totalUnits += (glyphs.length - 1) * spacingUnits;

    final maxLetterW = (width * 0.92) / math.max(1.0, totalUnits);
    final letterH = height;
    final unitW = math.min(maxLetterW, letterH * 0.92);
    final rowPixelW = totalUnits * unitW;
    var cursorX = (width - rowPixelW) * 0.5;

    final clampedRoll = rollRad.clamp(-0.68, 0.68);
    final waveAmp = 1.6 + clampedRoll.abs() * 5.2;

    for (var i = 0; i < glyphs.length; i++) {
      final g = glyphs[i];
      final w = unitW * (g.narrow ? 0.42 : 1.0);
      final rect = Rect.fromLTWH(cursorX, top, w, letterH);
      _paintLiquidGlyph(
        canvas,
        rect,
        g.char,
        g.liquidColor,
        clampedRoll,
        waveAmp,
        phaseSeconds + (rowOffset + i) * 0.65,
      );
      cursorX += w + unitW * spacingUnits;
    }
  }

  void _paintLiquidGlyph(
    Canvas canvas,
    Rect rect,
    String char,
    Color liquidColor,
    double roll,
    double waveAmp,
    double phase,
  ) {
    final path = _buildGlyphPath(char, rect);

    // 1. Glass back wall tint + drop shadow offset.
    final shadowPaint = Paint()
      ..color = AppColors.ink.withValues(alpha: 0.14)
      ..style = PaintingStyle.fill;
    canvas.save();
    canvas.translate(0.0, 2.5);
    canvas.drawPath(path, shadowPaint);
    canvas.restore();

    final glassBackPaint = Paint()
      ..color = AppColors.cardWhite.withValues(alpha: 0.92)
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, glassBackPaint);

    // 2. Clipped sloshing liquid inside glyph (zero saveLayer).
    canvas.save();
    canvas.clipPath(path);

    final baseFillY = rect.top + rect.height * 0.42;
    final slope = math.tan(-roll * 0.95);
    final midX = rect.center.dx;

    final liquidPath = Path();
    const steps = 10;
    final leftX = rect.left - 4.0;
    final rightX = rect.right + 4.0;
    for (var s = 0; s <= steps; s++) {
      final frac = s / steps;
      final x = leftX + (rightX - leftX) * frac;
      final wave = math.sin(frac * math.pi * 2.0 + phase * 3.8) * waveAmp;
      final y = baseFillY + (x - midX) * slope + wave;
      if (s == 0) {
        liquidPath.moveTo(x, y);
      } else {
        liquidPath.lineTo(x, y);
      }
    }
    liquidPath
      ..lineTo(rightX, rect.bottom + 8.0)
      ..lineTo(leftX, rect.bottom + 8.0)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          liquidColor,
          Color.lerp(liquidColor, AppColors.chaiGoldDark, 0.35)!,
        ],
      ).createShader(rect);
    canvas.drawPath(liquidPath, fillPaint);

    // Meniscus highlight ribbon along liquid top.
    final meniscus = Path();
    for (var s = 0; s <= steps; s++) {
      final frac = s / steps;
      final x = leftX + (rightX - leftX) * frac;
      final wave = math.sin(frac * math.pi * 2.0 + phase * 3.8) * waveAmp;
      final y = baseFillY + (x - midX) * slope + wave;
      if (s == 0) {
        meniscus.moveTo(x, y);
      } else {
        meniscus.lineTo(x, y);
      }
    }
    canvas.drawPath(
      meniscus,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );

    canvas.restore();

    // 3. Espresso ink outline stroke on top.
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.4, rect.height * 0.085)
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  Path _buildGlyphPath(String char, Rect r) {
    final l = r.left;
    final t = r.top;
    final w = r.width;
    final h = r.height;
    final path = Path()..fillType = PathFillType.evenOdd;

    switch (char) {
      case 'D':
        path.addRRect(
          RRect.fromRectAndCorners(
            r,
            topLeft: Radius.circular(w * 0.18),
            bottomLeft: Radius.circular(w * 0.18),
            topRight: Radius.circular(w * 0.55),
            bottomRight: Radius.circular(w * 0.55),
          ),
        );
        path.addRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(l + w * 0.30, t + h * 0.24, w * 0.36, h * 0.52),
            topRight: Radius.circular(w * 0.25),
            bottomRight: Radius.circular(w * 0.25),
          ),
        );
      case 'O':
        path.addRRect(
          RRect.fromRectAndRadius(r, Radius.circular(w * 0.45)),
        );
        path.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(l + w * 0.31, t + h * 0.25, w * 0.38, h * 0.50),
            Radius.circular(w * 0.20),
          ),
        );
      case 'N':
        final sw = w * 0.28;
        path.moveTo(l, t + h);
        path.lineTo(l, t);
        path.lineTo(l + sw, t);
        path.lineTo(l + w - sw, t + h * 0.54);
        path.lineTo(l + w - sw, t);
        path.lineTo(l + w, t);
        path.lineTo(l + w, t + h);
        path.lineTo(l + w - sw, t + h);
        path.lineTo(l + sw, t + h * 0.44);
        path.lineTo(l + sw, t + h);
        path.close();
      case "'":
        path.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(l + w * 0.15, t, w * 0.70, h * 0.42),
            Radius.circular(w * 0.25),
          ),
        );
      case 'T':
        final barH = h * 0.27;
        final stemW = w * 0.34;
        final stemL = l + (w - stemW) * 0.5;
        path.moveTo(l, t);
        path.lineTo(l + w, t);
        path.lineTo(l + w, t + barH);
        path.lineTo(stemL + stemW, t + barH);
        path.lineTo(stemL + stemW, t + h);
        path.lineTo(stemL, t + h);
        path.lineTo(stemL, t + barH);
        path.lineTo(l, t + barH);
        path.close();
      case 'S':
        final bandH = h * 0.23;
        path.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(l, t, w, bandH + h * 0.28),
            Radius.circular(w * 0.28),
          ),
        );
        path.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(l, t + h * 0.48, w, h * 0.52),
            Radius.circular(w * 0.28),
          ),
        );
        // Smooth unified chunky S capsule outline via union polygon:
        final sPath = Path()
          ..moveTo(l + w * 0.92, t + h * 0.26)
          ..lineTo(l + w * 0.34, t + h * 0.26)
          ..lineTo(l + w * 0.34, t + h * 0.38)
          ..lineTo(l + w * 0.96, t + h * 0.46)
          ..lineTo(l + w * 0.96, t + h * 0.92)
          ..lineTo(l + w * 0.04, t + h * 0.92)
          ..lineTo(l + w * 0.04, t + h * 0.70)
          ..lineTo(l + w * 0.66, t + h * 0.70)
          ..lineTo(l + w * 0.66, t + h * 0.58)
          ..lineTo(l + w * 0.04, t + h * 0.50)
          ..lineTo(l + w * 0.04, t + h * 0.06)
          ..lineTo(l + w * 0.92, t + h * 0.06)
          ..close();
        return sPath;
      case 'P':
        path.moveTo(l, t + h);
        path.lineTo(l, t);
        path.lineTo(l + w * 0.80, t);
        path.quadraticBezierTo(l + w * 1.04, t, l + w * 1.04, t + h * 0.30);
        path.quadraticBezierTo(l + w * 1.04, t + h * 0.60, l + w * 0.78, t + h * 0.60);
        path.lineTo(l + w * 0.34, t + h * 0.60);
        path.lineTo(l + w * 0.34, t + h);
        path.close();
        path.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(l + w * 0.34, t + h * 0.19, w * 0.36, h * 0.22),
            Radius.circular(w * 0.12),
          ),
        );
      case 'I':
        path.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(l + w * 0.06, t, w * 0.88, h),
            Radius.circular(w * 0.24),
          ),
        );
      case 'L':
      default:
        final sw = w * 0.34;
        final bh = h * 0.28;
        path.moveTo(l, t);
        path.lineTo(l + sw, t);
        path.lineTo(l + sw, t + h - bh);
        path.lineTo(l + w, t + h - bh);
        path.lineTo(l + w, t + h);
        path.lineTo(l, t + h);
        path.close();
    }
    return path;
  }

  @override
  bool shouldRepaint(covariant LiquidTitlePainter oldDelegate) =>
      (oldDelegate.rollRad - rollRad).abs() > 0.002 ||
      (oldDelegate.phaseSeconds - phaseSeconds).abs() > 0.015;
}

class _GlyphSpec {
  const _GlyphSpec(this.char, this.liquidColor, {this.narrow = false});

  final String char;
  final Color liquidColor;
  final bool narrow;
}
