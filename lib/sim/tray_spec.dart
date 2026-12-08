/// Pure-Dart serving tray specifications affecting disturbance gain, inertia,
/// and procedural tray visuals.
library;

/// Playable serving tray configuration altering [HandModel] physics & visuals.
class TraySpec {
  /// Creates a tray specification.
  const TraySpec({
    required this.id,
    required this.name,
    required this.description,
    required this.disturbanceGainMultiplier,
    required this.inertiaMultiplier,
    required this.colorArgb,
    required this.accentArgb,
    this.hasGripPattern = false,
    this.hasOrnateRim = false,
    this.hasDuckProp = false,
  }) : assert(disturbanceGainMultiplier > 0.0),
       assert(inertiaMultiplier > 0.0);

  /// Stable tray identifier.
  final String id;

  /// Human-readable display name.
  final String name;

  /// Short gameplay & flavor description.
  final String description;

  /// Multiplier applied to incoming disturbance torques/impulses (`< 1` = grippier).
  final double disturbanceGainMultiplier;

  /// Rotational inertia multiplier slowing spring response smoothly (`> 1` = heavy).
  final double inertiaMultiplier;

  /// Primary tray body ARGB32 color.
  final int colorArgb;

  /// Trim / emblem / prop accent ARGB32 color.
  final int accentArgb;

  /// Draws rubberized non-slip grip treads across the tray top.
  final bool hasGripPattern;

  /// Draws golden festive bevel trim along the tray edges.
  final bool hasOrnateRim;

  /// Draws Baraka's cheerful little rubber duck riding alongside the glass!
  final bool hasDuckProp;

  /// Balanced baseline coastal teal tray.
  static const TraySpec standard = TraySpec(
    id: 'standard',
    name: 'Standard Tray',
    description: 'Reliable Nairobi cafe tray — balanced responsiveness.',
    disturbanceGainMultiplier: 1.0,
    inertiaMultiplier: 1.0,
    colorArgb: 0xFF169E8E,
    accentArgb: 0xFFF4A922,
  );

  /// Non-slip rubberized tray cutting bump & wind disturbance by 28%.
  static const TraySpec grippy = TraySpec(
    id: 'grippy',
    name: 'Grippy Tray',
    description: 'High-traction coaster mat lowers disturbance kicks by 28%.',
    disturbanceGainMultiplier: 0.72,
    inertiaMultiplier: 1.05,
    colorArgb: 0xFF2B3A42,
    accentArgb: 0xFF4CD4B0,
    hasGripPattern: true,
  );

  /// Ornate brass Harambee Wedding tray with heavier rotational inertia.
  static const TraySpec heavyWedding = TraySpec(
    id: 'heavy_wedding',
    name: 'Heavy Wedding Tray',
    description: 'Solid ceremonial brass adds flywheel inertia that resists sudden whips.',
    disturbanceGainMultiplier: 0.88,
    inertiaMultiplier: 1.50,
    colorArgb: 0xFFD99B26,
    accentArgb: 0xFFFFF3C4,
    hasOrnateRim: true,
  );

  /// Whimsical cosmetic Rubber Duck Tray.
  static const TraySpec rubberDuck = TraySpec(
    id: 'rubber_duck',
    name: 'Rubber Duck Tray',
    description: 'Cosmetic sunshine tray featuring Coach Quack watching every wave!',
    disturbanceGainMultiplier: 1.0,
    inertiaMultiplier: 1.0,
    colorArgb: 0xFFF7C948,
    accentArgb: 0xFFE85D3F,
    hasDuckProp: true,
  );

  /// Built-in tray presets.
  static const List<TraySpec> presets = <TraySpec>[
    standard,
    grippy,
    heavyWedding,
    rubberDuck,
  ];

  /// Resolves a [TraySpec] by [id] (case-insensitive).
  static TraySpec byId(String id) {
    final normalized = id.trim().toLowerCase();
    for (final tray in presets) {
      if (tray.id == normalized) {
        return tray;
      }
    }
    return switch (normalized) {
      'heavy' || 'wedding' || 'heavywedding' => heavyWedding,
      'duck' || 'rubberduck' => rubberDuck,
      'grip' => grippy,
      _ => throw FormatException('Unknown tray id "$id"'),
    };
  }
}
