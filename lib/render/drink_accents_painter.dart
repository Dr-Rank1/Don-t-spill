/// Shared procedural accents shared across Sim Lab, Render Lab, and Stage views:
/// glowing potion aura, 1D floating ice cubes & clink sparks, Milkshake surface
/// cherry, and 1.5-second tray tilt ghost trail.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../sim/ice_floater_sim.dart';
import '../sim/juice_state.dart';
import '../sim/liquid_spec.dart';
import '../ui/theme.dart';

/// Zero-`saveLayer` helper painters for drink-specific procedural accents.
abstract final class DrinkAccentsPainter {
  static final Paint _glowPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _iceFillPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _iceEdgePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..strokeJoin = StrokeJoin.round;
  static final Paint _iceGlintPaint = Paint()
    ..color = Colors.white.withValues(alpha: 0.72)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5
    ..strokeCap = StrokeCap.round;
  static final Paint _cherryFillPaint = Paint()
    ..color = const Color(0xFFD92B3A)
    ..style = PaintingStyle.fill;
  static final Paint _cherryStrokePaint = Paint()
    ..color = AppColors.ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.8;
  static final Paint _stemPaint = Paint()
    ..color = const Color(0xFF2E6B34)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0
    ..strokeCap = StrokeCap.round;
  static final Paint _trailPaint = Paint()
    ..style = PaintingStyle.fill;
  static final Path _stemPath = Path();

  /// Paints soft luminous aura behind Glowing Potion liquid.
  static void paintPotionGlow({
    required Canvas canvas,
    required Rect interiorBounds,
    required LiquidSpec spec,
    required double timeSeconds,
  }) {
    if (spec.glowIntensity <= 0.01) {
      return;
    }
    final pulse = 0.85 + 0.15 * math.sin(timeSeconds * 4.2);
    _glowPaint.color = const Color(0xFF3BF4D4).withValues(
      alpha: 0.24 * spec.glowIntensity * pulse,
    );
    canvas.drawOval(interiorBounds.inflate(8.0), _glowPaint);

    _glowPaint.color = const Color(0xFF6B38FB).withValues(
      alpha: 0.16 * spec.glowIntensity * pulse,
    );
    canvas.drawOval(interiorBounds.inflate(14.0), _glowPaint);
  }

  /// Paints buoyant 1D floating ice cubes & recent wall-hit clink rings.
  static void paintIceCubes({
    required Canvas canvas,
    required Rect interiorBounds,
    required double widthMeters,
    required double rimHeightMeters,
    required IceFloaterSim iceSim,
  }) {
    if (iceSim.cubeCount <= 0 || widthMeters <= 0.0 || rimHeightMeters <= 0.0) {
      return;
    }
    final pxPerMeterX = interiorBounds.width / widthMeters;
    final pxPerMeterY = interiorBounds.height / rimHeightMeters;

    for (var i = 0; i < iceSim.cubeCount; i++) {
      final cube = iceSim.cubes[i];
      if (!cube.active) {
        continue;
      }
      final sidePx = (cube.sizeMeters * pxPerMeterX).clamp(8.0, 26.0);
      final uX = (cube.xMeters / widthMeters).clamp(0.0, 1.0);
      final cx = interiorBounds.left + uX * interiorBounds.width;
      final cy = interiorBounds.bottom - cube.surfaceYFrac * rimHeightMeters * pxPerMeterY;

      canvas.save();
      canvas.translate(cx, cy + 1.5);
      canvas.rotate(cube.angleRad);

      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: sidePx, height: sidePx * 0.88),
        Radius.circular(sidePx * 0.22),
      );
      _iceFillPaint.color = const Color(0xCCEEF9FF);
      _iceEdgePaint.color = AppColors.ink.withValues(alpha: 0.70);
      canvas.drawRRect(rect, _iceFillPaint);
      canvas.drawRRect(rect, _iceEdgePaint);

      // Subtle inner specular glint.
      canvas.drawLine(
        Offset(-sidePx * 0.28, -sidePx * 0.22),
        Offset(sidePx * 0.12, -sidePx * 0.22),
        _iceGlintPaint,
      );
      canvas.restore();

      // Brief starburst clink ring when cube bounces off glass wall.
      if (cube.lastClinkAge < 0.24) {
        final t = (1.0 - cube.lastClinkAge / 0.24).clamp(0.0, 1.0);
        final clinkR = (1.0 - t) * 14.0 + 4.0;
        _iceEdgePaint.color = AppColors.cardWhite.withValues(alpha: t * 0.90);
        canvas.drawCircle(Offset(cx, cy - sidePx * 0.3), clinkR, _iceEdgePaint);
      }
    }
  }

  /// Paints Milkshake cherry perched atop the whipped-cream surface (or none when fell off).
  static void paintMilkshakeCherry({
    required Canvas canvas,
    required Rect interiorBounds,
    required bool hasCherry,
    required bool cherryAttached,
    required double cherryXNorm,
    required double cherryYFrac,
    required double cherryAngleRad,
  }) {
    if (!hasCherry || !cherryAttached) {
      return;
    }
    final radius = (interiorBounds.width * 0.11).clamp(5.0, 9.5);
    final cx =
        interiorBounds.left + cherryXNorm.clamp(0.05, 0.95) * interiorBounds.width;
    final cy =
        interiorBounds.bottom - cherryYFrac.clamp(0.08, 1.08) * interiorBounds.height;

    canvas.save();
    canvas.translate(cx, cy - radius * 0.45);
    canvas.rotate(cherryAngleRad * 0.8);

    // Stem curving smoothly above cherry.
    _stemPath
      ..reset()
      ..moveTo(0.0, -radius * 0.7)
      ..quadraticBezierTo(radius * 0.55, -radius * 2.1, radius * 1.15, -radius * 1.7);
    canvas.drawPath(_stemPath, _stemPaint);

    // Glossy cherry berry body.
    canvas.drawCircle(Offset.zero, radius, _cherryFillPaint);
    canvas.drawCircle(Offset.zero, radius, _cherryStrokePaint);

    // Specular gleam.
    _trailPaint.color = Colors.white.withValues(alpha: 0.78);
    canvas.drawCircle(
      Offset(-radius * 0.32, -radius * 0.32),
      radius * 0.26,
      _trailPaint,
    );

    canvas.restore();
  }

  /// Paints the faint 1.5-second ghost trail arc of tray rim motion in tray pivot space.
  static void paintTrayGhostTrail({
    required Canvas canvas,
    required List<TrayTrailSample> samples,
    required double nowSeconds,
    required double arcRadiusPx,
  }) {
    if (samples.isEmpty || arcRadiusPx <= 4.0) {
      return;
    }
    for (var i = 0; i < samples.length; i++) {
      final s = samples[i];
      if (!s.valid) {
        continue;
      }
      final age = nowSeconds - s.timestampSeconds;
      if (age < 0.0 || age > JuiceState.trailWindowSeconds) {
        continue;
      }
      final alpha = (1.0 - age / JuiceState.trailWindowSeconds) * 0.36;
      if (alpha <= 0.01) {
        continue;
      }
      final dotR = (2.0 + (1.0 - age / JuiceState.trailWindowSeconds) * 2.4)
          .clamp(1.5, 4.5);
      _trailPaint.color = AppColors.coastalTeal.withValues(alpha: alpha);

      // Mark both left and right tray rim tips across the past 1.5s.
      final dx = math.cos(s.angleRad) * arcRadiusPx;
      final dy = math.sin(s.angleRad) * arcRadiusPx;
      canvas.drawCircle(Offset(dx, dy), dotR, _trailPaint);
      canvas.drawCircle(Offset(-dx, -dy), dotR, _trailPaint);
    }
  }
}
