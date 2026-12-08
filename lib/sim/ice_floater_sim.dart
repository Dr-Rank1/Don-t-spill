/// Lightweight zero-allocation 1D floating ice cube simulation (no external physics engine).
///
/// Tracks `3..5` buoyant ice cubes riding the local [LiquidSim] surface height,
/// sliding along surface & tray gravity gradients, bouncing elastically against
/// glass walls and sibling cubes, and injecting small velocity kicks + clinks.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../core/config.dart';

/// Mutable pooled state for a single floating ice cube in [IceFloaterSim].
class IceCubeState {
  IceCubeState._empty();

  /// Active status for this cube slot (`0..count-1`).
  bool active = false;

  /// Horizontal center position across glass width (meters, in `[halfSize, width - halfSize]`).
  double xMeters = 0.0;

  /// Horizontal velocity along the surface (m/s).
  double vx = 0.0;

  /// Cube side length in meters (`~0.16..0.21 * widthMeters`).
  double sizeMeters = 0.015;

  /// Visual tilt angle tracking local liquid surface tangent (radians).
  double angleRad = 0.0;

  /// Normalized vertical height fraction relative to rim height (updated each step).
  double surfaceYFrac = 0.5;

  /// Vertical bobbing offset in meters from surface turbulence / wall impacts.
  double bobOffsetMeters = 0.0;

  /// Vertical bob velocity in m/s.
  double bobVel = 0.0;

  /// Seconds since this cube last struck a wall (for visual highlight).
  double lastClinkAge = 10.0;
}

/// Pooled event emitted when an ice cube hits a glass wall & kicks the fluid.
class IceClinkEvent {
  IceClinkEvent._empty();

  /// Normalized X location (`0.0` = left wall, `1.0` = right wall).
  double xNorm = 0.0;

  /// Normalized height fraction (`h / rimHeightMeters`).
  double yFrac = 0.5;

  /// Impact speed magnitude (m/s) used for pulse size / audio trigger.
  double intensity = 0.0;
}

/// Deterministic zero-allocation 1D ice-cube floater simulation coupled to [LiquidSim].
class IceFloaterSim {
  /// Creates a fixed-capacity pool supporting up to 6 floating cubes.
  IceFloaterSim({int cubeCount = 0})
    : _cubeCount = cubeCount.clamp(0, maxCubes),
      _cubes = List<IceCubeState>.generate(
        maxCubes,
        (_) => IceCubeState._empty(),
        growable: false,
      ),
      _clinks = List<IceClinkEvent>.generate(
        maxCubes * 2,
        (_) => IceClinkEvent._empty(),
        growable: false,
      );

  static const int maxCubes = 6;

  final List<IceCubeState> _cubes;
  final List<IceClinkEvent> _clinks;

  int _cubeCount;
  int _clinkCountThisStep = 0;
  int _totalClinkCount = 0;

  /// Active number of cubes (`0`, or `3..5` for Iced Drink).
  int get cubeCount => _cubeCount;

  /// Pool of cubes (inspect `[0..cubeCount)`).
  List<IceCubeState> get cubes => _cubes;

  /// Number of wall clink events recorded during the latest [step] call.
  int get clinkCountThisStep => _clinkCountThisStep;

  /// Total cumulative wall clinks recorded since [reset].
  int get totalClinkCount => _totalClinkCount;

  /// Returns latest step clink event at `index` in `[0, clinkCountThisStep)`.
  IceClinkEvent clinkEventAt(int index) => _clinks[index];

  /// Resets cube positions evenly across [widthMeters] at current mean surface height.
  void reset({
    required int cubeCount,
    required double widthMeters,
    required double rimHeightMeters,
    required double initialFillFraction,
  }) {
    _cubeCount = cubeCount.clamp(0, maxCubes);
    _clinkCountThisStep = 0;
    _totalClinkCount = 0;

    if (_cubeCount <= 0) {
      for (var i = 0; i < maxCubes; i++) {
        _cubes[i].active = false;
      }
      return;
    }

    final baseSize = (widthMeters * 0.175).clamp(0.011, 0.022);
    final margin = baseSize * 0.65;
    final usableSpan = math.max(0.01, widthMeters - margin * 2.0);
    final step = usableSpan / _cubeCount;

    for (var i = 0; i < maxCubes; i++) {
      final c = _cubes[i];
      if (i >= _cubeCount) {
        c.active = false;
        continue;
      }
      final sizeJitter = 0.90 + ((i * 37) % 5) * 0.05;
      c
        ..active = true
        ..sizeMeters = baseSize * sizeJitter
        ..xMeters = margin + (i + 0.5) * step
        ..vx = 0.0
        ..angleRad = 0.0
        ..surfaceYFrac = initialFillFraction.clamp(0.05, 0.96)
        ..bobOffsetMeters = 0.0
        ..bobVel = 0.0
        ..lastClinkAge = 10.0;
    }
  }

  /// Advances 1D floaters, handles wall + neighbor bounces, and injects
  /// small velocity kicks into [velocities] on wall impact.
  void step({
    required double dt,
    required Float64List heights,
    required Float64List velocities,
    required double widthMeters,
    required double rimHeightMeters,
    required double dx,
    required double gx,
    required double absGy,
  }) {
    _clinkCountThisStep = 0;
    if (_cubeCount <= 0 || dt <= 0.0 || !dt.isFinite) {
      return;
    }

    final n = heights.length;
    if (n < 2 || widthMeters <= 0.0 || rimHeightMeters <= 0.0) {
      return;
    }

    const substeps = 2;
    final dtSub = dt / substeps;
    const cubeWaterDrag = 3.2;
    const wallRestitution = 0.68;

    for (var s = 0; s < substeps; s++) {
      // 1. Update each active cube along local surface slope.
      for (var i = 0; i < _cubeCount; i++) {
        final cube = _cubes[i];
        if (!cube.active) {
          continue;
        }
        cube.lastClinkAge += dtSub;

        final u = (cube.xMeters / widthMeters).clamp(0.0, 1.0);
        final fCol = (u * (n - 1)).clamp(0.0, (n - 1).toDouble());
        final i0 = fCol.floor().clamp(0, n - 2);
        final frac = fCol - i0;
        final hLeft = heights[i0];
        final hRight = heights[i0 + 1];
        final localH = hLeft + (hRight - hLeft) * frac;
        final slope = (hRight - hLeft) / dx;

        // If vessel is nearly dry at cube location, sit softly near floor.
        final wetScale = localH > cube.sizeMeters * 0.3 ? 1.0 : 0.25;
        final driveAx = (gx - absGy * slope) * 0.72 * wetScale;

        // Couple slightly with local liquid horizontal velocity u[i0 + 1].
        final fluidU = velocities[i0 + 1];
        cube.vx += (driveAx + (fluidU - cube.vx) * cubeWaterDrag) * dtSub;
        cube.vx = cube.vx.clamp(-1.4, 1.4);
        cube.xMeters += cube.vx * dtSub;

        // Smooth surface tilt tracking + bobbing spring.
        final targetAngle = math.atan(slope).clamp(-0.55, 0.55);
        cube.angleRad += (targetAngle - cube.angleRad) * math.min(1.0, 12.0 * dtSub);
        cube.bobVel += (-48.0 * cube.bobOffsetMeters - 6.0 * cube.bobVel) * dtSub;
        cube.bobOffsetMeters += cube.bobVel * dtSub;
        cube.surfaceYFrac = ((localH + cube.bobOffsetMeters) / rimHeightMeters)
            .clamp(0.0, 0.98);

        // Glass wall bounce + energy kick + clink emission.
        final halfW = cube.sizeMeters * 0.5;
        final minX = halfW + 0.001;
        final maxX = widthMeters - halfW - 0.001;

        if (cube.xMeters < minX) {
          cube.xMeters = minX;
          final impactSpeed = cube.vx.abs();
          cube.vx = impactSpeed * wallRestitution;
          if (impactSpeed > 0.04) {
            _emitWallClink(
              cube: cube,
              xNorm: 0.03,
              impactSpeed: impactSpeed,
              velocities: velocities,
              isLeftWall: true,
            );
          }
        } else if (cube.xMeters > maxX) {
          cube.xMeters = maxX;
          final impactSpeed = cube.vx.abs();
          cube.vx = -impactSpeed * wallRestitution;
          if (impactSpeed > 0.04) {
            _emitWallClink(
              cube: cube,
              xNorm: 0.97,
              impactSpeed: impactSpeed,
              velocities: velocities,
              isLeftWall: false,
            );
          }
        }
      }

      // 2. Simple 1D cube-to-cube elastic separation (`O(cubeCount^2)` for <= 5 cubes).
      for (var i = 0; i < _cubeCount; i++) {
        final a = _cubes[i];
        if (!a.active) continue;
        for (var j = i + 1; j < _cubeCount; j++) {
          final b = _cubes[j];
          if (!b.active) continue;
          final minDist = (a.sizeMeters + b.sizeMeters) * 0.46;
          final delta = b.xMeters - a.xMeters;
          final dist = delta.abs();
          if (dist < minDist) {
            final dir = delta >= 0.0 ? 1.0 : -1.0;
            final overlap = (minDist - dist) * 0.5;
            a.xMeters -= dir * overlap;
            b.xMeters += dir * overlap;

            final relV = (a.vx - b.vx) * dir;
            if (relV > 0.0) {
              final impulse = relV * 0.80;
              a.vx -= dir * impulse;
              b.vx += dir * impulse;
              a.bobVel += relV * 0.06;
              b.bobVel -= relV * 0.06;
            }
          }
        }
      }
    }
  }

  void _emitWallClink({
    required IceCubeState cube,
    required double xNorm,
    required double impactSpeed,
    required Float64List velocities,
    required bool isLeftWall,
  }) {
    cube.lastClinkAge = 0.0;
    cube.bobVel += impactSpeed * 0.08;
    _totalClinkCount++;

    // Inject small horizontal impulse into adjacent interior liquid faces.
    final kick = (impactSpeed * DrinkVarietyConfig.iceWallKickVelocity * 6.0)
        .clamp(0.015, 0.09);
    if (velocities.length >= 4) {
      if (isLeftWall) {
        velocities[1] += kick;
        velocities[2] += kick * 0.5;
      } else {
        final last = velocities.length - 1;
        velocities[last - 1] -= kick;
        velocities[last - 2] -= kick * 0.5;
      }
    }

    if (_clinkCountThisStep < _clinks.length) {
      _clinks[_clinkCountThisStep++]
        ..xNorm = xNorm
        ..yFrac = cube.surfaceYFrac
        ..intensity = (impactSpeed * 2.5).clamp(0.2, 1.0);
    }
  }
}
