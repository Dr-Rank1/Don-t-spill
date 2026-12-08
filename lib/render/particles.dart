import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../sim/liquid_sim.dart';
import '../sim/liquid_spec.dart';
import '../ui/theme.dart';

/// Kind of pooled visual particle managed by [ParticleSystem].
enum ParticleKind {
  /// Ballistic spilled liquid droplet (bounces once on floor, then splats).
  droplet,

  /// Flattened floor decal left after a droplet lands.
  floorSplat,

  /// Rising hot-drink steam puff (when [LiquidSpec.steam] > 0).
  steamWisp,

  /// Rising carbonation bubble clipped inside the liquid body.
  fizzBubble,

  /// Fluffy foam blob tossed off the rim during foam-over.
  foamBlob,

  /// Suspended drifting fruit pulp fleck clipped inside Mango Juice.
  pulpSpeck,

  /// Bioluminescent sparkle diamond clipped/glowing for Glowing Potion.
  sparkle,
}

/// Pre-allocated mutable particle slot inside [ParticleSystem].
class Particle {
  Particle._empty();

  bool active = false;
  ParticleKind kind = ParticleKind.droplet;

  /// World-space coordinates (or normalized interior UV for [fizzBubble]).
  double x = 0.0;
  double y = 0.0;
  double vx = 0.0;
  double vy = 0.0;
  double radius = 3.0;
  double age = 0.0;
  double maxAge = 1.0;
  int bouncesRemaining = 0;
  int colorArgb = 0xFFFFFFFF;
  double phase = 0.0;

  /// Normalized remaining lifetime in `[0, 1]`.
  double get lifeRatio =>
      maxAge <= 0.0 ? 0.0 : (1.0 - (age / maxAge)).clamp(0.0, 1.0);
}

/// Object-pooled particle engine strictly capped at 80 live particles.
///
/// Handles spill droplets (with 1 floor bounce + fading floor splat decals),
/// steam wisps, clipped fizz bubbles, foam-over blobs, and edge drips when
/// liquid exceeds 90% of the glass rim.
class ParticleSystem {
  /// Creates a fixed-capacity pooled particle system.
  ParticleSystem({
    QualityTier qualityTier = QualityTier.high,
    int seed = 77,
  }) : _tier = qualityTier,
       _rng = math.Random(seed),
       _pool = List<Particle>.generate(
         RenderQualityConfig.maxParticlesHigh,
         (_) => Particle._empty(),
         growable: false,
       );

  final List<Particle> _pool;
  final math.Random _rng;
  QualityTier _tier;
  int _liveCount = 0;
  double _steamAccumulator = 0.0;
  double _bubbleAccumulator = 0.0;
  double _dripAccumulator = 0.0;
  double _pulpAccumulator = 0.0;
  double _sparkleAccumulator = 0.0;

  /// Active quality tier governing particle cap and decorative spawn rates.
  QualityTier get qualityTier => _tier;
  set qualityTier(QualityTier tier) {
    _tier = tier;
    final cap = activeCap;
    if (_liveCount > cap) {
      _trimToCap(cap);
    }
  }

  /// Maximum simultaneous live particles permitted for [qualityTier].
  int get activeCap => RenderQualityConfig.maxParticlesForTier(_tier);

  /// Current number of active particles in the pool.
  int get liveCount => _liveCount;

  /// Direct access to pre-allocated pool (inspect active flag).
  List<Particle> get pool => _pool;

  /// Clears all active particles and spawn accumulators.
  void clear() {
    for (var i = 0; i < _pool.length; i++) {
      _pool[i].active = false;
    }
    _liveCount = 0;
    _steamAccumulator = 0.0;
    _bubbleAccumulator = 0.0;
    _dripAccumulator = 0.0;
    _pulpAccumulator = 0.0;
    _sparkleAccumulator = 0.0;
  }

  /// Spawns spill droplets/foam blobs from [sim] and advances all particles.
  ///
  /// Coordinate space for exterior particles is logical canvas pixels relative
  /// to the glass tray pivot `(0, 0)`, with `+y` down and [floorY] below tray.
  void step({
    required double dt,
    required LiquidSim sim,
    required LiquidSpec spec,
    required double trayAngle,
    required double glassWidthPx,
    required double rimHeightPx,
    required double floorY,
  }) {
    if (dt <= 0.0 || !dt.isFinite) {
      return;
    }

    final cosR = math.cos(trayAngle);
    final sinR = math.sin(trayAngle);

    // 1. Spawn ballistic spill droplets / foam blobs from pooled SpillEvents.
    final spillCount = sim.spillEventCount;
    for (var i = 0; i < spillCount; i++) {
      final ev = sim.spillEventAt(i);
      final localX = (ev.x - 0.5) * glassWidthPx;
      final localY = -rimHeightPx;
      // Rotate glass-local coordinates into world canvas coordinates (+y down).
      final worldX = localX * cosR - localY * sinR;
      final worldY = localX * sinR + localY * cosR;
      final dirX = ev.side == SpillSide.left ? -1.0 : 1.0;

      final speedPx = (40.0 + ev.velocity * 220.0).clamp(40.0, 260.0);
      _spawn(
        kind: ParticleKind.droplet,
        x: worldX,
        y: worldY,
        vx: dirX * speedPx * (0.45 + _rng.nextDouble() * 0.45),
        vy: -speedPx * (0.15 + _rng.nextDouble() * 0.35),
        radius: (2.8 + ev.volume * 14000.0).clamp(2.8, 6.2),
        maxAge: 1.6,
        bounces: 1,
        colorArgb: spec.colorStops.first,
        prioritize: true,
      );

      if (spec.foamGain > 0.4 && _tier != QualityTier.low) {
        final colIdx = (ev.x * sim.columns).floor().clamp(0, sim.columns - 1);
        if (sim.foam[colIdx] > 0.002) {
          _spawn(
            kind: ParticleKind.foamBlob,
            x: worldX + dirX * 3.0,
            y: worldY - 2.0,
            vx: dirX * speedPx * 0.35,
            vy: -speedPx * 0.25,
            radius: 4.0 + _rng.nextDouble() * 3.0,
            maxAge: 0.9,
            bounces: 0,
            colorArgb: AppColors.cardWhite.toARGB32(),
            prioritize: true,
          );
        }
      }
    }

    // 2. Edge drips while liquid is above 90% of the rim.
    if (sim.nearRimRatio > RenderQualityConfig.edgeDripThresholdRatio) {
      _dripAccumulator += dt * (sim.nearRimRatio - 0.85) * 28.0;
      while (_dripAccumulator >= 1.0) {
        _dripAccumulator -= 1.0;
        final leftHigher = sim.heights[0] >= sim.heights[sim.columns - 1];
        final sideSign = leftHigher ? -1.0 : 1.0;
        final localX = sideSign * (glassWidthPx * 0.52);
        final localY = -rimHeightPx * 0.94;
        _spawn(
          kind: ParticleKind.droplet,
          x: localX * cosR - localY * sinR,
          y: localX * sinR + localY * cosR,
          vx: sideSign * (14.0 + _rng.nextDouble() * 18.0),
          vy: 10.0,
          radius: 3.0,
          maxAge: 1.4,
          bounces: 1,
          colorArgb: spec.colorStops.first,
          prioritize: true,
        );
      }
    } else {
      _dripAccumulator = 0.0;
    }

    // 3. Decorative steam wisps & interior fizz bubbles (skipped on low tier).
    if (_tier != QualityTier.low) {
      final rateScale = _tier == QualityTier.medium ? 0.5 : 1.0;
      if (spec.steam > 0.05 && sim.remainingFraction > 0.05) {
        _steamAccumulator += dt * spec.steam * 6.5 * rateScale;
        while (_steamAccumulator >= 1.0) {
          _steamAccumulator -= 1.0;
          final localX = (_rng.nextDouble() - 0.5) * glassWidthPx * 0.65;
          final localY = -rimHeightPx * (sim.remainingFraction * 0.85 + 0.05);
          _spawn(
            kind: ParticleKind.steamWisp,
            x: localX * cosR - localY * sinR,
            y: localX * sinR + localY * cosR - 6.0,
            vx: (_rng.nextDouble() - 0.5) * 14.0,
            vy: -26.0 - _rng.nextDouble() * 18.0,
            radius: 5.5 + _rng.nextDouble() * 4.5,
            maxAge: 1.15,
            bounces: 0,
            colorArgb: AppColors.cardWhite.toARGB32(),
            prioritize: false,
          );
        }
      }

      if (spec.fizz > 0.05 && sim.remainingFraction > 0.08) {
        _bubbleAccumulator +=
            dt * (spec.fizz * 18.0 + sim.sloshEnergy * 10.0) * rateScale;
        while (_bubbleAccumulator >= 1.0) {
          _bubbleAccumulator -= 1.0;
          final uX = 0.1 + _rng.nextDouble() * 0.8;
          final col = (uX * sim.columns).floor().clamp(0, sim.columns - 1);
          final hFrac = (sim.heights[col] / sim.rimHeightMeters).clamp(0.0, 1.0);
          if (hFrac > 0.08) {
            _spawn(
              kind: ParticleKind.fizzBubble,
              x: uX, // normalized X across glass [0..1]
              y: _rng.nextDouble() * hFrac * 0.65, // normalized height [0..1]
              vx: (_rng.nextDouble() - 0.5) * 0.08,
              vy: 0.45 + _rng.nextDouble() * 0.45, // rises toward surface
              radius: 1.8 + _rng.nextDouble() * 2.2,
              maxAge: 1.2,
              bounces: 0,
              colorArgb: 0xFFFFF7E6,
              prioritize: false,
            );
          }
        }
      }

      if (spec.hasPulp && sim.remainingFraction > 0.08) {
        _pulpAccumulator += dt * (8.5 + sim.sloshEnergy * 6.0) * rateScale;
        while (_pulpAccumulator >= 1.0) {
          _pulpAccumulator -= 1.0;
          final uX = 0.10 + _rng.nextDouble() * 0.80;
          final col = (uX * sim.columns).floor().clamp(0, sim.columns - 1);
          final hFrac = (sim.heights[col] / sim.rimHeightMeters).clamp(0.0, 1.0);
          if (hFrac > 0.08) {
            _spawn(
              kind: ParticleKind.pulpSpeck,
              x: uX,
              y: (0.08 + _rng.nextDouble() * 0.78) * hFrac,
              vx: (_rng.nextDouble() - 0.5) * 0.22,
              vy: (_rng.nextDouble() - 0.5) * 0.14,
              radius: 1.8 + _rng.nextDouble() * 1.8,
              maxAge: 1.8,
              bounces: 0,
              colorArgb: 0xFFFF7A00,
              prioritize: false,
            );
          }
        }
      }

      if (spec.glowIntensity > 0.05 && sim.remainingFraction > 0.08) {
        _sparkleAccumulator +=
            dt * (12.0 * spec.glowIntensity + sim.sloshEnergy * 8.0) * rateScale;
        while (_sparkleAccumulator >= 1.0) {
          _sparkleAccumulator -= 1.0;
          final uX = 0.12 + _rng.nextDouble() * 0.76;
          final col = (uX * sim.columns).floor().clamp(0, sim.columns - 1);
          final hFrac = (sim.heights[col] / sim.rimHeightMeters).clamp(0.0, 1.0);
          if (hFrac > 0.08) {
            _spawn(
              kind: ParticleKind.sparkle,
              x: uX,
              y: _rng.nextDouble() * hFrac * 0.88,
              vx: (_rng.nextDouble() - 0.5) * 0.10,
              vy: 0.24 + _rng.nextDouble() * 0.26,
              radius: 2.2 + _rng.nextDouble() * 2.2,
              maxAge: 0.95,
              bounces: 0,
              colorArgb: 0xFFE5FFFF,
              prioritize: false,
            );
          }
        }
      }
    }

    // 4. Advance all active particles in-place.
    const gravityPx = 540.0;
    var activeCounter = 0;
    for (var i = 0; i < _pool.length; i++) {
      final p = _pool[i];
      if (!p.active) {
        continue;
      }

      p.age += dt;
      if (p.age >= p.maxAge) {
        p.active = false;
        continue;
      }

      switch (p.kind) {
        case ParticleKind.droplet:
          p.vy += gravityPx * dt;
          p.x += p.vx * dt;
          p.y += p.vy * dt;
          if (p.y >= floorY) {
            p.y = floorY;
            if (p.bouncesRemaining > 0 && p.vy.abs() > 45.0) {
              p.vy = -p.vy * 0.34;
              p.vx *= 0.62;
              p.bouncesRemaining = 0;
            } else {
              // Convert in-place into fading floor splat decal.
              p.kind = ParticleKind.floorSplat;
              p.vx = 0.0;
              p.vy = 0.0;
              p.age = 0.0;
              p.maxAge = 1.6;
              p.radius = p.radius * 1.65;
            }
          }
          break;

        case ParticleKind.floorSplat:
          // Gentle horizontal spread right after impact.
          p.radius += dt * 1.4;
          break;

        case ParticleKind.steamWisp:
          p.x += (p.vx + math.sin(p.age * 5.0 + p.phase) * 10.0) * dt;
          p.y += p.vy * dt;
          p.radius += dt * 4.5;
          break;

        case ParticleKind.fizzBubble:
          p.x = (p.x + (p.vx + math.sin(p.age * 9.0 + p.phase) * 0.06) * dt)
              .clamp(0.05, 0.95);
          p.y += p.vy * dt;
          final col = (p.x * sim.columns).floor().clamp(0, sim.columns - 1);
          final surfaceNorm = sim.heights[col] / sim.rimHeightMeters;
          if (p.y >= surfaceNorm) {
            p.active = false;
            continue;
          }
          break;

        case ParticleKind.foamBlob:
          p.vy += gravityPx * 0.72 * dt;
          p.x += p.vx * dt;
          p.y += p.vy * dt;
          if (p.y >= floorY) {
            p.y = floorY;
            p.active = false;
            continue;
          }
          break;

        case ParticleKind.pulpSpeck:
          final colIdx = (p.x * sim.columns).floor().clamp(0, sim.columns - 1);
          final sloshPush = sim.velocities[colIdx] * 0.85;
          p.x = (p.x + (p.vx + sloshPush) * dt).clamp(0.06, 0.94);
          p.y = (p.y + (p.vy + math.sin(p.age * 3.8 + p.phase) * 0.08) * dt)
              .clamp(0.04, 0.92);
          final surfaceNorm = (sim.heights[colIdx] / sim.rimHeightMeters) * 0.92;
          if (p.y > surfaceNorm) {
            p.y = surfaceNorm;
            p.vy = -p.vy.abs() * 0.5;
          }
          break;

        case ParticleKind.sparkle:
          p.x = (p.x + (p.vx + math.cos(p.age * 6.0 + p.phase) * 0.05) * dt)
              .clamp(0.06, 0.94);
          p.y += p.vy * dt;
          final colIdx = (p.x * sim.columns).floor().clamp(0, sim.columns - 1);
          final surfaceNorm = sim.heights[colIdx] / sim.rimHeightMeters;
          if (p.y >= surfaceNorm + 0.02) {
            p.active = false;
            continue;
          }
          break;
      }

      if (p.active) {
        activeCounter++;
      }
    }
    _liveCount = activeCounter;
  }

  /// Paints clipped interior fizz bubbles inside the glass liquid body.
  void paintInterior({
    required Canvas canvas,
    required Rect interiorBounds,
    required double Function(double normalizedY) widthAtYNorm,
  }) {
    final bubbleFill = Paint()..style = PaintingStyle.fill;
    final bubbleStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (var i = 0; i < _pool.length; i++) {
      final p = _pool[i];
      if (!p.active) {
        continue;
      }
      if (p.kind != ParticleKind.fizzBubble &&
          p.kind != ParticleKind.pulpSpeck &&
          p.kind != ParticleKind.sparkle) {
        continue;
      }
      final yNorm = p.y.clamp(0.0, 1.0);
      final wAtY = widthAtYNorm(yNorm);
      final cx = interiorBounds.center.dx + (p.x - 0.5) * wAtY;
      final cy = interiorBounds.bottom - yNorm * interiorBounds.height;
      final alpha = (0.35 + 0.50 * p.lifeRatio).clamp(0.0, 0.85);

      if (p.kind == ParticleKind.pulpSpeck) {
        bubbleFill.color = Color(p.colorArgb).withValues(alpha: alpha * 0.90);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(cx, cy),
            width: p.radius * 2.1,
            height: p.radius * 1.05,
          ),
          bubbleFill,
        );
      } else if (p.kind == ParticleKind.sparkle) {
        final twinkle = (0.45 + 0.55 * math.sin(p.age * 16.0 + p.phase)).clamp(
          0.0,
          1.0,
        );
        final r = p.radius * (0.6 + 0.65 * twinkle);
        bubbleFill.color = Color(p.colorArgb).withValues(alpha: alpha * twinkle);
        canvas.drawCircle(Offset(cx, cy), r * 0.55, bubbleFill);
        bubbleStroke.color = const Color(0xFF52F7E2).withValues(alpha: alpha * twinkle);
        canvas.drawLine(Offset(cx - r, cy), Offset(cx + r, cy), bubbleStroke);
        canvas.drawLine(Offset(cx, cy - r), Offset(cx, cy + r), bubbleStroke);
      } else {
        bubbleFill.color = Color(p.colorArgb).withValues(alpha: alpha);
        bubbleStroke.color = AppColors.cardWhite.withValues(alpha: alpha);
        canvas.drawCircle(Offset(cx, cy), p.radius, bubbleFill);
        canvas.drawCircle(Offset(cx, cy), p.radius, bubbleStroke);
      }
    }
  }

  /// Paints exterior particles (droplets, floor splats, steam wisps, foam blobs).
  void paintExterior(Canvas canvas) {
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;

    for (var i = 0; i < _pool.length; i++) {
      final p = _pool[i];
      if (!p.active ||
          p.kind == ParticleKind.fizzBubble ||
          p.kind == ParticleKind.pulpSpeck ||
          p.kind == ParticleKind.sparkle) {
        continue;
      }
      final life = p.lifeRatio;
      final baseColor = Color(p.colorArgb);

      switch (p.kind) {
        case ParticleKind.droplet:
          fillPaint.color = baseColor.withValues(alpha: 0.92);
          strokePaint.color = AppColors.ink.withValues(alpha: 0.85);
          canvas.drawCircle(Offset(p.x, p.y), p.radius, fillPaint);
          canvas.drawCircle(Offset(p.x, p.y), p.radius, strokePaint);
          break;

        case ParticleKind.floorSplat:
          final alpha = (life * 0.78).clamp(0.0, 0.78);
          fillPaint.color = baseColor.withValues(alpha: alpha);
          strokePaint.color = AppColors.ink.withValues(alpha: alpha * 0.8);
          final oval = Rect.fromCenter(
            center: Offset(p.x, p.y),
            width: p.radius * 2.5,
            height: p.radius * 0.72,
          );
          canvas.drawOval(oval, fillPaint);
          canvas.drawOval(oval, strokePaint);
          break;

        case ParticleKind.steamWisp:
          final alpha = (math.sin(life * math.pi) * 0.36).clamp(0.0, 0.36);
          fillPaint.color = baseColor.withValues(alpha: alpha);
          canvas.drawCircle(Offset(p.x, p.y), p.radius, fillPaint);
          break;

        case ParticleKind.foamBlob:
          final alpha = (life * 0.92).clamp(0.0, 0.92);
          fillPaint.color = baseColor.withValues(alpha: alpha);
          strokePaint.color = AppColors.ink.withValues(alpha: alpha * 0.75);
          canvas.drawCircle(Offset(p.x, p.y), p.radius, fillPaint);
          canvas.drawCircle(Offset(p.x, p.y), p.radius, strokePaint);
          break;

        case ParticleKind.fizzBubble:
        case ParticleKind.pulpSpeck:
        case ParticleKind.sparkle:
          break;
      }
    }
  }

  void _spawn({
    required ParticleKind kind,
    required double x,
    required double y,
    required double vx,
    required double vy,
    required double radius,
    required double maxAge,
    required int bounces,
    required int colorArgb,
    required bool prioritize,
  }) {
    final cap = activeCap;
    if (cap <= 0) {
      return;
    }

    Particle? target;
    if (_liveCount < cap) {
      for (var i = 0; i < _pool.length; i++) {
        if (!_pool[i].active) {
          target = _pool[i];
          break;
        }
      }
    } else if (prioritize) {
      // Recycle a decorative particle when critical spill droplets arrive.
      for (var i = 0; i < _pool.length; i++) {
        final candidate = _pool[i];
        if (candidate.active &&
            (candidate.kind == ParticleKind.fizzBubble ||
                candidate.kind == ParticleKind.steamWisp)) {
          target = candidate;
          _liveCount--;
          break;
        }
      }
    }

    if (target == null) {
      return;
    }

    target
      ..active = true
      ..kind = kind
      ..x = x
      ..y = y
      ..vx = vx
      ..vy = vy
      ..radius = radius
      ..age = 0.0
      ..maxAge = maxAge
      ..bouncesRemaining = bounces
      ..colorArgb = colorArgb
      ..phase = _rng.nextDouble() * math.pi * 2.0;
    _liveCount++;
  }

  void _trimToCap(int cap) {
    for (var i = _pool.length - 1; i >= 0 && _liveCount > cap; i--) {
      if (_pool[i].active) {
        _pool[i].active = false;
        _liveCount--;
      }
    }
  }
}

/// Draws the growing spilled puddle on the floor underneath the tray/character.
abstract final class PuddlePainter {
  /// Paints a puddle scaled by [totalSpilled] relative to [rimVolume].
  static void paint({
    required Canvas canvas,
    required Offset floorCenter,
    required double totalSpilled,
    required double rimVolume,
    required LiquidSpec spec,
  }) {
    if (totalSpilled <= 1e-7 || rimVolume <= 0.0) {
      return;
    }
    final spillFraction = (totalSpilled / rimVolume).clamp(0.0, 1.0);
    final width =
        RenderQualityConfig.minPuddleWidthPx +
        (RenderQualityConfig.maxPuddleWidthPx -
                RenderQualityConfig.minPuddleWidthPx) *
            math.sqrt(spillFraction);
    final height = (width * 0.19).clamp(6.0, 26.0);

    final puddleRect = Rect.fromCenter(
      center: floorCenter,
      width: width,
      height: height,
    );

    final fillPaint = Paint()
      ..color = Color(spec.colorStops[1]).withValues(alpha: 0.78)
      ..style = PaintingStyle.fill;
    final highlightPaint = Paint()
      ..color = Color(spec.colorStops.first).withValues(alpha: 0.55)
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4;

    canvas.drawOval(puddleRect, fillPaint);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(floorCenter.dx - width * 0.14, floorCenter.dy - height * 0.14),
        width: width * 0.42,
        height: height * 0.34,
      ),
      highlightPaint,
    );
    canvas.drawOval(puddleRect, strokePaint);
  }
}
