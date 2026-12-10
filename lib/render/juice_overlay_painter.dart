/// Procedural Juice visual overlays: red low-fill vignette pulse,
/// comic floating captions ("Eish!", "Pole!", "Steady, steady..."), and
/// 3-star celebratory confetti fountain. Zero `saveLayer` or `BackdropFilter`.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../sim/juice_state.dart';
import '../ui/theme.dart';

/// Renders pulsing danger border vignette and floating comic captions over the stage.
class JuiceOverlayPainter extends CustomPainter {
  /// Creates a zero-allocation juice overlay painter.
  JuiceOverlayPainter({
    required this.vignetteAlpha,
    required this.captions,
    super.repaint,
  });

  final double vignetteAlpha;
  final List<FloatingCaptionSlot> captions;

  static final Paint _vignettePaint = Paint()..style = PaintingStyle.stroke;
  static final Paint _pillFill = Paint()..style = PaintingStyle.fill;
  static final Paint _pillStroke = Paint()
    ..color = AppColors.ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.4;

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Pulsing red border vignette when liquid drops below 25%.
    if (vignetteAlpha > 0.01) {
      final a = vignetteAlpha.clamp(0.0, 0.58);
      _vignettePaint
        ..color = AppColors.coralAlert.withValues(alpha: a)
        ..strokeWidth = 22.0;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(2.0, 2.0, size.width - 4.0, size.height - 4.0),
          const Radius.circular(AppRadii.card),
        ),
        _vignettePaint,
      );
      _vignettePaint
        ..color = AppColors.coralAlert.withValues(alpha: a * 0.45)
        ..strokeWidth = 42.0;
      canvas.drawRect(Offset.zero & size, _vignettePaint);
    }

    // 2. Floating comic captions above Baraka's tray.
    for (var i = 0; i < captions.length; i++) {
      final slot = captions[i];
      if (!slot.active || slot.text.isEmpty) {
        continue;
      }
      final t = slot.progress;
      // Springy entrance pop during first 15%, gentle upward drift & fade-out tail.
      final enterScale = t < 0.16
          ? (0.45 + (t / 0.16) * 0.72)
          : (t < 0.28 ? (1.17 - ((t - 0.16) / 0.12) * 0.17) : 1.0);
      final fadeAlpha = t > 0.72
          ? (1.0 - (t - 0.72) / 0.28).clamp(0.0, 1.0)
          : 1.0;

      final anchorX = size.width * 0.44 + slot.xOffsetPx;
      final anchorY = size.height * 0.36 + slot.yOffsetPx - t * 44.0;

      final fillColor = switch (slot.mood) {
        CaptionMood.spill => AppColors.coralAlert,
        CaptionMood.wobble => AppColors.chaiGold,
        CaptionMood.praise || CaptionMood.perk => AppColors.coastalTeal,
      };
      final textColor = slot.mood == CaptionMood.wobble
          ? AppColors.ink
          : Colors.white;

      final tp = TextPainter(
        text: TextSpan(
          text: slot.text,
          style: AppTypography.cardTitle.copyWith(
            color: textColor.withValues(alpha: fadeAlpha),
            fontSize: 15.0,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final pillW = tp.width + 20.0;
      final pillH = tp.height + 10.0;
      final rrect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: pillW, height: pillH),
        const Radius.circular(14.0),
      );

      canvas.save();
      canvas.translate(anchorX, anchorY);
      canvas.scale(enterScale);
      _pillFill.color = fillColor.withValues(alpha: 0.94 * fadeAlpha);
      _pillStroke.color = AppColors.ink.withValues(alpha: fadeAlpha);
      canvas.drawRRect(rrect, _pillFill);
      canvas.drawRRect(rrect, _pillStroke);
      tp.paint(canvas, Offset(-tp.width * 0.5, -tp.height * 0.5));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant JuiceOverlayPainter oldDelegate) =>
      (oldDelegate.vignetteAlpha - vignetteAlpha).abs() > 0.005 ||
      captions.any((c) => c.active);
}

/// Deterministic fixed-pool 3-star confetti celebration painter (`36` pieces).
class ConfettiBurstPainter extends CustomPainter {
  /// Creates a deterministic confetti painter driven by normalized [progress] in `[0, 1]`.
  ConfettiBurstPainter({
    required this.progress,
    super.repaint,
  });

  final double progress;

  static const int _pieceCount = 36;
  static const List<Color> _palette = <Color>[
    AppColors.chaiGold,
    AppColors.coastalTeal,
    AppColors.coralAlert,
    Color(0xFFFFF4C8),
  ];

  static final Paint _piecePaint = Paint()..style = PaintingStyle.fill;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.0 || progress >= 1.0) {
      return;
    }
    final t = progress * 2.1; // seconds normalized over burst
    final fade = progress > 0.70 ? (1.0 - (progress - 0.70) / 0.30) : 1.0;

    for (var i = 0; i < _pieceCount; i++) {
      final hashA = ((i * 73 + 19) % 97) / 97.0;
      final hashB = ((i * 41 + 7) % 89) / 89.0;
      final angle = -math.pi / 2 + (hashA - 0.5) * 1.45;
      final speed = 150.0 + hashB * 210.0;
      final vx = math.cos(angle) * speed;
      final vy = math.sin(angle) * speed;

      final x = size.width * 0.5 + vx * t;
      final y = size.height * 0.38 + vy * t + 260.0 * t * t;
      if (y > size.height + 20.0) {
        continue;
      }

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(hashA * 6.28 + t * (4.0 + hashB * 5.0));
      _piecePaint.color = _palette[i % _palette.length].withValues(
        alpha: fade.clamp(0.0, 1.0),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTRB(-5.0, -3.0, 5.0, 3.0),
          const Radius.circular(1.5),
        ),
        _piecePaint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant ConfettiBurstPainter oldDelegate) =>
      (oldDelegate.progress - progress).abs() > 0.002;
}
