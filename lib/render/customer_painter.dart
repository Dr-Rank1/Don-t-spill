import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../sim/character_state.dart';
import '../sim/glass_shape.dart';
import '../sim/ice_floater_sim.dart';
import '../sim/juice_state.dart';
import '../sim/liquid_spec.dart';
import '../sim/tray_spec.dart';
import '../sim/walk_cycle.dart';
import '../ui/theme.dart';
import 'liquid_painter.dart';
import 'particles.dart';
import 'waiter_painter.dart';

/// Procedural renderer for all 6 blob-style customer personalities and their
/// liquid-reactive expressions (`delighted`, `fine`, `concerned`, `disappointed`,
/// `furious`) built purely from circles and rounded rectangles with precreated [Paint]s.
class CustomerFigureRenderer {
  /// Creates a customer renderer with pre-allocated paints.
  CustomerFigureRenderer();

  final Paint _bodyPaint = Paint()..style = PaintingStyle.fill;
  final Paint _accentPaint = Paint()..style = PaintingStyle.fill;
  final Paint _skinPaint = Paint()..style = PaintingStyle.fill;
  final Paint _whitePaint = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.fill;
  final Paint _hatPaint = Paint()..style = PaintingStyle.fill;
  final Paint _goldPaint = Paint()
    ..color = AppColors.chaiGold
    ..style = PaintingStyle.fill;
  final Paint _beardPaint = Paint()
    ..color = const Color(0xFFF3EDE2)
    ..style = PaintingStyle.fill;
  final Paint _blushPaint = Paint()
    ..color = const Color(0xFFE85D3F).withValues(alpha: 0.45)
    ..style = PaintingStyle.fill;
  final Paint _darkFeaturePaint = Paint()
    ..color = AppColors.ink
    ..style = PaintingStyle.fill;
  final Paint _shadowPaint = Paint()
    ..color = AppColors.ink.withValues(alpha: 0.14)
    ..style = PaintingStyle.fill;
  final Paint _tablePaint = Paint()
    ..color = const Color(0xFFD59B57)
    ..style = PaintingStyle.fill;
  final Paint _outlinePaint = Paint()
    ..color = AppColors.ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.0
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// Paints [archetype] reacting with [reaction] anchored at [feetAnchor].
  void paintCustomer({
    required Canvas canvas,
    required Offset feetAnchor,
    required double figureHeightPx,
    required CustomerArchetype archetype,
    required CustomerReaction reaction,
    double timeSeconds = 0.0,
    bool showTable = false,
  }) {
    final baseScale = archetype == CustomerArchetype.hungryKid ? 0.84 : 1.0;
    final s = (figureHeightPx / 130.0) * baseScale;

    _bodyPaint.color = Color(archetype.tunicArgb);
    _accentPaint.color = Color(archetype.accentArgb);
    _skinPaint.color = switch (archetype) {
      CustomerArchetype.curiousTourist => const Color(0xFFE6AC86),
      CustomerArchetype.patientMzee => const Color(0xFF6E4128),
      CustomerArchetype.strictAuntie => const Color(0xFF754328),
      _ => const Color(0xFF8C5332),
    };
    _outlinePaint.strokeWidth = math.max(1.9, 2.7 * s);

    // Optional bounce pulse on delighted/furious reactions.
    var bobY = 0.0;
    if (reaction == CustomerReaction.delighted) {
      bobY = -math.sin(timeSeconds * 6.0).abs() * 4.5 * s;
    } else if (reaction == CustomerReaction.furious) {
      bobY = math.sin(timeSeconds * 16.0) * 1.8 * s;
    }

    // Delivery table to the left of the seated/standing customer if requested.
    if (showTable) {
      _paintDeliveryTable(canvas: canvas, feetAnchor: feetAnchor, s: s);
    }

    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(feetAnchor.dx, feetAnchor.dy + 2.0 * s),
        width: 54.0 * s,
        height: 11.0 * s,
      ),
      _shadowPaint,
    );

    canvas.save();
    canvas.translate(feetAnchor.dx, feetAnchor.dy + bobY);

    // Rounded blob torso.
    final blobRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(-22.0 * s, -62.0 * s, 44.0 * s, 60.0 * s),
      topLeft: Radius.circular(20.0 * s),
      topRight: Radius.circular(20.0 * s),
      bottomLeft: Radius.circular(14.0 * s),
      bottomRight: Radius.circular(14.0 * s),
    );
    canvas.drawRRect(blobRect, _bodyPaint);

    // Distinct chest / vest / stripes per personality before torso outline.
    _paintArchetypeTorsoDetails(
      canvas: canvas,
      archetype: archetype,
      s: s,
    );
    canvas.drawRRect(blobRect, _outlinePaint);

    // Blob hands tucked beside torso (raised happily when delighted/furious).
    final handLift = switch (reaction) {
      CustomerReaction.delighted => -10.0 * s,
      CustomerReaction.furious => -6.0 * s,
      _ => 0.0,
    };
    canvas.drawCircle(Offset(-21.0 * s, -30.0 * s + handLift), 6.0 * s, _skinPaint);
    canvas.drawCircle(Offset(-21.0 * s, -30.0 * s + handLift), 6.0 * s, _outlinePaint);
    canvas.drawCircle(Offset(21.0 * s, -30.0 * s + handLift), 6.0 * s, _skinPaint);
    canvas.drawCircle(Offset(21.0 * s, -30.0 * s + handLift), 6.0 * s, _outlinePaint);

    // Blob head circle + bridal veil back-layer if Diva Bride.
    final headCenter = Offset(0.0, -78.0 * s);
    final headR = 23.0 * s;

    if (archetype == CustomerArchetype.divaBride) {
      final veil = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(10.0 * s, -72.0 * s), width: 32.0 * s, height: 42.0 * s),
        Radius.circular(16.0 * s),
      );
      canvas.drawRRect(veil, _whitePaint);
      canvas.drawRRect(veil, _outlinePaint);
    }

    canvas.drawCircle(headCenter, headR, _skinPaint);
    canvas.drawCircle(headCenter, headR, _outlinePaint);

    // Face reaction expressions (facing slightly left toward approaching Baraka).
    _paintFaceReaction(
      canvas: canvas,
      headCenter: headCenter,
      archetype: archetype,
      reaction: reaction,
      timeSeconds: timeSeconds,
      s: s,
    );

    // Characteristic hats, glasses, wraps, and props on head.
    _paintHeadAccessories(
      canvas: canvas,
      headCenter: headCenter,
      headR: headR,
      archetype: archetype,
      s: s,
    );

    canvas.restore();
  }

  void _paintDeliveryTable({
    required Canvas canvas,
    required Offset feetAnchor,
    required double s,
  }) {
    final tableLeft = feetAnchor.dx - 64.0 * s;
    final tableTop = feetAnchor.dy - 46.0 * s;
    final legRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(tableLeft + 17.0 * s, tableTop + 8.0 * s, 9.0 * s, 38.0 * s),
      Radius.circular(4.0 * s),
    );
    canvas.drawRRect(legRect, _tablePaint);
    canvas.drawRRect(legRect, _outlinePaint);

    final topRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(tableLeft, tableTop, 44.0 * s, 11.0 * s),
      Radius.circular(5.0 * s),
    );
    canvas.drawRRect(topRect, _tablePaint);
    canvas.drawRRect(topRect, _outlinePaint);
  }

  void _paintArchetypeTorsoDetails({
    required Canvas canvas,
    required CustomerArchetype archetype,
    required double s,
  }) {
    switch (archetype) {
      case CustomerArchetype.impatientBoda:
        // Neon hi-vis vest panel + reflective strip.
        final vest = RRect.fromRectAndRadius(
          Rect.fromLTWH(-17.0 * s, -58.0 * s, 34.0 * s, 40.0 * s),
          Radius.circular(10.0 * s),
        );
        canvas.drawRRect(vest, _accentPaint);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(-17.0 * s, -36.0 * s, 34.0 * s, 6.0 * s),
            Radius.circular(2.0 * s),
          ),
          _whitePaint,
        );
        break;

      case CustomerArchetype.hungryKid:
        // Cheerful horizontal T-shirt stripe.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(-21.0 * s, -38.0 * s, 42.0 * s, 9.0 * s),
            Radius.circular(3.0 * s),
          ),
          _accentPaint,
        );
        break;

      case CustomerArchetype.divaBride:
        // Pearl necklace arc of little white circles.
        for (var i = -2; i <= 2; i++) {
          final cx = i * 5.2 * s;
          final cy = -53.0 * s + (i * i) * 1.1 * s;
          canvas.drawCircle(Offset(cx, cy), 2.8 * s, _whitePaint);
          canvas.drawCircle(Offset(cx, cy), 2.8 * s, _outlinePaint);
        }
        break;

      case CustomerArchetype.curiousTourist:
        // Safari pocket & camera hanging on chest!
        final cameraBody = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(-3.0 * s, -35.0 * s), width: 22.0 * s, height: 15.0 * s),
          Radius.circular(4.0 * s),
        );
        canvas.drawRRect(cameraBody, _darkFeaturePaint);
        canvas.drawCircle(Offset(-3.0 * s, -35.0 * s), 5.0 * s, _accentPaint);
        canvas.drawCircle(Offset(-3.0 * s, -35.0 * s), 5.0 * s, _outlinePaint);
        break;

      case CustomerArchetype.patientMzee:
        // Warm woven vertical collar placket.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(-4.0 * s, -44.0 * s), width: 8.0 * s, height: 22.0 * s),
            Radius.circular(4.0 * s),
          ),
          _accentPaint,
        );
        break;

      case CustomerArchetype.strictAuntie:
        // Bold Kitenge shawl band.
        final shawl = RRect.fromRectAndRadius(
          Rect.fromLTWH(-18.0 * s, -54.0 * s, 36.0 * s, 14.0 * s),
          Radius.circular(6.0 * s),
        );
        canvas.drawRRect(shawl, _accentPaint);
        break;
    }
  }

  void _paintFaceReaction({
    required Canvas canvas,
    required Offset headCenter,
    required CustomerArchetype archetype,
    required CustomerReaction reaction,
    required double timeSeconds,
    required double s,
  }) {
    final leftEye = Offset(headCenter.dx - 11.0 * s, headCenter.dy - 2.0 * s);
    final rightEye = Offset(headCenter.dx + 1.0 * s, headCenter.dy - 2.0 * s);

    if (archetype == CustomerArchetype.patientMzee) {
      // Soft friendly white mustache above mouth.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(headCenter.dx - 5.0 * s, headCenter.dy + 6.0 * s), width: 18.0 * s, height: 6.0 * s),
          Radius.circular(3.0 * s),
        ),
        _beardPaint,
      );
    }

    switch (reaction) {
      case CustomerReaction.delighted:
        canvas.drawCircle(leftEye, 4.5 * s, _whitePaint);
        canvas.drawCircle(rightEye, 4.5 * s, _whitePaint);
        canvas.drawCircle(Offset(leftEye.dx - 0.8 * s, leftEye.dy), 2.3 * s, _darkFeaturePaint);
        canvas.drawCircle(Offset(rightEye.dx - 0.8 * s, rightEye.dy), 2.3 * s, _darkFeaturePaint);
        canvas.drawCircle(leftEye, 4.5 * s, _outlinePaint);
        canvas.drawCircle(rightEye, 4.5 * s, _outlinePaint);

        // Bright wide grin.
        final smile = RRect.fromRectAndCorners(
          Rect.fromLTWH(headCenter.dx - 11.0 * s, headCenter.dy + 7.0 * s, 13.0 * s, 7.0 * s),
          bottomLeft: Radius.circular(6.5 * s),
          bottomRight: Radius.circular(6.5 * s),
        );
        canvas.drawRRect(smile, _whitePaint);
        canvas.drawRRect(smile, _outlinePaint);

        // Joy sparkle circles floating above head.
        final sparkR = (3.4 + math.sin(timeSeconds * 7.0) * 0.8) * s;
        canvas.drawCircle(Offset(headCenter.dx - 24.0 * s, headCenter.dy - 24.0 * s), sparkR, _goldPaint);
        canvas.drawCircle(Offset(headCenter.dx + 20.0 * s, headCenter.dy - 26.0 * s), sparkR, _goldPaint);
        break;

      case CustomerReaction.fine:
        canvas.drawCircle(leftEye, 3.8 * s, _whitePaint);
        canvas.drawCircle(rightEye, 3.8 * s, _whitePaint);
        canvas.drawCircle(Offset(leftEye.dx - 0.8 * s, leftEye.dy), 2.0 * s, _darkFeaturePaint);
        canvas.drawCircle(Offset(rightEye.dx - 0.8 * s, rightEye.dy), 2.0 * s, _darkFeaturePaint);
        canvas.drawCircle(leftEye, 3.8 * s, _outlinePaint);
        canvas.drawCircle(rightEye, 3.8 * s, _outlinePaint);

        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(headCenter.dx - 9.0 * s, headCenter.dy + 8.0 * s, 10.0 * s, 4.5 * s),
            bottomLeft: Radius.circular(4.0 * s),
            bottomRight: Radius.circular(4.0 * s),
          ),
          _whitePaint,
        );
        break;

      case CustomerReaction.concerned:
        canvas.drawCircle(leftEye, 3.8 * s, _whitePaint);
        canvas.drawCircle(rightEye, 3.8 * s, _whitePaint);
        canvas.drawCircle(leftEye, 2.0 * s, _darkFeaturePaint);
        canvas.drawCircle(rightEye, 2.0 * s, _darkFeaturePaint);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(headCenter.dx - 9.0 * s, headCenter.dy + 9.0 * s, 10.0 * s, 3.0 * s),
            Radius.circular(1.5 * s),
          ),
          _darkFeaturePaint,
        );
        break;

      case CustomerReaction.disappointed:
        // Heavy half-lidded eyes + downturned mouth.
        canvas.drawCircle(leftEye, 4.0 * s, _whitePaint);
        canvas.drawCircle(rightEye, 4.0 * s, _whitePaint);
        canvas.drawCircle(Offset(leftEye.dx, leftEye.dy + 1.0 * s), 1.8 * s, _darkFeaturePaint);
        canvas.drawCircle(Offset(rightEye.dx, rightEye.dy + 1.0 * s), 1.8 * s, _darkFeaturePaint);
        // Upper sleepy eyelids.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(leftEye.dx - 4.5 * s, leftEye.dy - 4.5 * s, 9.0 * s, 4.0 * s),
            Radius.circular(2.0 * s),
          ),
          _skinPaint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(rightEye.dx - 4.5 * s, rightEye.dy - 4.5 * s, 9.0 * s, 4.0 * s),
            Radius.circular(2.0 * s),
          ),
          _skinPaint,
        );

        final frown = RRect.fromRectAndCorners(
          Rect.fromLTWH(headCenter.dx - 10.0 * s, headCenter.dy + 9.0 * s, 11.0 * s, 5.0 * s),
          topLeft: Radius.circular(5.0 * s),
          topRight: Radius.circular(5.0 * s),
        );
        canvas.drawRRect(frown, _darkFeaturePaint);
        break;

      case CustomerReaction.furious:
        // Flushed angry blush + narrowed glowing eyes + yelling wide mouth.
        canvas.drawCircle(Offset(headCenter.dx - 13.0 * s, headCenter.dy + 5.0 * s), 5.0 * s, _blushPaint);
        canvas.drawCircle(leftEye, 4.4 * s, _whitePaint);
        canvas.drawCircle(rightEye, 4.4 * s, _whitePaint);
        canvas.drawCircle(leftEye, 2.2 * s, _darkFeaturePaint);
        canvas.drawCircle(rightEye, 2.2 * s, _darkFeaturePaint);

        // Angled angry eyebrows.
        canvas.drawLine(
          Offset(leftEye.dx - 4.0 * s, leftEye.dy - 7.5 * s),
          Offset(leftEye.dx + 4.0 * s, leftEye.dy - 4.0 * s),
          _outlinePaint,
        );
        canvas.drawLine(
          Offset(rightEye.dx - 4.0 * s, rightEye.dy - 4.0 * s),
          Offset(rightEye.dx + 4.0 * s, rightEye.dy - 7.5 * s),
          _outlinePaint,
        );

        final yell = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(headCenter.dx - 5.0 * s, headCenter.dy + 11.0 * s), width: 12.0 * s, height: 8.5 * s),
          Radius.circular(4.0 * s),
        );
        canvas.drawRRect(yell, _darkFeaturePaint);
        canvas.drawRRect(yell, _outlinePaint);

        // Comedic steam puffs above head.
        canvas.drawCircle(Offset(headCenter.dx - 16.0 * s, headCenter.dy - 30.0 * s), 4.5 * s, _whitePaint);
        canvas.drawCircle(Offset(headCenter.dx + 14.0 * s, headCenter.dy - 32.0 * s), 5.2 * s, _whitePaint);
        break;
    }
  }

  void _paintHeadAccessories({
    required Canvas canvas,
    required Offset headCenter,
    required double headR,
    required CustomerArchetype archetype,
    required double s,
  }) {
    switch (archetype) {
      case CustomerArchetype.patientMzee:
        // Embroidered pillbox kofia + round spectacles.
        _hatPaint.color = _accentPaint.color;
        final kofia = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(headCenter.dx, headCenter.dy - headR * 0.85), width: 32.0 * s, height: 14.0 * s),
          Radius.circular(6.0 * s),
        );
        canvas.drawRRect(kofia, _hatPaint);
        canvas.drawRRect(kofia, _outlinePaint);

        // Round glasses circles.
        canvas.drawCircle(Offset(headCenter.dx - 11.0 * s, headCenter.dy - 2.0 * s), 6.2 * s, _outlinePaint);
        canvas.drawCircle(Offset(headCenter.dx + 1.0 * s, headCenter.dy - 2.0 * s), 6.2 * s, _outlinePaint);
        break;

      case CustomerArchetype.impatientBoda:
        // Open-face helmet dome raised clearly above eyes + orange visor.
        _hatPaint.color = const Color(0xFF2B6777);
        final dome = RRect.fromRectAndCorners(
          Rect.fromCenter(center: Offset(headCenter.dx + 2.0 * s, headCenter.dy - 17.5 * s), width: 47.0 * s, height: 22.0 * s),
          topLeft: Radius.circular(18.0 * s),
          topRight: Radius.circular(18.0 * s),
          bottomLeft: Radius.circular(5.0 * s),
          bottomRight: Radius.circular(5.0 * s),
        );
        canvas.drawRRect(dome, _hatPaint);
        canvas.drawRRect(dome, _outlinePaint);
        final visor = RRect.fromRectAndRadius(
          Rect.fromLTWH(headCenter.dx - 23.0 * s, headCenter.dy - 21.0 * s, 26.0 * s, 7.0 * s),
          Radius.circular(3.5 * s),
        );
        canvas.drawRRect(visor, _goldPaint);
        canvas.drawRRect(visor, _outlinePaint);
        break;

      case CustomerArchetype.divaBride:
        // Golden tiara circles balanced on crown.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(headCenter.dx, headCenter.dy - headR * 0.92), width: 24.0 * s, height: 6.0 * s),
            Radius.circular(3.0 * s),
          ),
          _goldPaint,
        );
        canvas.drawCircle(Offset(headCenter.dx - 7.0 * s, headCenter.dy - headR - 3.0 * s), 3.6 * s, _goldPaint);
        canvas.drawCircle(Offset(headCenter.dx, headCenter.dy - headR - 5.5 * s), 4.5 * s, _goldPaint);
        canvas.drawCircle(Offset(headCenter.dx + 7.0 * s, headCenter.dy - headR - 3.0 * s), 3.6 * s, _goldPaint);
        break;

      case CustomerArchetype.hungryKid:
        // Backwards baseball cap with brim pointing right.
        _hatPaint.color = _accentPaint.color;
        final cap = RRect.fromRectAndCorners(
          Rect.fromCenter(center: Offset(headCenter.dx, headCenter.dy - headR * 0.72), width: 38.0 * s, height: 15.0 * s),
          topLeft: Radius.circular(14.0 * s),
          topRight: Radius.circular(14.0 * s),
        );
        canvas.drawRRect(cap, _hatPaint);
        canvas.drawRRect(cap, _outlinePaint);
        final brim = RRect.fromRectAndRadius(
          Rect.fromLTWH(headCenter.dx + 6.0 * s, headCenter.dy - headR * 0.55, 22.0 * s, 5.5 * s),
          Radius.circular(3.0 * s),
        );
        canvas.drawRRect(brim, _hatPaint);
        canvas.drawRRect(brim, _outlinePaint);
        break;

      case CustomerArchetype.strictAuntie:
        // Vibrant patterned headwrap + stern glasses.
        _hatPaint.color = _accentPaint.color;
        final wrapBase = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(headCenter.dx + 2.0 * s, headCenter.dy - headR * 0.85), width: 44.0 * s, height: 22.0 * s),
          Radius.circular(11.0 * s),
        );
        canvas.drawRRect(wrapBase, _hatPaint);
        canvas.drawRRect(wrapBase, _outlinePaint);
        final wrapTop = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(headCenter.dx + 8.0 * s, headCenter.dy - headR * 1.15), width: 22.0 * s, height: 14.0 * s),
          Radius.circular(7.0 * s),
        );
        canvas.drawRRect(wrapTop, _goldPaint);
        canvas.drawRRect(wrapTop, _outlinePaint);

        // Square spectacles.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(headCenter.dx - 11.0 * s, headCenter.dy - 2.0 * s), width: 10.5 * s, height: 8.5 * s),
            Radius.circular(2.0 * s),
          ),
          _outlinePaint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(headCenter.dx + 1.0 * s, headCenter.dy - 2.0 * s), width: 10.5 * s, height: 8.5 * s),
            Radius.circular(2.0 * s),
          ),
          _outlinePaint,
        );
        break;

      case CustomerArchetype.curiousTourist:
        // Wide-brim safari sunhat with teal band.
        _hatPaint.color = const Color(0xFFE6C88A);
        final hatDome = RRect.fromRectAndCorners(
          Rect.fromCenter(center: Offset(headCenter.dx, headCenter.dy - headR * 0.88), width: 32.0 * s, height: 14.0 * s),
          topLeft: Radius.circular(10.0 * s),
          topRight: Radius.circular(10.0 * s),
        );
        canvas.drawRRect(hatDome, _hatPaint);
        canvas.drawRRect(hatDome, _outlinePaint);
        final wideBrim = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(headCenter.dx - 2.0 * s, headCenter.dy - headR * 0.65), width: 54.0 * s, height: 7.5 * s),
          Radius.circular(4.0 * s),
        );
        canvas.drawRRect(wideBrim, _hatPaint);
        canvas.drawRRect(wideBrim, _outlinePaint);
        break;
    }
  }
}

/// Standalone [CustomPainter] for displaying any single customer archetype + reaction.
class CustomerPainter extends CustomPainter {
  /// Creates a customer figure painter.
  CustomerPainter({
    required this.archetype,
    required this.reaction,
    this.timeSeconds = 0.0,
    this.showTable = true,
    super.repaint,
  });

  final CustomerArchetype archetype;
  final CustomerReaction reaction;
  final double timeSeconds;
  final bool showTable;

  final CustomerFigureRenderer _renderer = CustomerFigureRenderer();

  @override
  void paint(Canvas canvas, Size size) {
    _renderer.paintCustomer(
      canvas: canvas,
      feetAnchor: Offset(size.width * 0.56, size.height * 0.86),
      figureHeightPx: size.height * 0.62,
      archetype: archetype,
      reaction: reaction,
      timeSeconds: timeSeconds,
      showTable: showTable,
    );
  }

  @override
  bool shouldRepaint(covariant CustomerPainter oldDelegate) =>
      oldDelegate.archetype != archetype ||
      oldDelegate.reaction != reaction ||
      oldDelegate.showTable != showTable ||
      oldDelegate.timeSeconds != timeSeconds;
}

/// Foreground stage painter drawing Baraka (left-center) carrying his tray/glass
/// and the waiting customer + table in world space as delivery approaches.
class StageForegroundPainter extends CustomPainter {
  /// Creates a composite foreground character & delivery scene painter.
  StageForegroundPainter({
    required this.walk,
    required this.trayAngleRad,
    required this.expression,
    required this.skin,
    required this.glassShape,
    required this.liquidSpec,
    required this.heights,
    required this.foam,
    required this.sloshEnergy,
    required this.nearRimRatio,
    required this.totalSpilled,
    required this.rimVolume,
    required this.timeSeconds,
    required this.qualityTier,
    required this.liquidPainter,
    required this.customerArchetype,
    required this.customerReaction,
    required this.characterScreenOffsetX,
    required this.customerDistancePx,
    this.groundTopRatio = 0.76,
    this.shaderCache,
    this.particles,
    this.tray = TraySpec.standard,
    this.iceSim,
    this.cherryAttached = false,
    this.cherryXNorm = 0.5,
    this.cherryYFrac = 0.85,
    this.cherryAngleRad = 0.0,
    this.trailSamples,
    this.trailNowSeconds,
    this.forceTierA = false,
    this.multiCups,
    super.repaint,
  });

  final WalkCycleState walk;
  final double trayAngleRad;
  final WaiterExpression expression;
  final WaiterOutfitSkin skin;
  final GlassShape glassShape;
  final LiquidSpec liquidSpec;
  final Float64List heights;
  final Float64List foam;
  final double sloshEnergy;
  final double nearRimRatio;
  final double totalSpilled;
  final double rimVolume;
  final double timeSeconds;
  final QualityTier qualityTier;
  final LiquidPainter liquidPainter;
  final CustomerArchetype customerArchetype;
  final CustomerReaction customerReaction;
  final double characterScreenOffsetX;
  final double customerDistancePx;
  final double groundTopRatio;
  final LiquidShaderCache? shaderCache;
  final ParticleSystem? particles;
  final TraySpec tray;
  final IceFloaterSim? iceSim;
  final bool cherryAttached;
  final double cherryXNorm;
  final double cherryYFrac;
  final double cherryAngleRad;
  final List<TrayTrailSample>? trailSamples;
  final double? trailNowSeconds;
  final bool forceTierA;
  final List<TrayCupRenderSnapshot>? multiCups;

  static final WaiterFigureRenderer _waiter = WaiterFigureRenderer();
  static final CustomerFigureRenderer _customer = CustomerFigureRenderer();

  @override
  void paint(Canvas canvas, Size size) {
    final floorY = size.height * groundTopRatio + 8.0;
    final barakaX = size.width * 0.36 + characterScreenOffsetX;
    final customerX = barakaX + customerDistancePx;

    if (customerX > -80.0 && customerX < size.width + 120.0) {
      _customer.paintCustomer(
        canvas: canvas,
        feetAnchor: Offset(customerX, floorY),
        figureHeightPx: size.height * 0.36,
        archetype: customerArchetype,
        reaction: customerReaction,
        timeSeconds: timeSeconds,
        showTable: true,
      );
    }

    _waiter.paintWaiter(
      canvas: canvas,
      feetAnchor: Offset(barakaX, floorY),
      figureHeightPx: size.height * 0.42,
      walk: walk,
      trayAngleRad: trayAngleRad,
      expression: expression,
      skin: skin,
      glassShape: glassShape,
      liquidSpec: liquidSpec,
      heights: heights,
      foam: foam,
      sloshEnergy: sloshEnergy,
      nearRimRatio: nearRimRatio,
      totalSpilled: totalSpilled,
      rimVolume: rimVolume,
      timeSeconds: timeSeconds,
      qualityTier: qualityTier,
      liquidPainter: liquidPainter,
      shaderCache: shaderCache,
      particles: particles,
      tray: tray,
      iceSim: iceSim,
      cherryAttached: cherryAttached,
      cherryXNorm: cherryXNorm,
      cherryYFrac: cherryYFrac,
      cherryAngleRad: cherryAngleRad,
      trailSamples: trailSamples,
      trailNowSeconds: trailNowSeconds,
      forceTierA: forceTierA,
      multiCups: multiCups,
    );
  }

  @override
  bool shouldRepaint(covariant StageForegroundPainter oldDelegate) =>
      oldDelegate.timeSeconds != timeSeconds ||
      oldDelegate.trayAngleRad != trayAngleRad ||
      oldDelegate.expression != expression ||
      oldDelegate.customerArchetype != customerArchetype ||
      oldDelegate.customerReaction != customerReaction ||
      oldDelegate.customerDistancePx != customerDistancePx ||
      oldDelegate.multiCups?.length != multiCups?.length;
}
