import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../sim/character_state.dart';
import '../sim/ice_floater_sim.dart';
import '../sim/juice_state.dart';
import '../sim/liquid_spec.dart';
import '../sim/tray_spec.dart';
import '../sim/walk_cycle.dart';
import '../ui/theme.dart';
import 'drink_accents_painter.dart';
import 'glass_painter.dart';
import 'liquid_painter.dart';
import 'particles.dart';

/// Visual snapshot for one cup on a multi-cup tray (Tray of Three).
class TrayCupRenderSnapshot {
  /// Creates a cup render snapshot.
  TrayCupRenderSnapshot({
    required this.heights,
    required this.foam,
    required this.sloshEnergy,
    required this.nearRimRatio,
    required this.remainingFraction,
    this.iceSim,
    this.cherryAttached = false,
    this.cherryXNorm = 0.5,
    this.cherryYFrac = 0.85,
    this.cherryAngleRad = 0.0,
  });

  final Float64List heights;
  final Float64List foam;
  double sloshEnergy;
  double nearRimRatio;
  double remainingFraction;
  IceFloaterSim? iceSim;
  bool cherryAttached;
  double cherryXNorm;
  double cherryYFrac;
  double cherryAngleRad;

  /// Updates telemetry fields in place to keep render synchronization zero-alloc.
  void updateMetrics({
    required double sloshEnergy,
    required double nearRimRatio,
    required double remainingFraction,
    required IceFloaterSim? iceSim,
    required bool cherryAttached,
    required double cherryXNorm,
    required double cherryYFrac,
    required double cherryAngleRad,
  }) {
    this.sloshEnergy = sloshEnergy;
    this.nearRimRatio = nearRimRatio;
    this.remainingFraction = remainingFraction;
    this.iceSim = iceSim;
    this.cherryAttached = cherryAttached;
    this.cherryXNorm = cherryXNorm;
    this.cherryYFrac = cherryYFrac;
    this.cherryAngleRad = cherryAngleRad;
  }
}

/// Procedural Baraka waiter renderer built purely from circles and rounded
/// rectangles with precreated [Paint] objects, synchronized walk gait,
/// squash-and-stretch, expression states, skin color parameters, and a live
/// tray holding the simulated vessel & liquid.
class WaiterFigureRenderer {
  /// Creates a reusable Baraka renderer with pre-allocated paints.
  WaiterFigureRenderer();

  static const GlassPainter _glassPainter = GlassPainter();

  final Paint _skinPaint = Paint()
    ..color = const Color(0xFF7B482B)
    ..style = PaintingStyle.fill;
  final Paint _skinShadowPaint = Paint()
    ..color = const Color(0xFF61361F)
    ..style = PaintingStyle.fill;
  final Paint _hairPaint = Paint()
    ..color = const Color(0xFF211A16)
    ..style = PaintingStyle.fill;
  final Paint _capPaint = Paint()..style = PaintingStyle.fill;
  final Paint _shirtPaint = Paint()..style = PaintingStyle.fill;
  final Paint _apronPaint = Paint()..style = PaintingStyle.fill;
  final Paint _bowtiePaint = Paint()..style = PaintingStyle.fill;
  final Paint _trouserPaint = Paint()..style = PaintingStyle.fill;
  final Paint _shoePaint = Paint()
    ..color = AppColors.ink
    ..style = PaintingStyle.fill;
  final Paint _trayPaint = Paint()..style = PaintingStyle.fill;
  final Paint _accentPaint = Paint()..style = PaintingStyle.fill;
  final Paint _eyeWhitePaint = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.fill;
  final Paint _pupilPaint = Paint()
    ..color = AppColors.ink
    ..style = PaintingStyle.fill;
  final Paint _sweatPaint = Paint()
    ..color = const Color(0xFF56CCF2)
    ..style = PaintingStyle.fill;
  final Paint _mouthDarkPaint = Paint()
    ..color = const Color(0xFF3E1C14)
    ..style = PaintingStyle.fill;
  final Paint _cheekPaint = Paint()
    ..color = const Color(0xFFE85D3F).withValues(alpha: 0.35)
    ..style = PaintingStyle.fill;
  final Paint _shadowOvalPaint = Paint()
    ..color = AppColors.ink.withValues(alpha: 0.14)
    ..style = PaintingStyle.fill;
  final Paint _outlinePaint = Paint()
    ..color = AppColors.ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.0
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// Paints Baraka walking right with ground feet at [feetAnchor] and optional
  /// live tray vessel + [LiquidPainter] + [ParticleSystem].
  void paintWaiter({
    required Canvas canvas,
    required Offset feetAnchor,
    required double figureHeightPx,
    required WalkCycleState walk,
    required double trayAngleRad,
    required WaiterExpression expression,
    required WaiterOutfitSkin skin,
    GlassShape glassShape = GlassShape.tumbler,
    LiquidSpec? liquidSpec,
    Float64List? heights,
    Float64List? foam,
    double sloshEnergy = 0.0,
    double nearRimRatio = 0.0,
    double totalSpilled = 0.0,
    double rimVolume = 1.0,
    double timeSeconds = 0.0,
    QualityTier qualityTier = QualityTier.high,
    LiquidPainter? liquidPainter,
    LiquidShaderCache? shaderCache,
    ParticleSystem? particles,
    TraySpec tray = TraySpec.standard,
    IceFloaterSim? iceSim,
    bool cherryAttached = false,
    double cherryXNorm = 0.5,
    double cherryYFrac = 0.85,
    double cherryAngleRad = 0.0,
    List<TrayTrailSample>? trailSamples,
    double? trailNowSeconds,
    bool forceTierA = false,
    List<TrayCupRenderSnapshot>? multiCups,
  }) {
    final s = figureHeightPx / 160.0;

    // Configure precreated paints from skin color parameters.
    _capPaint.color = Color(skin.capArgb);
    _shirtPaint.color = Color(skin.shirtArgb);
    _apronPaint.color = Color(skin.apronArgb);
    _bowtiePaint.color = Color(skin.bowtieArgb);
    _trouserPaint.color = Color(skin.trouserArgb);
    _accentPaint.color = Color(skin.accentArgb);
    _trayPaint.color = nearRimRatio >= 0.92
        ? AppColors.coralAlert
        : Color(skin.trayArgb);
    _outlinePaint.strokeWidth = math.max(2.0, 2.8 * s);

    // Compute world puddle directly under Baraka's feet when liquid spills.
    if (liquidSpec != null && totalSpilled > 0.0) {
      PuddlePainter.paint(
        canvas: canvas,
        floorCenter: feetAnchor,
        totalSpilled: totalSpilled,
        rimVolume: rimVolume,
        spec: liquidSpec,
      );
    }

    // Soft character contact shadow on ground.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(feetAnchor.dx, feetAnchor.dy + 2.0 * s),
        width: 58.0 * s * walk.squashX,
        height: 11.0 * s,
      ),
      _shadowOvalPaint,
    );

    // Apply volume-preserving squash-and-stretch + walk bob around ground feet.
    canvas.save();
    canvas.translate(feetAnchor.dx, feetAnchor.dy + walk.hipBobPx * s);
    canvas.scale(walk.squashX, walk.squashY);

    final phaseAngle = walk.walkPhase * math.pi * 2.0;
    final legSwing = math.sin(phaseAngle) * 0.56;
    final hipY = -44.0 * s;

    // Back arm (left arm swinging gently opposite front gait).
    _paintLeg(
      canvas: canvas,
      hip: Offset(-5.0 * s, hipY),
      swingRad: -legSwing,
      phaseAngle: phaseAngle + math.pi,
      s: s,
      isBack: true,
    );

    // Back swinging arm balanced behind torso.
    _paintRearArm(
      canvas: canvas,
      shoulder: Offset(-6.0 * s, -96.0 * s),
      swingRad: legSwing * 0.45,
      s: s,
    );

    // Front leg.
    _paintLeg(
      canvas: canvas,
      hip: Offset(5.0 * s, hipY),
      swingRad: legSwing,
      phaseAngle: phaseAngle,
      s: s,
      isBack: false,
    );

    // Torso (rounded shirt + apron + pocket + signature bowtie).
    _paintTorso(canvas: canvas, s: s);

    // Head, curly fade hair, waiter cap, & liquid-reactive facial expression.
    _paintHead(
      canvas: canvas,
      center: Offset(3.0 * s, -124.0 * s),
      expression: expression,
      timeSeconds: timeSeconds,
      s: s,
    );

    // Shoulder carry arm supporting tray pivot cleanly out front (face unobstructed).
    final shoulder = Offset(10.0 * s, -98.0 * s);
    final trayPivot = Offset(54.0 * s, -116.0 * s);
    _paintCarryArm(
      canvas: canvas,
      shoulder: shoulder,
      handTarget: Offset(trayPivot.dx, trayPivot.dy + 9.0 * s),
      s: s,
    );

    // Rotating tray & full Glass + Liquid + Exterior Particles on Baraka's hand.
    _paintTrayAndDrink(
      canvas: canvas,
      trayPivot: trayPivot,
      trayAngleRad: trayAngleRad,
      s: s,
      glassShape: glassShape,
      liquidSpec: liquidSpec,
      heights: heights,
      foam: foam,
      sloshEnergy: sloshEnergy,
      nearRimRatio: nearRimRatio,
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
      trailNowSeconds: trailNowSeconds ?? timeSeconds,
      forceTierA: forceTierA,
      multiCups: multiCups,
    );

    canvas.restore();
  }

  void _paintLeg({
    required Canvas canvas,
    required Offset hip,
    required double swingRad,
    required double phaseAngle,
    required double s,
    required bool isBack,
  }) {
    final kneeBend = math.max(0.0, math.cos(phaseAngle)) * 0.52;
    final thighLen = 22.0 * s;
    final shinLen = 21.0 * s;

    canvas.save();
    canvas.translate(hip.dx, hip.dy);
    canvas.rotate(swingRad);

    final thighRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(0.0, thighLen * 0.45), width: 13.0 * s, height: thighLen),
      Radius.circular(6.5 * s),
    );
    canvas.drawRRect(thighRect, _trouserPaint);
    canvas.drawRRect(thighRect, _outlinePaint);

    // Knee hinge -> shin + sneaker shoe.
    canvas.translate(0.0, thighLen * 0.85);
    canvas.rotate(kneeBend);

    final shinRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(0.0, shinLen * 0.48), width: 11.5 * s, height: shinLen),
      Radius.circular(5.5 * s),
    );
    canvas.drawRRect(shinRect, _trouserPaint);
    canvas.drawRRect(shinRect, _outlinePaint);

    // Rounded shoe pointing right (+x).
    final shoeRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(-5.0 * s, shinLen * 0.82, 20.0 * s, 9.5 * s),
      topLeft: Radius.circular(5.0 * s),
      topRight: Radius.circular(8.0 * s),
      bottomLeft: Radius.circular(3.5 * s),
      bottomRight: Radius.circular(4.0 * s),
    );
    canvas.drawRRect(shoeRect, _shoePaint);
    if (!isBack) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(-3.0 * s, shinLen * 0.82 + 6.5 * s, 16.0 * s, 2.5 * s),
          Radius.circular(1.2 * s),
        ),
        _shirtPaint,
      );
    }

    canvas.restore();
  }

  void _paintRearArm({
    required Canvas canvas,
    required Offset shoulder,
    required double swingRad,
    required double s,
  }) {
    canvas.save();
    canvas.translate(shoulder.dx, shoulder.dy);
    canvas.rotate(-0.35 + swingRad);

    final armRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(0.0, 17.0 * s), width: 11.0 * s, height: 34.0 * s),
      Radius.circular(5.5 * s),
    );
    canvas.drawRRect(armRect, _shirtPaint);
    canvas.drawRRect(armRect, _outlinePaint);
    canvas.drawCircle(Offset(0.0, 34.0 * s), 5.5 * s, _skinShadowPaint);
    canvas.drawCircle(Offset(0.0, 34.0 * s), 5.5 * s, _outlinePaint);
    canvas.restore();
  }

  void _paintTorso({required Canvas canvas, required double s}) {
    // Rounded shirt torso.
    final shirtBody = RRect.fromRectAndRadius(
      Rect.fromLTWH(-18.0 * s, -104.0 * s, 38.0 * s, 58.0 * s),
      Radius.circular(16.0 * s),
    );
    canvas.drawRRect(shirtBody, _shirtPaint);
    canvas.drawRRect(shirtBody, _outlinePaint);

    // Apron covering front waist and hips.
    final apronRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(-14.0 * s, -80.0 * s, 35.0 * s, 40.0 * s),
      topLeft: Radius.circular(6.0 * s),
      topRight: Radius.circular(6.0 * s),
      bottomLeft: Radius.circular(12.0 * s),
      bottomRight: Radius.circular(12.0 * s),
    );
    canvas.drawRRect(apronRect, _apronPaint);
    canvas.drawRRect(apronRect, _outlinePaint);

    // Apron pocket accent strip.
    final pocket = RRect.fromRectAndRadius(
      Rect.fromLTWH(-4.0 * s, -65.0 * s, 18.0 * s, 11.0 * s),
      Radius.circular(4.0 * s),
    );
    canvas.drawRRect(pocket, _accentPaint);
    canvas.drawRRect(pocket, _outlinePaint);

    // Signature bow tie built from two rounded wing rects + central knot circle.
    final bowCenter = Offset(8.0 * s, -98.0 * s);
    final leftWing = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(bowCenter.dx - 7.5 * s, bowCenter.dy), width: 11.0 * s, height: 9.0 * s),
      Radius.circular(3.5 * s),
    );
    final rightWing = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(bowCenter.dx + 7.5 * s, bowCenter.dy), width: 11.0 * s, height: 9.0 * s),
      Radius.circular(3.5 * s),
    );
    canvas.drawRRect(leftWing, _bowtiePaint);
    canvas.drawRRect(leftWing, _outlinePaint);
    canvas.drawRRect(rightWing, _bowtiePaint);
    canvas.drawRRect(rightWing, _outlinePaint);
    canvas.drawCircle(bowCenter, 4.0 * s, _bowtiePaint);
    canvas.drawCircle(bowCenter, 4.0 * s, _outlinePaint);
  }

  void _paintHead({
    required Canvas canvas,
    required Offset center,
    required WaiterExpression expression,
    required double timeSeconds,
    required double s,
  }) {
    final headR = 22.0 * s;

    // Back curly hair afro puffs (circles along top/back edge).
    canvas.drawCircle(Offset(center.dx - 14.0 * s, center.dy - 6.0 * s), 12.0 * s, _hairPaint);
    canvas.drawCircle(Offset(center.dx - 8.0 * s, center.dy - 15.0 * s), 13.0 * s, _hairPaint);
    canvas.drawCircle(Offset(center.dx + 3.0 * s, center.dy - 17.0 * s), 12.0 * s, _hairPaint);

    // Head circle.
    canvas.drawCircle(center, headR, _skinPaint);
    canvas.drawCircle(center, headR, _outlinePaint);

    // Waiter cap resting rakishly on head (rounded crown + crisp brim).
    canvas.save();
    canvas.translate(center.dx - 1.0 * s, center.dy - headR * 0.72);
    canvas.rotate(-0.14);
    final capCrown = RRect.fromRectAndCorners(
      Rect.fromCenter(center: Offset(0.0, -7.0 * s), width: 32.0 * s, height: 15.0 * s),
      topLeft: Radius.circular(10.0 * s),
      topRight: Radius.circular(10.0 * s),
      bottomLeft: Radius.circular(3.0 * s),
      bottomRight: Radius.circular(3.0 * s),
    );
    canvas.drawRRect(capCrown, _capPaint);
    canvas.drawRRect(capCrown, _outlinePaint);
    final capBand = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(4.0 * s, 0.5 * s), width: 38.0 * s, height: 6.5 * s),
      Radius.circular(3.2 * s),
    );
    canvas.drawRRect(capBand, _accentPaint);
    canvas.drawRRect(capBand, _outlinePaint);
    canvas.restore();

    // Ear & warm cheek blush facing camera side.
    canvas.drawCircle(Offset(center.dx - headR * 0.75, center.dy + 2.0 * s), 6.0 * s, _skinPaint);
    canvas.drawCircle(Offset(center.dx - headR * 0.75, center.dy + 2.0 * s), 6.0 * s, _outlinePaint);
    canvas.drawCircle(Offset(center.dx + 4.0 * s, center.dy + 7.0 * s), 4.5 * s, _cheekPaint);

    // Eyes shifted slightly right (+x) because Baraka walks right toward destination.
    final leftEye = Offset(center.dx + 3.5 * s, center.dy - 1.0 * s);
    final rightEye = Offset(center.dx + 14.0 * s, center.dy - 1.0 * s);

    switch (expression) {
      case WaiterExpression.calm:
        canvas.drawCircle(leftEye, 4.2 * s, _eyeWhitePaint);
        canvas.drawCircle(rightEye, 4.2 * s, _eyeWhitePaint);
        canvas.drawCircle(Offset(leftEye.dx + 1.0 * s, leftEye.dy), 2.3 * s, _pupilPaint);
        canvas.drawCircle(Offset(rightEye.dx + 1.0 * s, rightEye.dy), 2.3 * s, _pupilPaint);
        canvas.drawCircle(leftEye, 4.2 * s, _outlinePaint);
        canvas.drawCircle(rightEye, 4.2 * s, _outlinePaint);

        // Warm cheerful smile pill/arc.
        final smile = RRect.fromRectAndCorners(
          Rect.fromLTWH(center.dx + 3.0 * s, center.dy + 6.5 * s, 12.0 * s, 6.0 * s),
          bottomLeft: Radius.circular(6.0 * s),
          bottomRight: Radius.circular(6.0 * s),
        );
        canvas.drawRRect(smile, _eyeWhitePaint);
        canvas.drawRRect(smile, _outlinePaint);
        break;

      case WaiterExpression.strain:
        // Wide stressed eyes + small tense pupils.
        canvas.drawCircle(leftEye, 5.8 * s, _eyeWhitePaint);
        canvas.drawCircle(rightEye, 5.8 * s, _eyeWhitePaint);
        canvas.drawCircle(Offset(leftEye.dx + 1.5 * s, leftEye.dy - 0.5 * s), 2.0 * s, _pupilPaint);
        canvas.drawCircle(Offset(rightEye.dx + 1.5 * s, rightEye.dy - 0.5 * s), 2.0 * s, _pupilPaint);
        canvas.drawCircle(leftEye, 5.8 * s, _outlinePaint);
        canvas.drawCircle(rightEye, 5.8 * s, _outlinePaint);

        // Tense clenched mouth rounded rect.
        final clenched = RRect.fromRectAndRadius(
          Rect.fromLTWH(center.dx + 2.5 * s, center.dy + 7.5 * s, 13.0 * s, 4.5 * s),
          Radius.circular(2.2 * s),
        );
        canvas.drawRRect(clenched, _eyeWhitePaint);
        canvas.drawRRect(clenched, _outlinePaint);

        // Animated sweat drop bobbing beside temple.
        final sweatY = center.dy - 10.0 * s + (math.sin(timeSeconds * 8.0) * 1.5 * s);
        final drop = Offset(center.dx - 10.0 * s, sweatY);
        canvas.drawCircle(drop, 4.0 * s, _sweatPaint);
        canvas.drawCircle(drop, 4.0 * s, _outlinePaint);
        break;

      case WaiterExpression.oops:
        // Huge panicked wide eyes.
        canvas.drawCircle(leftEye, 6.8 * s, _eyeWhitePaint);
        canvas.drawCircle(rightEye, 6.8 * s, _eyeWhitePaint);
        canvas.drawCircle(leftEye, 1.8 * s, _pupilPaint);
        canvas.drawCircle(rightEye, 1.8 * s, _pupilPaint);
        canvas.drawCircle(leftEye, 6.8 * s, _outlinePaint);
        canvas.drawCircle(rightEye, 6.8 * s, _outlinePaint);

        // Big comical rounded "O" mouth.
        final mouth = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(center.dx + 8.5 * s, center.dy + 10.5 * s), width: 10.0 * s, height: 11.5 * s),
          Radius.circular(5.5 * s),
        );
        canvas.drawRRect(mouth, _mouthDarkPaint);
        canvas.drawRRect(mouth, _outlinePaint);

        // Twin panic sweat droplets.
        canvas.drawCircle(Offset(center.dx - 12.0 * s, center.dy - 8.0 * s), 4.0 * s, _sweatPaint);
        canvas.drawCircle(Offset(center.dx - 12.0 * s, center.dy - 8.0 * s), 4.0 * s, _outlinePaint);
        break;
    }
  }

  void _paintCarryArm({
    required Canvas canvas,
    required Offset shoulder,
    required Offset handTarget,
    required double s,
  }) {
    // Bend elbow smoothly below midpoint so forearm holds tray cleanly out front.
    final elbow = Offset(shoulder.dx + 24.0 * s, shoulder.dy + 13.0 * s);

    _drawCapsuleSegment(canvas, shoulder, elbow, 10.5 * s, _shirtPaint);
    _drawCapsuleSegment(canvas, elbow, handTarget, 9.5 * s, _skinPaint);

    // Supporting palm circle under tray hub.
    canvas.drawCircle(handTarget, 5.5 * s, _skinPaint);
    canvas.drawCircle(handTarget, 5.5 * s, _outlinePaint);
  }

  void _drawCapsuleSegment(
    Canvas canvas,
    Offset start,
    Offset end,
    double width,
    Paint fillPaint,
  ) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    final angle = math.atan2(dy, dx);

    canvas.save();
    canvas.translate(start.dx, start.dy);
    canvas.rotate(angle);
    final seg = RRect.fromRectAndRadius(
      Rect.fromLTRB(-width * 0.45, -width * 0.5, len + width * 0.45, width * 0.5),
      Radius.circular(width * 0.5),
    );
    canvas.drawRRect(seg, fillPaint);
    canvas.drawRRect(seg, _outlinePaint);
    canvas.restore();
  }

  void _paintTrayAndDrink({
    required Canvas canvas,
    required Offset trayPivot,
    required double trayAngleRad,
    required double s,
    required GlassShape glassShape,
    required LiquidSpec? liquidSpec,
    required Float64List? heights,
    required Float64List? foam,
    required double sloshEnergy,
    required double nearRimRatio,
    required double timeSeconds,
    required QualityTier qualityTier,
    required LiquidPainter? liquidPainter,
    required LiquidShaderCache? shaderCache,
    required ParticleSystem? particles,
    required TraySpec tray,
    required IceFloaterSim? iceSim,
    required bool cherryAttached,
    required double cherryXNorm,
    required double cherryYFrac,
    required double cherryAngleRad,
    required List<TrayTrailSample>? trailSamples,
    required double trailNowSeconds,
    required bool forceTierA,
    List<TrayCupRenderSnapshot>? multiCups,
  }) {
    if (multiCups != null && multiCups.length >= 2) {
      _paintMultiCupTrayAndDrinks(
        canvas: canvas,
        trayPivot: trayPivot,
        trayAngleRad: trayAngleRad,
        s: s,
        glassShape: glassShape,
        liquidSpec: liquidSpec,
        timeSeconds: timeSeconds,
        qualityTier: qualityTier,
        liquidPainter: liquidPainter,
        shaderCache: shaderCache,
        particles: particles,
        tray: tray,
        trailSamples: trailSamples,
        trailNowSeconds: trailNowSeconds,
        cups: multiCups,
      );
      return;
    }

    final vesselSize = Size(114.0 * s, 114.0 * s);
    final geometry = GlassPainter.buildGeometryCached(
      canvasSize: vesselSize,
      shape: glassShape,
      heightOccupancy: 0.48,
      trayPaddingPx: 11.0 * s,
    );

    if (trailSamples != null) {
      canvas.save();
      canvas.translate(trayPivot.dx, trayPivot.dy);
      DrinkAccentsPainter.paintTrayGhostTrail(
        canvas: canvas,
        samples: trailSamples,
        nowSeconds: trailNowSeconds,
        arcRadiusPx: geometry.trayHalfWidthPx,
      );
      canvas.restore();
    }

    canvas.save();
    canvas.translate(trayPivot.dx, trayPivot.dy);
    canvas.rotate(trayAngleRad);

    if (liquidSpec != null) {
      DrinkAccentsPainter.paintPotionGlow(
        canvas: canvas,
        interiorBounds: geometry.interiorBounds,
        spec: liquidSpec,
        timeSeconds: timeSeconds,
      );
    }

    _glassPainter.paintBackWall(
      canvas,
      geometry,
      isCaution: nearRimRatio >= 0.92,
      tray: tray,
    );

    if (liquidSpec != null &&
        heights != null &&
        foam != null &&
        liquidPainter != null) {
      canvas.save();
      canvas.clipPath(geometry.interiorClipPath);
      liquidPainter.paint(
        canvas: canvas,
        interiorBounds: geometry.interiorBounds,
        heights: heights,
        foam: foam,
        spec: liquidSpec,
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
          if (iceSim != null && iceSim.cubeCount > 0) {
            DrinkAccentsPainter.paintIceCubes(
              canvas: c,
              interiorBounds: geometry.interiorBounds,
              widthMeters: geometry.spec.interiorWidthMeters,
              rimHeightMeters: geometry.spec.rimHeightMeters,
              iceSim: iceSim,
            );
          }
        },
      );
      canvas.restore();

      DrinkAccentsPainter.paintMilkshakeCherry(
        canvas: canvas,
        interiorBounds: geometry.interiorBounds,
        hasCherry: liquidSpec.hasCherry,
        cherryAttached: cherryAttached,
        cherryXNorm: cherryXNorm,
        cherryYFrac: cherryYFrac,
        cherryAngleRad: cherryAngleRad,
      );
    }

    _glassPainter.paintFrontGlass(
      canvas,
      geometry,
      nearRimRatio: nearRimRatio,
      liquidSpec: liquidSpec,
    );

    canvas.restore();

    if (particles != null) {
      canvas.save();
      canvas.translate(trayPivot.dx, trayPivot.dy);
      particles.paintExterior(canvas);
      canvas.restore();
    }
  }

  void _paintMultiCupTrayAndDrinks({
    required Canvas canvas,
    required Offset trayPivot,
    required double trayAngleRad,
    required double s,
    required GlassShape glassShape,
    required LiquidSpec? liquidSpec,
    required double timeSeconds,
    required QualityTier qualityTier,
    required LiquidPainter? liquidPainter,
    required LiquidShaderCache? shaderCache,
    required ParticleSystem? particles,
    required TraySpec tray,
    required List<TrayTrailSample>? trailSamples,
    required double trailNowSeconds,
    required List<TrayCupRenderSnapshot> cups,
  }) {
    final wideHalfWidth = 58.0 * s;
    if (trailSamples != null) {
      canvas.save();
      canvas.translate(trayPivot.dx, trayPivot.dy);
      DrinkAccentsPainter.paintTrayGhostTrail(
        canvas: canvas,
        samples: trailSamples,
        nowSeconds: trailNowSeconds,
        arcRadiusPx: wideHalfWidth,
      );
      canvas.restore();
    }

    final cupSize = Size(72.0 * s, 72.0 * s);
    final cupGeo = GlassPainter.buildGeometryCached(
      canvasSize: cupSize,
      shape: glassShape,
      heightOccupancy: 0.56,
      trayPaddingPx: 6.0 * s,
    );

    var anyCaution = false;
    for (var i = 0; i < cups.length; i++) {
      final c = cups[i];
      if (c.nearRimRatio >= 0.92 || c.remainingFraction < 0.28) {
        anyCaution = true;
        break;
      }
    }

    canvas.save();
    canvas.translate(trayPivot.dx, trayPivot.dy);
    canvas.rotate(trayAngleRad);

    _glassPainter.paintTrayPlatter(
      canvas,
      halfWidthPx: wideHalfWidth,
      bottomHalfWidthPx: wideHalfWidth - 10.0 * s,
      isCaution: anyCaution,
      tray: tray,
    );

    final spanX = 33.0 * s;
    final n = cups.length;
    for (var idx = 0; idx < n; idx++) {
      final cup = cups[idx];
      final norm = n == 1 ? 0.0 : (idx / (n - 1)) * 2.0 - 1.0;
      final offsetX = norm * spanX;
      canvas.save();
      canvas.translate(offsetX, 0.0);

      _glassPainter.paintBackWall(
        canvas,
        cupGeo,
        isCaution: cup.nearRimRatio >= 0.92 || cup.remainingFraction < 0.28,
        tray: tray,
        paintTray: false,
      );

      if (liquidSpec != null && liquidPainter != null) {
        canvas.save();
        canvas.clipPath(cupGeo.interiorClipPath);
        liquidPainter.paint(
          canvas: canvas,
          interiorBounds: cupGeo.interiorBounds,
          heights: cup.heights,
          foam: cup.foam,
          spec: liquidSpec,
          rimHeightMeters: cupGeo.spec.rimHeightMeters,
          sloshEnergy: cup.sloshEnergy,
          timeSeconds: timeSeconds,
          qualityTier: qualityTier,
          shaderCache: shaderCache,
          forceTierA: true,
          paintInteriorBubbles: idx == 1 && particles != null
              ? (c) {
                  particles.paintInterior(
                    canvas: c,
                    interiorBounds: cupGeo.interiorBounds,
                    widthAtYNorm: cupGeo.interiorWidthAtYNorm,
                  );
                }
              : null,
        );
        canvas.restore();
      }

      _glassPainter.paintFrontGlass(
        canvas,
        cupGeo,
        nearRimRatio: cup.nearRimRatio,
        liquidSpec: liquidSpec,
      );

      canvas.restore();
    }

    canvas.restore();

    if (particles != null) {
      canvas.save();
      canvas.translate(trayPivot.dx, trayPivot.dy);
      particles.paintExterior(canvas);
      canvas.restore();
    }
  }
}

/// Standalone [CustomPainter] displaying Baraka centered on a canvas (used in
/// character expression galleries and unit tests).
class WaiterPainter extends CustomPainter {
  /// Creates a standalone Baraka character painter.
  WaiterPainter({
    required this.walk,
    required this.trayAngleRad,
    required this.expression,
    this.skin = WaiterOutfitSkin.classicChai,
    this.glassShape = GlassShape.tumbler,
    this.liquidSpec,
    this.heights,
    this.foam,
    this.sloshEnergy = 0.0,
    this.nearRimRatio = 0.0,
    this.totalSpilled = 0.0,
    this.rimVolume = 1.0,
    this.timeSeconds = 0.0,
    this.qualityTier = QualityTier.high,
    this.liquidPainter,
    this.shaderCache,
    this.particles,
    super.repaint,
  });

  final WalkCycleState walk;
  final double trayAngleRad;
  final WaiterExpression expression;
  final WaiterOutfitSkin skin;
  final GlassShape glassShape;
  final LiquidSpec? liquidSpec;
  final Float64List? heights;
  final Float64List? foam;
  final double sloshEnergy;
  final double nearRimRatio;
  final double totalSpilled;
  final double rimVolume;
  final double timeSeconds;
  final QualityTier qualityTier;
  final LiquidPainter? liquidPainter;
  final LiquidShaderCache? shaderCache;
  final ParticleSystem? particles;

  final WaiterFigureRenderer _renderer = WaiterFigureRenderer();

  @override
  void paint(Canvas canvas, Size size) {
    _renderer.paintWaiter(
      canvas: canvas,
      feetAnchor: Offset(size.width * 0.45, size.height * 0.88),
      figureHeightPx: size.height * 0.62,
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
    );
  }

  @override
  bool shouldRepaint(covariant WaiterPainter oldDelegate) =>
      oldDelegate.walk.walkPhase != walk.walkPhase ||
      oldDelegate.trayAngleRad != trayAngleRad ||
      oldDelegate.expression != expression ||
      oldDelegate.skin.id != skin.id ||
      oldDelegate.glassShape != glassShape ||
      oldDelegate.timeSeconds != timeSeconds;
}
