/// Pure-Dart cup & glass shape definitions linking renderer geometry,
/// [HandModel] lever arm length, lid spill blocking, and [LiquidSim].
library;

/// Playable vessel silhouettes determining rendering clip paths, interior
/// dimensions (`widthMeters` and `rimHeightMeters`), arm lever effect, and lids.
enum GlassShape {
  /// Wide sturdy cafe tumbler (baseline).
  tumbler,

  /// Narrow forgiving ceramic mug with handle.
  mug,

  /// Slim tall glass with high slosh momentum (`armLengthEffect = 1.32`).
  tallGlass,

  /// Big slow open serving bowl (`wide` width, shallow rim, slow period).
  wideBowl,

  /// Takeaway paper cup with snap-on lid blocking ~50% spills & halving tips.
  paperCup,
}

/// Pure-Dart dimensional, gameplay, and styling specification for a [GlassShape].
class GlassShapeSpec {
  /// Creates a vessel specification.
  const GlassShapeSpec({
    required this.id,
    required this.shape,
    required this.name,
    required this.interiorWidthMeters,
    required this.rimHeightMeters,
    required this.topWidthFactor,
    required this.bottomWidthFactor,
    required this.bottomCornerRatio,
    required this.wallThicknessPx,
    required this.armLengthEffect,
    required this.spillBlockFraction,
    required this.tipMultiplier,
    required this.hasHandle,
    required this.hasSleeve,
    required this.hasRolledRim,
    required this.hasLid,
    required this.isOpaqueWall,
    this.flavorText = '',
  });

  /// Parses a [GlassShapeSpec] entry from `assets/data/cups.json`.
  factory GlassShapeSpec.fromJson(Map<String, dynamic> json) {
    final shapeRaw = (json['shape'] as String? ?? json['id'] as String).trim();
    final shape = shapeFromId(shapeRaw);
    return GlassShapeSpec(
      id: (json['id'] as String).trim(),
      shape: shape,
      name: (json['name'] as String).trim(),
      interiorWidthMeters: (json['interiorWidthMeters'] as num).toDouble(),
      rimHeightMeters: (json['rimHeightMeters'] as num).toDouble(),
      topWidthFactor: (json['topWidthFactor'] as num).toDouble(),
      bottomWidthFactor: (json['bottomWidthFactor'] as num).toDouble(),
      bottomCornerRatio: (json['bottomCornerRatio'] as num).toDouble(),
      wallThicknessPx: (json['wallThicknessPx'] as num).toDouble(),
      armLengthEffect: (json['armLengthEffect'] as num?)?.toDouble() ?? 1.0,
      spillBlockFraction:
          (json['spillBlockFraction'] as num?)?.toDouble() ?? 0.0,
      tipMultiplier: (json['tipMultiplier'] as num?)?.toDouble() ?? 1.0,
      hasHandle: json['hasHandle'] as bool? ?? false,
      hasSleeve: json['hasSleeve'] as bool? ?? false,
      hasRolledRim: json['hasRolledRim'] as bool? ?? false,
      hasLid: json['hasLid'] as bool? ?? false,
      isOpaqueWall: json['isOpaqueWall'] as bool? ?? false,
      flavorText: (json['flavorText'] as String?)?.trim() ?? '',
    );
  }

  /// Stable JSON identifier (e.g. `'tumbler'`, `'wide_bowl'`, `'lidded_paper_cup'`).
  final String id;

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

  /// Multiplier applied to [HandModel.armLengthMeters] (`Tall Glass` > 1, `Mug` < 1).
  final double armLengthEffect;

  /// Fraction in `[0, 1]` of rim overflow blocked by a protective lid (`0.50` on Lidded Paper Cup).
  final double spillBlockFraction;

  /// Tip reward multiplier applied on delivery (`0.50` on Lidded Paper Cup).
  final double tipMultiplier;

  /// Whether a right-side mug handle is drawn.
  final bool hasHandle;

  /// Whether a takeaway insulating sleeve band is drawn.
  final bool hasSleeve;

  /// Whether a rounded paper-cup rolled lip is drawn at the rim.
  final bool hasRolledRim;

  /// Whether a snap-on takeaway lid sits over the top rim.
  final bool hasLid;

  /// Whether the back wall is opaque ceramic/paper rather than translucent glass.
  final bool isOpaqueWall;

  /// Short description shown in Shop & Pre-Level Loadout cards.
  final String flavorText;

  /// Wide, stable baseline tumbler specification.
  static const GlassShapeSpec tumbler = GlassShapeSpec(
    id: 'tumbler',
    shape: GlassShape.tumbler,
    name: 'Tumbler',
    interiorWidthMeters: 0.088,
    rimHeightMeters: 0.110,
    topWidthFactor: 1.10,
    bottomWidthFactor: 0.90,
    bottomCornerRatio: 0.10,
    wallThicknessPx: 4.5,
    armLengthEffect: 1.00,
    spillBlockFraction: 0.0,
    tipMultiplier: 1.00,
    hasHandle: false,
    hasSleeve: false,
    hasRolledRim: false,
    hasLid: false,
    isOpaqueWall: false,
    flavorText: 'Balanced Nairobi cafe glass — honest reference feel.',
  );

  /// Narrow, forgiving ceramic mug with handle and compact lever arm.
  static const GlassShapeSpec mug = GlassShapeSpec(
    id: 'mug',
    shape: GlassShape.mug,
    name: 'Mug',
    interiorWidthMeters: 0.070,
    rimHeightMeters: 0.115,
    topWidthFactor: 1.00,
    bottomWidthFactor: 0.96,
    bottomCornerRatio: 0.16,
    wallThicknessPx: 6.0,
    armLengthEffect: 0.85,
    spillBlockFraction: 0.0,
    tipMultiplier: 1.00,
    hasHandle: true,
    hasSleeve: false,
    hasRolledRim: false,
    hasLid: false,
    isOpaqueWall: true,
    flavorText: 'Narrow & forgiving — sturdy ceramic handle keeps waves tight.',
  );

  /// Slim, tall glass with extra height and slosh whip momentum.
  static const GlassShapeSpec tallGlass = GlassShapeSpec(
    id: 'tall_glass',
    shape: GlassShape.tallGlass,
    name: 'Tall Glass',
    interiorWidthMeters: 0.072,
    rimHeightMeters: 0.145,
    topWidthFactor: 1.14,
    bottomWidthFactor: 0.86,
    bottomCornerRatio: 0.08,
    wallThicknessPx: 4.0,
    armLengthEffect: 1.32,
    spillBlockFraction: 0.0,
    tipMultiplier: 1.00,
    hasHandle: false,
    hasSleeve: false,
    hasRolledRim: false,
    hasLid: false,
    isOpaqueWall: false,
    flavorText: 'Towering silhouette with extra top-heavy slosh momentum.',
  );

  /// Wide curved serving bowl — big surface, long slow oscillation period.
  static const GlassShapeSpec wideBowl = GlassShapeSpec(
    id: 'wide_bowl',
    shape: GlassShape.wideBowl,
    name: 'Wide Bowl',
    interiorWidthMeters: 0.134,
    rimHeightMeters: 0.076,
    topWidthFactor: 1.24,
    bottomWidthFactor: 0.60,
    bottomCornerRatio: 0.28,
    wallThicknessPx: 5.5,
    armLengthEffect: 1.08,
    spillBlockFraction: 0.0,
    tipMultiplier: 1.00,
    hasHandle: false,
    hasSleeve: false,
    hasRolledRim: false,
    hasLid: false,
    isOpaqueWall: true,
    flavorText: 'Broad festive bowl with a big, hypnotic slow-rolling wave.',
  );

  /// Lidded takeaway paper cup — blocks ~50% of spills at the cost of half tips.
  static const GlassShapeSpec paperCup = GlassShapeSpec(
    id: 'lidded_paper_cup',
    shape: GlassShape.paperCup,
    name: 'Lidded Paper Cup',
    interiorWidthMeters: 0.078,
    rimHeightMeters: 0.125,
    topWidthFactor: 1.20,
    bottomWidthFactor: 0.80,
    bottomCornerRatio: 0.05,
    wallThicknessPx: 4.0,
    armLengthEffect: 0.96,
    spillBlockFraction: 0.50,
    tipMultiplier: 0.50,
    hasHandle: false,
    hasSleeve: true,
    hasRolledRim: true,
    hasLid: true,
    isOpaqueWall: true,
    flavorText: 'Safety lid blocks half of accidental spills, but halves your tips!',
  );

  /// All 5 playable vessel shapes.
  static const List<GlassShapeSpec> all = <GlassShapeSpec>[
    tumbler,
    mug,
    tallGlass,
    wideBowl,
    paperCup,
  ];

  /// Looks up the [GlassShapeSpec] for [shape].
  static GlassShapeSpec forShape(GlassShape shape) => switch (shape) {
    GlassShape.tumbler => tumbler,
    GlassShape.mug => mug,
    GlassShape.tallGlass => tallGlass,
    GlassShape.wideBowl => wideBowl,
    GlassShape.paperCup => paperCup,
  };

  /// Parses JSON ID or alias into [GlassShape].
  static GlassShape shapeFromId(String raw) => switch (raw.trim().toLowerCase()) {
    'tumbler' => GlassShape.tumbler,
    'mug' => GlassShape.mug,
    'tall_glass' || 'tallglass' => GlassShape.tallGlass,
    'wide_bowl' || 'widebowl' || 'bowl' => GlassShape.wideBowl,
    'lidded_paper_cup' ||
    'liddedpapercup' ||
    'paper_cup' ||
    'papercup' => GlassShape.paperCup,
    _ => throw FormatException('Unknown cup id "$raw"'),
  };
}
