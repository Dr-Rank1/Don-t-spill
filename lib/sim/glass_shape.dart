/// Pure-Dart cup & glass shape definitions linking renderer geometry and [LiquidSim].
library;

/// Playable vessel silhouettes that determine both rendering clip paths and
/// shallow-water interior dimensions (`widthMeters` and `rimHeightMeters`).
enum GlassShape {
  /// Wide sturdy cafe tumbler.
  tumbler,

  /// Ceramic mug with a right-side handle.
  mug,

  /// Slim tall Nairobi chai/soda glass.
  tallGlass,

  /// Takeaway paper cup with rolled lip and sleeve.
  paperCup,
}

/// Pure-Dart dimensional and styling specification for a [GlassShape].
class GlassShapeSpec {
  /// Creates a vessel specification.
  const GlassShapeSpec({
    required this.shape,
    required this.name,
    required this.interiorWidthMeters,
    required this.rimHeightMeters,
    required this.topWidthFactor,
    required this.bottomWidthFactor,
    required this.bottomCornerRatio,
    required this.wallThicknessPx,
    required this.hasHandle,
    required this.hasSleeve,
    required this.hasRolledRim,
    required this.isOpaqueWall,
  });

  /// Enum identifier for this cup shape.
  final GlassShape shape;

  /// Human-readable name shown in dev/progression UI.
  final String name;

  /// Physical interior width `L` (meters) used by [LiquidSim].
  final double interiorWidthMeters;

  /// Physical interior rim height (meters) used by [LiquidSim].
  final double rimHeightMeters;

  /// Top interior width multiplier relative to `interiorWidthMeters`.
  final double topWidthFactor;

  /// Bottom interior width multiplier relative to `interiorWidthMeters`.
  final double bottomWidthFactor;

  /// Bottom corner rounding ratio relative to glass width.
  final double bottomCornerRatio;

  /// Visual wall thickness in logical pixels.
  final double wallThicknessPx;

  /// Whether a right-side mug handle is drawn.
  final bool hasHandle;

  /// Whether a takeaway insulating sleeve band is drawn.
  final bool hasSleeve;

  /// Whether a rounded paper-cup rolled lip is drawn at the rim.
  final bool hasRolledRim;

  /// Whether the back wall is opaque ceramic/paper rather than translucent glass.
  final bool isOpaqueWall;

  /// Wide, stable tumbler specification.
  static const GlassShapeSpec tumbler = GlassShapeSpec(
    shape: GlassShape.tumbler,
    name: 'Tumbler',
    interiorWidthMeters: 0.088,
    rimHeightMeters: 0.110,
    topWidthFactor: 1.10,
    bottomWidthFactor: 0.90,
    bottomCornerRatio: 0.10,
    wallThicknessPx: 4.5,
    hasHandle: false,
    hasSleeve: false,
    hasRolledRim: false,
    isOpaqueWall: false,
  );

  /// Straight ceramic mug with handle.
  static const GlassShapeSpec mug = GlassShapeSpec(
    shape: GlassShape.mug,
    name: 'Mug',
    interiorWidthMeters: 0.084,
    rimHeightMeters: 0.105,
    topWidthFactor: 1.00,
    bottomWidthFactor: 0.98,
    bottomCornerRatio: 0.14,
    wallThicknessPx: 6.0,
    hasHandle: true,
    hasSleeve: false,
    hasRolledRim: false,
    isOpaqueWall: true,
  );

  /// Slim, tall, lively sloshing glass.
  static const GlassShapeSpec tallGlass = GlassShapeSpec(
    shape: GlassShape.tallGlass,
    name: 'Tall Glass',
    interiorWidthMeters: 0.072,
    rimHeightMeters: 0.145,
    topWidthFactor: 1.14,
    bottomWidthFactor: 0.86,
    bottomCornerRatio: 0.08,
    wallThicknessPx: 4.0,
    hasHandle: false,
    hasSleeve: false,
    hasRolledRim: false,
    isOpaqueWall: false,
  );

  /// Tapered street-stall takeaway paper cup.
  static const GlassShapeSpec paperCup = GlassShapeSpec(
    shape: GlassShape.paperCup,
    name: 'Paper Cup',
    interiorWidthMeters: 0.078,
    rimHeightMeters: 0.125,
    topWidthFactor: 1.20,
    bottomWidthFactor: 0.80,
    bottomCornerRatio: 0.05,
    wallThicknessPx: 4.0,
    hasHandle: false,
    hasSleeve: true,
    hasRolledRim: true,
    isOpaqueWall: true,
  );

  /// All 4 available glass shapes.
  static const List<GlassShapeSpec> all = <GlassShapeSpec>[
    tumbler,
    mug,
    tallGlass,
    paperCup,
  ];

  /// Looks up the [GlassShapeSpec] for [shape].
  static GlassShapeSpec forShape(GlassShape shape) => switch (shape) {
    GlassShape.tumbler => tumbler,
    GlassShape.mug => mug,
    GlassShape.tallGlass => tallGlass,
    GlassShape.paperCup => paperCup,
  };
}
