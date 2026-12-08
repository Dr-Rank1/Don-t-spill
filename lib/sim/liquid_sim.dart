/// Pure-Dart 1D shallow-water liquid simulation across the glass interior.
///
/// Zero Flutter imports and zero heap allocations inside [LiquidSim.step].
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../core/config.dart';
import 'glass_shape.dart';
import 'ice_floater_sim.dart';
import 'liquid_spec.dart';

/// Which side of the glass rim a spill exited from.
enum SpillSide { left, right }

/// Pooled spill event emitted when liquid or foam-over crosses the glass rim.
class SpillEvent {
  SpillEvent._empty()
    : x = 0.0,
      side = SpillSide.left,
      volume = 0.0,
      velocity = 0.0;

  /// Normalized horizontal coordinate in `[0, 1]` across glass interior width.
  double x;

  /// Which rim side the spill exited toward.
  SpillSide side;

  /// Volume per unit depth lost in this event (`height * dx`).
  double volume;

  /// Outward speed magnitude (m/s) for droplet particle spawning.
  double velocity;

  void _set({
    required double x,
    required SpillSide side,
    required double volume,
    required double velocity,
  }) {
    this.x = x;
    this.side = side;
    this.volume = volume;
    this.velocity = velocity;
  }
}

/// Deterministic 1D staggered-grid shallow-water simulation with foam, spill,
/// floating 1D ice cubes, Milkshake cherry mechanics, and lid spill blocking.
class LiquidSim {
  /// Creates a shallow-water liquid simulation for [spec].
  LiquidSim({
    LiquidSpec spec = LiquidSpec.water,
    int columns = LiquidSimConfig.defaultColumns,
    double widthMeters = LiquidSimConfig.defaultWidthMeters,
    double rimHeightMeters = LiquidSimConfig.defaultRimHeightMeters,
    double initialFillFraction = LiquidSimConfig.defaultInitialFillFraction,
    double? density,
    double? damping,
    double? viscosity,
    double? foamGain,
    double? foamDecay,
    double? fizz,
    double? initialFoamFraction,
    double spillBlockFraction = 0.0,
    int? iceCubeCount,
  }) : assert(
         columns >= LiquidSimConfig.minColumns &&
             columns <= LiquidSimConfig.maxColumns,
         'columns must be between ${LiquidSimConfig.minColumns} and '
         '${LiquidSimConfig.maxColumns}',
       ),
       assert(widthMeters > 0.0, 'widthMeters must be positive'),
       assert(rimHeightMeters > 0.0, 'rimHeightMeters must be positive'),
       assert(
         initialFillFraction >= 0.0 && initialFillFraction <= 1.0,
         'initialFillFraction must be in [0, 1]',
       ),
       _spec = spec,
       columns = columns,
       widthMeters = widthMeters,
       rimHeightMeters = rimHeightMeters,
       initialFillFraction = initialFillFraction,
       dx = widthMeters / columns,
       rimVolume = widthMeters * rimHeightMeters,
       initialVolume = widthMeters * rimHeightMeters * initialFillFraction,
       _density = math.max(0.1, density ?? spec.density),
       _damping = damping ?? spec.damping,
       _viscosity = viscosity ?? spec.viscosity,
       _foamGain = foamGain ?? spec.foamGain,
       _foamDecay = foamDecay ?? spec.foamDecay,
       _fizz = fizz ?? spec.fizz,
       _initialFoamFraction = (initialFoamFraction ?? spec.initialFoamFraction)
           .clamp(0.0, 0.35),
       _spillBlockFraction = spillBlockFraction.clamp(0.0, 0.90),
       _iceCubeCount = (iceCubeCount ?? spec.iceCubeCount).clamp(
         0,
         IceFloaterSim.maxCubes,
       ),
       _h = Float64List(columns),
       _u = Float64List(columns + 1),
       _uNext = Float64List(columns + 1),
       _uPrev = Float64List(columns + 1),
       _flux = Float64List(columns + 1),
       _foam = Float64List(columns),
       _foamNext = Float64List(columns),
       _iceSim = IceFloaterSim(
         cubeCount: (iceCubeCount ?? spec.iceCubeCount).clamp(
           0,
           IceFloaterSim.maxCubes,
         ),
       ),
       _spillSlots = List<SpillEvent>.generate(
         math.max(LiquidSimConfig.maxSpillEventsPerStep, columns),
         (_) => SpillEvent._empty(),
         growable: false,
       ) {
    reset();
  }

  /// Active liquid preset metadata.
  final LiquidSpec _spec;

  /// Number of fluid columns (`12..48`, default `24`).
  final int columns;

  /// Glass interior width `L` in meters.
  final double widthMeters;

  /// Glass interior wall height in meters.
  final double rimHeightMeters;

  /// Initial liquid fill fraction of [rimVolume].
  final double initialFillFraction;

  /// Spatial step `L / columns` in meters.
  final double dx;

  /// Total interior capacity `widthMeters * rimHeightMeters`.
  final double rimVolume;

  /// Starting liquid volume `rimVolume * initialFillFraction`.
  final double initialVolume;

  final Float64List _h;
  final Float64List _u;
  final Float64List _uNext;
  final Float64List _uPrev;
  final Float64List _flux;
  final Float64List _foam;
  final Float64List _foamNext;
  final IceFloaterSim _iceSim;
  final List<SpillEvent> _spillSlots;

  final double _density;
  double _damping;
  double _viscosity;
  double _foamGain;
  double _foamDecay;
  double _fizz;
  final double _initialFoamFraction;
  double _spillBlockFraction;
  final int _iceCubeCount;
  double _foamSuppressionMultiplier = 1.0;

  double _totalSpilled = 0.0;
  double _totalSipped = 0.0;
  double _sloshEnergy = 0.0;
  double _nearRimRatio = 0.0;
  double _liquidVolume = 0.0;
  double _meanHeight = 0.0;
  double _prevGy =
      -LiquidSimConfig.earthGravity * LiquidSimConfig.defaultGScale;
  bool _hasPrevGy = false;
  int _spillEventCount = 0;

  // Milkshake cherry state (zero allocations).
  bool _cherryAttached = false;
  bool _cherryDroppedThisStep = false;
  double _cherryXNorm = 0.5;
  double _cherryVx = 0.0;
  double _cherryYFrac = 0.85;
  double _cherryAngleRad = 0.0;
  SpillSide _cherryDropSide = SpillSide.right;
  double _cherryPenaltyFraction = 0.0;

  /// Creates a shallow-water simulation with dimensions derived from [shape].
  factory LiquidSim.fromShape({
    required GlassShape shape,
    LiquidSpec spec = LiquidSpec.water,
    QualityTier qualityTier = QualityTier.high,
    int? columns,
    double initialFillFraction = LiquidSimConfig.defaultInitialFillFraction,
    double? density,
    double? damping,
    double? viscosity,
    double? foamGain,
    double? foamDecay,
    double? fizz,
    double? initialFoamFraction,
    double? spillBlockFraction,
    int? iceCubeCount,
  }) {
    final shapeSpec = GlassShapeSpec.forShape(shape);
    return LiquidSim(
      spec: spec,
      columns: columns ?? RenderQualityConfig.columnsForTier(qualityTier),
      widthMeters: shapeSpec.interiorWidthMeters,
      rimHeightMeters: shapeSpec.rimHeightMeters,
      initialFillFraction: initialFillFraction,
      density: density,
      damping: damping,
      viscosity: viscosity,
      foamGain: foamGain,
      foamDecay: foamDecay,
      fizz: fizz,
      initialFoamFraction: initialFoamFraction,
      spillBlockFraction: spillBlockFraction ?? shapeSpec.spillBlockFraction,
      iceCubeCount: iceCubeCount,
    );
  }

  /// Active [LiquidSpec].
  LiquidSpec get spec => _spec;

  /// Read-only view of column heights in meters (`length == columns`).
  Float64List get heights => _h;

  /// Read-only view of face velocities in m/s (`length == columns + 1`).
  Float64List get velocities => _u;

  /// Read-only view of per-column foam thickness in meters (`length == columns`).
  Float64List get foam => _foam;

  /// Embedded zero-allocation 1D floating ice cube simulation.
  IceFloaterSim get iceSim => _iceSim;

  /// Cumulative spilled liquid volume (monotonically non-decreasing).
  double get totalSpilled => _totalSpilled;

  /// Cumulative liquid volume removed via sneaky sips.
  double get totalSipped => _totalSipped;

  /// Current liquid volume inside the glass.
  double get liquidVolume => _liquidVolume;

  /// Current mean liquid depth `H` in meters.
  double get meanDepth => _meanHeight;

  /// Remaining liquid fraction in `[0, 1]` relative to [initialVolume].
  double get remainingFraction {
    if (initialVolume <= 0.0) {
      return 0.0;
    }
    return (_liquidVolume / initialVolume).clamp(0.0, 1.0);
  }

  /// Remaining fraction after deducting any Milkshake cherry drop penalty.
  double get effectiveRemainingFraction =>
      (remainingFraction - _cherryPenaltyFraction).clamp(0.0, 1.0);

  /// Relative density (`1.0` = water).
  double get density => _density;

  /// Fraction in `[0, 1]` of rim spills blocked by a cup lid.
  double get spillBlockFraction => _spillBlockFraction;
  set spillBlockFraction(double value) =>
      _spillBlockFraction = value.clamp(0.0, 0.90);

  /// Foam generation multiplier applied by perks such as `Anti-Foam Pill`.
  double get foamSuppressionMultiplier => _foamSuppressionMultiplier;
  set foamSuppressionMultiplier(double value) =>
      _foamSuppressionMultiplier = value.clamp(0.0, 2.0);

  /// Normalized slosh wave energy (kinetic + potential deviation) in `[0, 1]`.
  double get sloshEnergy => _sloshEnergy;

  /// Ratio in `[0, 1]` of the highest wall column to [rimHeightMeters].
  double get nearRimRatio => _nearRimRatio;

  /// Number of pooled spill events produced during the latest [step] call.
  int get spillEventCount => _spillEventCount;

  /// Accesses pooled spill event `index` in `[0, spillEventCount)`.
  SpillEvent spillEventAt(int index) => _spillSlots[index];

  /// Whether this drink spawned a surface cherry (`Milkshake`).
  bool get hasCherry => _spec.hasCherry;

  /// Whether the Milkshake cherry is still resting atop the drink.
  bool get cherryAttached => _cherryAttached;

  /// True for the single step on which the cherry tumbled over the edge.
  bool get cherryDroppedThisStep => _cherryDroppedThisStep;

  /// Normalized horizontal cherry coordinate `[0, 1]` inside the cup.
  double get cherryXNorm => _cherryXNorm;

  /// Normalized vertical surface position (`y / rimHeightMeters`) of the cherry.
  double get cherryYFrac => _cherryYFrac;

  /// Surface tilt angle under the cherry (radians).
  double get cherryAngleRad => _cherryAngleRad;

  /// Rim side from which the cherry fell when detached.
  SpillSide get cherryDropSide => _cherryDropSide;

  /// Cumulative cherry drop spill penalty (`0.08` when lost, `0.0` otherwise).
  double get cherryPenaltyFraction => _cherryPenaltyFraction;

  /// Velocity damping rate (`1/s`).
  double get damping => _damping;
  set damping(double value) => _damping = math.max(0.0, value);

  /// Kinematic viscosity diffusion (`m^2/s`).
  double get viscosity => _viscosity;
  set viscosity(double value) => _viscosity = math.max(0.0, value);

  /// Foam generation multiplier.
  double get foamGain => _foamGain;
  set foamGain(double value) => _foamGain = math.max(0.0, value);

  /// Foam decay rate (`1/s`).
  double get foamDecay => _foamDecay;
  set foamDecay(double value) => _foamDecay = math.max(0.0, value);

  /// Carbonation factor in `[0, 1]`.
  double get fizz => _fizz;
  set fizz(double value) => _fizz = value.clamp(0.0, 1.0);

  /// Resets the fluid columns, foam, cherry, and ice cubes to initial equilibrium.
  void reset() {
    final initialHeight = rimHeightMeters * initialFillFraction;
    for (var i = 0; i < columns; i++) {
      _h[i] = initialHeight;
      final crown = _initialFoamFraction > 0.0
          ? rimHeightMeters *
                _initialFoamFraction *
                (0.75 + 0.35 * math.sin(math.pi * (i + 0.5) / columns))
          : 0.0;
      _foam[i] = crown;
      _foamNext[i] = crown;
    }
    for (var k = 0; k <= columns; k++) {
      _u[k] = 0.0;
      _uNext[k] = 0.0;
      _uPrev[k] = 0.0;
      _flux[k] = 0.0;
    }
    _totalSpilled = 0.0;
    _totalSipped = 0.0;
    _sloshEnergy = 0.0;
    _liquidVolume = initialVolume;
    _meanHeight = initialHeight;
    _nearRimRatio = initialFillFraction.clamp(0.0, 1.0);
    _hasPrevGy = false;
    _spillEventCount = 0;
    _foamSuppressionMultiplier = 1.0;

    _cherryAttached = _spec.hasCherry;
    _cherryDroppedThisStep = false;
    _cherryXNorm = 0.5;
    _cherryVx = 0.0;
    _cherryYFrac = (initialFillFraction + _initialFoamFraction).clamp(0.0, 1.05);
    _cherryAngleRad = 0.0;
    _cherryDropSide = SpillSide.right;
    _cherryPenaltyFraction = 0.0;

    _iceSim.reset(
      cubeCount: _iceCubeCount,
      widthMeters: widthMeters,
      rimHeightMeters: rimHeightMeters,
      initialFillFraction: initialFillFraction,
    );
  }

  /// Clears all active foam across columns (used by Anti-Foam Pill perk).
  void clearFoam() {
    for (var i = 0; i < columns; i++) {
      _foam[i] = 0.0;
      _foamNext[i] = 0.0;
    }
  }

  /// Absorbs up to [maxVolume] from [_totalSpilled] back into interior columns
  /// without violating [rimHeightMeters] or mass balance (`Coaster` perk).
  ///
  /// Returns the actual volume recovered.
  double absorbSpilledVolume(double maxVolume) {
    if (maxVolume <= 0.0 || _totalSpilled <= 0.0 || !maxVolume.isFinite) {
      return 0.0;
    }
    final targetRestore = math.min(maxVolume, _totalSpilled);
    var headroom = 0.0;
    for (var i = 0; i < columns; i++) {
      headroom += math.max(0.0, rimHeightMeters - _h[i]) * dx;
    }
    final restore = math.min(targetRestore, headroom);
    if (restore <= 0.0) {
      return 0.0;
    }

    // Distribute proportionally to available column headroom cleanly.
    var remaining = restore;
    for (var pass = 0; pass < 2 && remaining > 1e-12; pass++) {
      final frac = (remaining / headroom).clamp(0.0, 1.0);
      var newHeadroom = 0.0;
      for (var i = 0; i < columns; i++) {
        final colRoom = math.max(0.0, rimHeightMeters - _h[i]);
        final addH = colRoom * frac;
        _h[i] += addH;
        remaining -= addH * dx;
        newHeadroom += math.max(0.0, rimHeightMeters - _h[i]) * dx;
      }
      headroom = newHeadroom;
      if (headroom <= 1e-12) {
        break;
      }
    }

    final actuallyRestored = restore - math.max(0.0, remaining);
    _totalSpilled = math.max(0.0, _totalSpilled - actuallyRestored);
    _spillEventCount = 0;
    _syncHeightMetrics();
    return actuallyRestored;
  }

  /// Drains up to [fractionOfInitialVolume] evenly from the top surface while
  /// remaining liquid stays above [minRemainingFraction] (Emergency Sip).
  double drainTopFraction(
    double fractionOfInitialVolume, {
    double minRemainingFraction = AssistConfig.emergencySipMinFill,
  }) {
    if (fractionOfInitialVolume <= 0.0 ||
        initialVolume <= 0.0 ||
        !fractionOfInitialVolume.isFinite) {
      return 0.0;
    }

    final minVolume = initialVolume * minRemainingFraction.clamp(0.0, 1.0);
    if (_liquidVolume <= minVolume + 1e-12) {
      return 0.0;
    }

    final requestedDrain = initialVolume * fractionOfInitialVolume;
    final actualDrain = math.min(requestedDrain, _liquidVolume - minVolume);
    if (actualDrain <= 0.0) {
      return 0.0;
    }

    final scale = ((_liquidVolume - actualDrain) / _liquidVolume).clamp(
      0.0,
      1.0,
    );
    var sumH = 0.0;
    for (var i = 0; i < columns; i++) {
      _h[i] *= scale;
      sumH += _h[i];
    }
    _totalSipped += actualDrain;
    _liquidVolume = sumH * dx;
    _meanHeight = sumH / columns;
    _nearRimRatio =
        (math.max(_h[0], _h[columns - 1]) / rimHeightMeters).clamp(0.0, 1.0);
    return actualDrain;
  }

  /// Sets custom column heights directly (for wave/mode unit tests) and syncs metrics.
  void setColumnHeightsForTest(List<double> newHeights) {
    assert(newHeights.length == columns);
    var sum = 0.0;
    for (var i = 0; i < columns; i++) {
      final hVal = math.max(0.0, newHeights[i]);
      _h[i] = hVal;
      sum += hVal;
    }
    _liquidVolume = sum * dx;
    _meanHeight = sum / columns;
    _nearRimRatio =
        (math.max(_h[0], _h[columns - 1]) / rimHeightMeters).clamp(0.0, 1.0);
  }

  /// Creates a volume-preserving clone resampled to [newColumns] (used by the
  /// Tray-of-Three auto-downgrade performance gate `16 -> 12` columns).
  LiquidSim cloneWithColumns(int newColumns) {
    final targetCols = newColumns.clamp(
      LiquidSimConfig.minColumns,
      LiquidSimConfig.maxColumns,
    );
    final cloned = LiquidSim(
      spec: _spec,
      columns: targetCols,
      widthMeters: widthMeters,
      rimHeightMeters: rimHeightMeters,
      initialFillFraction: initialFillFraction,
      density: _density,
      damping: _damping,
      viscosity: _viscosity,
      foamGain: _foamGain,
      foamDecay: _foamDecay,
      fizz: _fizz,
      initialFoamFraction: _initialFoamFraction,
      spillBlockFraction: _spillBlockFraction,
      iceCubeCount: _iceCubeCount,
    );

    if (targetCols == columns) {
      for (var i = 0; i < columns; i++) {
        cloned._h[i] = _h[i];
        cloned._foam[i] = _foam[i];
        cloned._foamNext[i] = _foam[i];
      }
      for (var k = 0; k <= columns; k++) {
        cloned._u[k] = _u[k];
        cloned._uNext[k] = _u[k];
        cloned._uPrev[k] = _u[k];
      }
    } else {
      var resampledSum = 0.0;
      for (var j = 0; j < targetCols; j++) {
        final srcPos = targetCols > 1
            ? (j / (targetCols - 1)) * (columns - 1)
            : 0.0;
        final i0 = srcPos.floor().clamp(0, columns - 1);
        final i1 = math.min(i0 + 1, columns - 1);
        final t = srcPos - i0;
        final hVal = (_h[i0] + (_h[i1] - _h[i0]) * t).clamp(
          0.0,
          rimHeightMeters,
        );
        cloned._h[j] = hVal;
        cloned._foam[j] = _foam[i0] + (_foam[i1] - _foam[i0]) * t;
        cloned._foamNext[j] = cloned._foam[j];
        resampledSum += hVal;
      }
      // Match exact pre-downgrade liquid volume inside [0, rimHeightMeters].
      final currentResampledVol = resampledSum * cloned.dx;
      if (currentResampledVol > 1e-12 && _liquidVolume >= 0.0) {
        final scale = _liquidVolume / currentResampledVol;
        for (var j = 0; j < targetCols; j++) {
          cloned._h[j] = (cloned._h[j] * scale).clamp(0.0, rimHeightMeters);
        }
      }
      for (var k = 1; k < targetCols; k++) {
        final srcPos = (k / targetCols) * columns;
        final k0 = srcPos.floor().clamp(0, columns);
        final k1 = math.min(k0 + 1, columns);
        final t = srcPos - k0;
        final uVal = _u[k0] + (_u[k1] - _u[k0]) * t;
        cloned._u[k] = uVal;
        cloned._uNext[k] = uVal;
        cloned._uPrev[k] = uVal;
      }
    }

    cloned._totalSpilled = _totalSpilled;
    cloned._totalSipped = _totalSipped;
    cloned._sloshEnergy = _sloshEnergy;
    cloned._foamSuppressionMultiplier = _foamSuppressionMultiplier;
    cloned._prevGy = _prevGy;
    cloned._hasPrevGy = _hasPrevGy;
    cloned._cherryAttached = _cherryAttached;
    cloned._cherryDroppedThisStep = _cherryDroppedThisStep;
    cloned._cherryXNorm = _cherryXNorm;
    cloned._cherryVx = _cherryVx;
    cloned._cherryYFrac = _cherryYFrac;
    cloned._cherryAngleRad = _cherryAngleRad;
    cloned._cherryDropSide = _cherryDropSide;
    cloned._cherryPenaltyFraction = _cherryPenaltyFraction;
    cloned._syncHeightMetrics();
    return cloned;
  }

  /// Computes theoretical first-mode sloshing period `2*pi / omega` (seconds).
  double theoreticalFirstModePeriodSeconds({
    double gScale = LiquidSimConfig.defaultGScale,
    double? depthMeters,
  }) {
    final g = LiquidSimConfig.earthGravity * math.max(1e-4, gScale);
    final depth = math.max(1e-5, depthMeters ?? _meanHeight);
    final x = math.pi * depth / widthMeters;
    final omegaSq = (math.pi * g / widthMeters) * _tanh(x);
    if (omegaSq <= 0.0) {
      return double.infinity;
    }
    return (2.0 * math.pi) / math.sqrt(omegaSq);
  }

  /// Advances the shallow-water simulation by [dt] seconds with zero allocations.
  void step({
    required double dt,
    double trayAngle = 0.0,
    double glassAccelX = 0.0,
    double glassAccelY = 0.0,
    double gScale = LiquidSimConfig.defaultGScale,
  }) {
    _spillEventCount = 0;
    _cherryDroppedThisStep = false;
    if (!dt.isFinite || dt <= 0.0) {
      return;
    }

    final safeAngle = trayAngle.isFinite ? trayAngle : 0.0;
    final safeAx = glassAccelX.isFinite ? glassAccelX : 0.0;
    final safeAy = glassAccelY.isFinite ? glassAccelY : 0.0;
    final safeGScale = (gScale.isFinite ? gScale : LiquidSimConfig.defaultGScale)
        .clamp(LiquidSimConfig.minGScale, LiquidSimConfig.maxGScale);

    // Effective gravity in rotated tray frame.
    final worldG = LiquidSimConfig.earthGravity * safeGScale;
    final sinT = math.sin(safeAngle);
    final cosT = math.cos(safeAngle);
    final gx = worldG * sinT - safeAx;
    final gy = -worldG * cosT - safeAy;
    final absGy = gy.abs();

    final verticalJoltMag = _hasPrevGy ? (gy - _prevGy).abs() : 0.0;
    _prevGy = gy;
    _hasPrevGy = true;

    // Mean & max depth for dispersion kappa and CFL substepping.
    var sumH = 0.0;
    var hMax = 0.0;
    for (var i = 0; i < columns; i++) {
      final hi = _h[i];
      sumH += hi;
      if (hi > hMax) {
        hMax = hi;
      }
    }
    final meanH = sumH / columns;
    final kappa = _computeKappa(math.pi * meanH / widthMeters);

    // Viscous drag & fluid inertia parameters derived continuously from spec.
    final double effDrag;
    final double inertiaScale;
    if (_damping <= 0.0 && _viscosity <= 0.0) {
      effDrag = 0.0;
      inertiaScale = 1.0;
    } else {
      final excessDamp = math.max(
        0.0,
        _damping - DrinkVarietyConfig.thickViscousThreshold,
      );
      final thickRatio = excessDamp > 0.0
          ? excessDamp / (1.0 + DrinkVarietyConfig.thickDragSaturation * excessDamp)
          : 0.0;
      final fizzMobility = (1.0 - 0.18 * _fizz).clamp(0.65, 1.0);
      effDrag =
          (_damping * DrinkVarietyConfig.baselineDampingGain * fizzMobility) +
          DrinkVarietyConfig.thickViscousDragGain * thickRatio;
      inertiaScale =
          _density * (1.0 + DrinkVarietyConfig.thickInertiaScale * excessDamp);
    }

    var uMax = 0.0;
    for (var k = 1; k < columns; k++) {
      final uk = _u[k].abs();
      if (uk > uMax) {
        uMax = uk;
      }
    }

    final waveSpeed = math.sqrt(
      (kappa / inertiaScale) *
          absGy *
          math.max(hMax, LiquidSimConfig.dryHeightEpsilon),
    );
    final cflSpeed = math.max(waveSpeed, uMax);
    var substeps = 1;
    if (cflSpeed > 1e-6) {
      final cflDt = (0.5 * dx) / cflSpeed;
      if (dt > cflDt) {
        substeps = (dt / cflDt).ceil();
      }
    }
    if (substeps > LiquidSimConfig.maxInternalSubsteps) {
      substeps = LiquidSimConfig.maxInternalSubsteps;
    }

    final dtSub = dt / substeps;
    final dtOverDx = dtSub / dx;
    final maxVel =
        LiquidSimConfig.maxVelocityWaveMultiplier *
        math.sqrt(math.max(0.25, absGy) * rimHeightMeters);
    final viscAlpha = math.min(0.25, _viscosity * dtSub / (dx * dx));
    final foamDecayFactor = math.exp(-_foamDecay * dtSub);
    final excessJoltMag = math.max(0.0, verticalJoltMag - 2.4);
    final joltFoamPerSubstep =
        _fizz *
        _foamGain *
        _foamSuppressionMultiplier *
        (excessJoltMag / substeps) *
        LiquidSimConfig.foamVerticalJoltScale;
    final maxFoam = rimHeightMeters * LiquidSimConfig.maxFoamHeightFraction;

    for (var stepIdx = 0; stepIdx < substeps; stepIdx++) {
      _stepSubstep(
        dtSub: dtSub,
        dtOverDx: dtOverDx,
        gx: gx,
        absGy: absGy,
        kappa: kappa,
        inertiaScale: inertiaScale,
        effDrag: effDrag,
        maxVel: maxVel,
        viscAlpha: viscAlpha,
        foamDecayFactor: foamDecayFactor,
        joltFoamPerSubstep: joltFoamPerSubstep,
        maxFoam: maxFoam,
      );
    }

    // Advance 1D ice cube floaters & inject wall-bounce velocity kicks.
    if (_iceCubeCount > 0) {
      _iceSim.step(
        dt: dt,
        heights: _h,
        velocities: _u,
        widthMeters: widthMeters,
        rimHeightMeters: rimHeightMeters,
        dx: dx,
        gx: gx,
        absGy: absGy,
      );
    }

    // Advance Milkshake cherry riding atop whipped cream / surface.
    if (_spec.hasCherry && _cherryAttached) {
      _stepCherry(dt: dt, trayAngle: safeAngle, gx: gx, absGy: absGy);
    }

    _updateMetrics(absGy: absGy, refGravity: math.max(0.1, worldG));
  }

  void _stepSubstep({
    required double dtSub,
    required double dtOverDx,
    required double gx,
    required double absGy,
    required double kappa,
    required double inertiaScale,
    required double effDrag,
    required double maxVel,
    required double viscAlpha,
    required double foamDecayFactor,
    required double joltFoamPerSubstep,
    required double maxFoam,
  }) {
    for (var k = 0; k <= columns; k++) {
      _uPrev[k] = _u[k];
    }

    _uNext[0] = 0.0;
    _uNext[columns] = 0.0;
    final dampDenom = 1.0 + effDrag * dtSub;
    final kappaOverInertia = kappa / inertiaScale;

    for (var k = 1; k < columns; k++) {
      final hLeft = _h[k - 1];
      final hRight = _h[k];
      if (hLeft <= LiquidSimConfig.dryHeightEpsilon &&
          hRight <= LiquidSimConfig.dryHeightEpsilon) {
        _uNext[k] = 0.0;
        continue;
      }

      final gradH = (hRight - hLeft) / dx;
      final accel = kappaOverInertia * (gx - absGy * gradH);
      var nextVel = (_u[k] + dtSub * accel) / dampDenom;

      if (viscAlpha > 0.0) {
        nextVel += viscAlpha * (_u[k - 1] - 2.0 * _u[k] + _u[k + 1]);
      }

      if (!nextVel.isFinite) {
        nextVel = 0.0;
      } else if (nextVel > maxVel) {
        nextVel = maxVel;
      } else if (nextVel < -maxVel) {
        nextVel = -maxVel;
      }

      if (hLeft <= LiquidSimConfig.dryHeightEpsilon && nextVel > 0.0) {
        nextVel = 0.0;
      } else if (hRight <= LiquidSimConfig.dryHeightEpsilon && nextVel < 0.0) {
        nextVel = 0.0;
      }

      _uNext[k] = nextVel;
    }

    for (var k = 0; k <= columns; k++) {
      _u[k] = _uNext[k];
    }

    _flux[0] = 0.0;
    _flux[columns] = 0.0;
    for (var k = 1; k < columns; k++) {
      final hFace = 0.5 * (_h[k - 1] + _h[k]);
      _flux[k] = hFace * _u[k];
    }

    for (var i = 0; i < columns; i++) {
      final outRight = _flux[i + 1] > 0.0 ? _flux[i + 1] : 0.0;
      final outLeft = _flux[i] < 0.0 ? -_flux[i] : 0.0;
      final maxOutVol = (outRight + outLeft) * dtOverDx;
      if (maxOutVol > _h[i] && maxOutVol > 0.0) {
        final scale = _h[i] / maxOutVol;
        if (_flux[i + 1] > 0.0) {
          _flux[i + 1] *= scale;
        }
        if (_flux[i] < 0.0) {
          _flux[i] *= scale;
        }
      }
    }

    for (var i = 0; i < columns; i++) {
      final updated = _h[i] + dtOverDx * (_flux[i] - _flux[i + 1]);
      _h[i] = updated > 0.0 && updated.isFinite ? updated : 0.0;
    }

    for (var i = 0; i < columns; i++) {
      if (_h[i] <= LiquidSimConfig.dryHeightEpsilon) {
        _foam[i] *= foamDecayFactor;
        continue;
      }
      final duLeft = (_u[i] - _uPrev[i]).abs();
      final duRight = (_u[i + 1] - _uPrev[i + 1]).abs();
      final duTurb = 0.5 * (duLeft + duRight);
      final shear = (_u[i + 1] - _u[i]).abs();

      final turbFoam =
          _foamGain *
          _foamSuppressionMultiplier *
          (duTurb * LiquidSimConfig.foamTurbulenceScale +
              shear * LiquidSimConfig.foamShearScale * dtSub);
      var fVal = (_foam[i] + turbFoam + joltFoamPerSubstep) * foamDecayFactor;
      if (!fVal.isFinite || fVal < 0.0) {
        fVal = 0.0;
      }
      _foam[i] = fVal;
    }

    for (var i = 0; i < columns; i++) {
      final left = i > 0 ? _foam[i - 1] : _foam[i];
      final right = i + 1 < columns ? _foam[i + 1] : _foam[i];
      _foamNext[i] = _foam[i] + 0.08 * (0.5 * (left + right) - _foam[i]);
    }
    for (var i = 0; i < columns; i++) {
      _foam[i] = _foamNext[i];
    }

    // Spill & lid blocking on rim breach.
    final halfCols = columns ~/ 2;
    for (var i = 0; i < columns; i++) {
      final hi = _h[i];
      if (hi > rimHeightMeters) {
        final excess = hi - rimHeightMeters;
        _h[i] = rimHeightMeters;
        final escaped = excess * (1.0 - _spillBlockFraction);
        final blocked = excess - escaped;
        var extraUnstashed = 0.0;
        if (blocked > 0.0) {
          extraUnstashed = _stashBlockedHeightIntoInterior(blocked, i);
          if (i < halfCols && _u[i + 1] < 0.0) {
            _u[i + 1] *= -0.25;
          } else if (i >= halfCols && _u[i] > 0.0) {
            _u[i] *= -0.25;
          }
        }
        final finalLost = escaped + extraUnstashed;
        if (finalLost > 0.0) {
          final vol = finalLost * dx;
          _totalSpilled += vol;
          final side = i < halfCols ? SpillSide.left : SpillSide.right;
          final speed = _spillSpeedForColumn(i, finalLost, absGy);
          _recordSpillEvent(
            x: (i + 0.5) / columns,
            side: side,
            volume: vol,
            velocity: speed,
          );
        }
      }

      // Fizzy foam-over when liquid + foam exceeds rimHeight.
      final fi = _foam[i];
      if (fi > 0.0 && _h[i] + fi > rimHeightMeters) {
        final foamOver = (_h[i] + fi) - rimHeightMeters;
        _foam[i] = math.max(0.0, fi - foamOver);
        if (_fizz > 0.0) {
          final foamSpillRatio = LiquidSimConfig.foamOverLiquidRatio * _fizz;
          final rawLost = math.min(_h[i], foamOver * foamSpillRatio);
          final finalLost = rawLost * (1.0 - _spillBlockFraction);
          if (finalLost > 0.0) {
            _h[i] -= finalLost;
            final vol = finalLost * dx;
            _totalSpilled += vol;
            final side = i < halfCols ? SpillSide.left : SpillSide.right;
            final speed = math.max(0.15, math.sqrt(2.0 * absGy * foamOver));
            _recordSpillEvent(
              x: (i + 0.5) / columns,
              side: side,
              volume: vol,
              velocity: speed,
            );
          }
        }
      }

      if (_foam[i] > maxFoam) {
        _foam[i] = maxFoam;
      }
    }
  }

  double _stashBlockedHeightIntoInterior(double blockedHeight, int sourceIdx) {
    var rem = blockedHeight;
    // Search away from overflow wall so blocked volume redistributes cleanly.
    final startCenter = sourceIdx < columns ~/ 2 ? 1 : -1;
    for (var offset = 1; offset < columns && rem > 1e-12; offset++) {
      final targetIdx = (sourceIdx + startCenter * offset).clamp(0, columns - 1);
      final room = rimHeightMeters - _h[targetIdx];
      if (room > 0.0) {
        final take = math.min(rem, room);
        _h[targetIdx] += take;
        rem -= take;
      }
    }
    return rem;
  }

  void _stepCherry({
    required double dt,
    required double trayAngle,
    required double gx,
    required double absGy,
  }) {
    final posCol = (_cherryXNorm * (columns - 1)).clamp(0.0, (columns - 1).toDouble());
    final i0 = posCol.floor().clamp(0, columns - 2);
    final frac = posCol - i0;
    final hLeft = _h[i0] + _foam[i0];
    final hRight = _h[i0 + 1] + _foam[i0 + 1];
    final surfH = hLeft + (hRight - hLeft) * frac;
    final slope = (hRight - hLeft) / dx;
    final localAngleRad = math.atan(slope).clamp(-0.65, 0.65);

    _cherryYFrac = (surfH / rimHeightMeters).clamp(0.0, 1.12);
    _cherryAngleRad = localAngleRad;

    // Effective lateral drive along whipped-cream top (tray tilt + wave slope).
    final worldEffectiveTilt = trayAngle - localAngleRad;
    final netLateralDrive = gx - absGy * slope + math.sin(trayAngle) * 1.4;

    // Whipped cream grips gently below ~7 deg, then cherry glides quickly on steep slopes.
    const creamStaticHoldAccel = 0.24;
    final effectiveDrive = netLateralDrive.abs() > creamStaticHoldAccel
        ? (netLateralDrive -
              (netLateralDrive >= 0.0
                  ? creamStaticHoldAccel
                  : -creamStaticHoldAccel))
        : 0.0;

    _cherryVx = (_cherryVx + effectiveDrive * 0.42 * dt) * math.exp(-3.4 * dt);
    _cherryXNorm = (_cherryXNorm + (_cherryVx / widthMeters) * dt).clamp(
      -0.05,
      1.05,
    );

    final steepTilt =
        trayAngle.abs() > DrinkVarietyConfig.cherryFallSlopeRad ||
        worldEffectiveTilt.abs() > DrinkVarietyConfig.cherryFallSlopeRad ||
        localAngleRad.abs() > DrinkVarietyConfig.cherryFallSlopeRad;
    final reachedRimEdge = _cherryXNorm <= 0.04 || _cherryXNorm >= 0.96;

    if ((steepTilt && (_cherryXNorm <= 0.14 || _cherryXNorm >= 0.86)) ||
        (reachedRimEdge && (steepTilt || surfH > rimHeightMeters * 0.72))) {
      _cherryAttached = false;
      _cherryDroppedThisStep = true;
      _cherryDropSide = _cherryXNorm < 0.5 ? SpillSide.left : SpillSide.right;
      _cherryPenaltyFraction = LevelConfig.cherryDropSpillPenalty;
    }
  }

  double _spillSpeedForColumn(int i, double excessHeight, double absGy) {
    final faceSpeed = 0.5 * (_u[i].abs() + _u[i + 1].abs());
    final headSpeed = math.sqrt(2.0 * absGy * excessHeight);
    return math.max(faceSpeed, headSpeed);
  }

  void _recordSpillEvent({
    required double x,
    required SpillSide side,
    required double volume,
    required double velocity,
  }) {
    if (volume <= 0.0) {
      return;
    }
    for (var s = 0; s < _spillEventCount; s++) {
      final slot = _spillSlots[s];
      if (slot.side == side && (slot.x - x).abs() < 1e-6) {
        slot.volume += volume;
        if (velocity > slot.velocity) {
          slot.velocity = velocity;
        }
        return;
      }
    }
    if (_spillEventCount < _spillSlots.length) {
      _spillSlots[_spillEventCount++]._set(
        x: x,
        side: side,
        volume: volume,
        velocity: velocity,
      );
    }
  }

  void _syncHeightMetrics() {
    var sumH = 0.0;
    for (var i = 0; i < columns; i++) {
      sumH += _h[i];
    }
    _liquidVolume = sumH * dx;
    _meanHeight = sumH / columns;
    final maxWallH = math.max(_h[0], _h[columns - 1]);
    _nearRimRatio = (maxWallH / rimHeightMeters).clamp(0.0, 1.0);
  }

  void _updateMetrics({required double absGy, required double refGravity}) {
    _syncHeightMetrics();

    final gEnergy = math.max(absGy, refGravity);
    var potential = 0.0;
    for (var i = 0; i < columns; i++) {
      final dev = _h[i] - _meanHeight;
      potential += 0.5 * gEnergy * dev * dev * dx;
    }

    var kinetic = 0.0;
    for (var k = 1; k < columns; k++) {
      final hFace = 0.5 * (_h[k - 1] + _h[k]);
      final uk = _u[k];
      kinetic += 0.5 * hFace * uk * uk * dx;
    }

    final waveAmpRef = 0.22 * rimHeightMeters;
    final refEnergy = 0.25 * gEnergy * widthMeters * waveAmpRef * waveAmpRef;
    if (refEnergy <= 0.0) {
      _sloshEnergy = 0.0;
    } else {
      _sloshEnergy = ((potential + kinetic) / refEnergy).clamp(0.0, 1.0);
    }
  }

  static double _computeKappa(double x) {
    final ax = x.abs();
    if (ax < 1e-5) {
      return 1.0 - (ax * ax) / 3.0;
    }
    return _tanh(ax) / ax;
  }

  static double _tanh(double x) {
    if (x > 20.0) {
      return 1.0;
    }
    if (x < -20.0) {
      return -1.0;
    }
    final ax = x.abs();
    final e2 = math.exp(-2.0 * ax);
    final res = (1.0 - e2) / (1.0 + e2);
    return x >= 0.0 ? res : -res;
  }
}
