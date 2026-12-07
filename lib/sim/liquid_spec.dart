/// Pure-Dart drink definitions for the Don't Spill liquid simulation.
///
/// Contains zero Flutter UI imports so `lib/sim` stays unit-testable and
/// decoupled from rendering.
library;

/// Physical and visual specification for a playable drink type.
class LiquidSpec {
  /// Creates an immutable drink specification.
  const LiquidSpec({
    required this.id,
    required this.name,
    required this.density,
    required this.damping,
    required this.foamGain,
    required this.foamDecay,
    required this.fizz,
    required this.steam,
    required this.colorStops,
    required this.flavorText,
    this.viscosity = 0.00018,
  }) : assert(density > 0.0, 'density must be positive'),
       assert(damping >= 0.0, 'damping must be non-negative'),
       assert(foamGain >= 0.0, 'foamGain must be non-negative'),
       assert(foamDecay >= 0.0, 'foamDecay must be non-negative'),
       assert(fizz >= 0.0 && fizz <= 1.0, 'fizz must be in [0, 1]'),
       assert(steam >= 0.0 && steam <= 1.0, 'steam must be in [0, 1]'),
       assert(viscosity >= 0.0, 'viscosity must be non-negative');

  /// Stable machine identifier (e.g. `'water'`, `'chai'`).
  final String id;

  /// Player-facing drink name.
  final String name;

  /// Relative fluid density (`1.0` = water).
  final double density;

  /// Linear velocity damping rate (`1/s`).
  final double damping;

  /// Multiplier controlling how quickly turbulence and shakes build foam.
  final double foamGain;

  /// Exponential decay rate (`1/s`) at which foam settles back down.
  final double foamDecay;

  /// Carbonation factor in `[0, 1]` driving vertical-jolt foam-over risk.
  final double fizz;

  /// Warmth/steam intensity in `[0, 1]` for hot drinks.
  final double steam;

  /// Ordered ARGB32 color integers from top surface highlight to deep body.
  final List<int> colorStops;

  /// Short Kenyan/Swahili-flavored description shown in UI cards.
  final String flavorText;

  /// Kinematic shear diffusion coefficient (`m^2/s`).
  final double viscosity;

  /// Clear cool water baseline — clear blue tint, lively waves, zero fizz.
  static const LiquidSpec water = LiquidSpec(
    id: 'water',
    name: 'Water',
    density: 1.0,
    damping: 0.22,
    foamGain: 0.12,
    foamDecay: 1.8,
    fizz: 0.0,
    steam: 0.0,
    colorStops: <int>[0x9E9EEBFF, 0xBB44BEE8, 0xD41B84B8],
    flavorText: 'Pure Maji — lively waves and honest splashes.',
    viscosity: 0.00010,
  );

  /// Nairobi spiced milk tea — warm tan with creamy milk skin and steam.
  static const LiquidSpec chai = LiquidSpec(
    id: 'chai',
    name: 'Chai',
    density: 1.04,
    damping: 0.48,
    foamGain: 0.55,
    foamDecay: 0.85,
    fizz: 0.0,
    steam: 0.85,
    colorStops: <int>[0xFFF6E3C3, 0xFFD9A26B, 0xFF9F6331],
    flavorText: 'Tangawizi Chai — warm tan tea with creamy milk skin!',
    viscosity: 0.00022,
  );

  /// Dark carbonated soda — dark cola tint with strong fizz foam & bubbles.
  static const LiquidSpec soda = LiquidSpec(
    id: 'soda',
    name: 'Soda',
    density: 1.03,
    damping: 0.28,
    foamGain: 1.25,
    foamDecay: 0.50,
    fizz: 0.95,
    steam: 0.0,
    colorStops: <int>[0xFF7B4128, 0xFF421C10, 0xFF1F0B06],
    flavorText: 'Baridi Soda — dark fizz that foams right over if shaken!',
    viscosity: 0.00014,
  );

  /// Thick Kenyan honey tea — rich golden amber, thick-looking & forgiving.
  static const LiquidSpec honeyTea = LiquidSpec(
    id: 'honey_tea',
    name: 'Honey Tea',
    density: 1.12,
    damping: 1.15,
    foamGain: 0.35,
    foamDecay: 0.70,
    fizz: 0.0,
    steam: 0.65,
    colorStops: <int>[0xFFFFCD57, 0xFFE38E12, 0xFFA34E04],
    flavorText: 'Dawa Honey Tea — thick amber gold, slow and steady.',
    viscosity: 0.00055,
  );

  /// Seeded starter catalog of playable drinks.
  static const List<LiquidSpec> presets = <LiquidSpec>[
    water,
    chai,
    soda,
    honeyTea,
  ];
}
