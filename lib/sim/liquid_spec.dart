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
    this.initialFoamFraction = 0.0,
    this.hasPulp = false,
    this.hasCherry = false,
    this.hasMilkSkin = false,
    this.glowIntensity = 0.0,
    this.iceCubeCount = 0,
  }) : assert(density > 0.0, 'density must be positive'),
       assert(damping >= 0.0, 'damping must be non-negative'),
       assert(foamGain >= 0.0, 'foamGain must be non-negative'),
       assert(foamDecay >= 0.0, 'foamDecay must be non-negative'),
       assert(fizz >= 0.0 && fizz <= 1.0, 'fizz must be in [0, 1]'),
       assert(steam >= 0.0 && steam <= 1.0, 'steam must be in [0, 1]'),
       assert(viscosity >= 0.0, 'viscosity must be non-negative'),
       assert(
         initialFoamFraction >= 0.0 && initialFoamFraction <= 0.35,
         'initialFoamFraction must be in [0, 0.35]',
       ),
       assert(glowIntensity >= 0.0 && glowIntensity <= 1.0),
       assert(iceCubeCount >= 0 && iceCubeCount <= 6);

  /// Parses a [LiquidSpec] from `assets/data/drinks.json`.
  factory LiquidSpec.fromJson(Map<String, dynamic> json) {
    final rawStops = json['colorStops'] as List<dynamic>;
    final parsedStops = rawStops
        .map<int>(_parseColorStop)
        .toList(growable: false);
    return LiquidSpec(
      id: (json['id'] as String).trim(),
      name: (json['name'] as String).trim(),
      density: (json['density'] as num).toDouble(),
      damping: (json['damping'] as num).toDouble(),
      foamGain: (json['foamGain'] as num).toDouble(),
      foamDecay: (json['foamDecay'] as num).toDouble(),
      fizz: (json['fizz'] as num).toDouble(),
      steam: (json['steam'] as num).toDouble(),
      colorStops: parsedStops,
      flavorText: (json['flavorText'] as String).trim(),
      viscosity: json['viscosity'] != null
          ? (json['viscosity'] as num).toDouble()
          : 0.00018,
      initialFoamFraction: json['initialFoamFraction'] != null
          ? (json['initialFoamFraction'] as num).toDouble()
          : 0.0,
      hasPulp: json['hasPulp'] as bool? ?? false,
      hasCherry: json['hasCherry'] as bool? ?? false,
      hasMilkSkin: json['hasMilkSkin'] as bool? ?? false,
      glowIntensity: json['glowIntensity'] != null
          ? (json['glowIntensity'] as num).toDouble()
          : 0.0,
      iceCubeCount: (json['iceCubeCount'] as num?)?.toInt() ?? 0,
    );
  }

  static int _parseColorStop(dynamic value) {
    if (value is int) {
      return value;
    }
    final cleaned = (value as String).trim().replaceFirst('#', '').toUpperCase();
    if (cleaned.length == 6) {
      return int.parse('FF$cleaned', radix: 16);
    }
    if (cleaned.length == 8) {
      return int.parse(cleaned, radix: 16);
    }
    throw FormatException('Invalid ARGB color stop "$value"');
  }

  /// Stable machine identifier (e.g. `'water'`, `'chai'`, `'milkshake'`).
  final String id;

  /// Player-facing drink name.
  final String name;

  /// Relative fluid density (`1.0` = water, `1.4` = honey tea).
  final double density;

  /// Velocity damping & viscosity index (`0.4` potion .. `3.0` honey tea).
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

  /// Initial crown foam thickness fraction (e.g. Milkshake whipped cream).
  final double initialFoamFraction;

  /// Whether floating mango pulp specks drift inside the liquid body.
  final bool hasPulp;

  /// Whether a surface-riding cherry sits atop this drink (`Milkshake`).
  final bool hasCherry;

  /// Whether a creamy surface milk-skin highlight draws across top (`Chai`).
  final bool hasMilkSkin;

  /// Bioluminescent glow + sparkle intensity in `[0, 1]` (`Glowing Potion`).
  final double glowIntensity;

  /// Number of 1D floating ice cubes (`3..5` for `Iced Drink`, `0` otherwise).
  final int iceCubeCount;

  /// Clear cool water baseline — damping 0.8, no foam, fastest settling.
  static const LiquidSpec water = LiquidSpec(
    id: 'water',
    name: 'Water',
    density: 1.0,
    damping: 0.8,
    foamGain: 0.0,
    foamDecay: 2.0,
    fizz: 0.0,
    steam: 0.0,
    colorStops: <int>[0x9E9EEBFF, 0xBB44BEE8, 0xD41B84B8],
    flavorText: 'Pure Maji — crisp, honest splashes with zero foam excuses.',
    viscosity: 0.00010,
  );

  /// Nairobi spiced milk tea — damping 1.2, creamy milk skin foam, steam.
  static const LiquidSpec chai = LiquidSpec(
    id: 'chai',
    name: 'Chai',
    density: 1.04,
    damping: 1.2,
    foamGain: 0.55,
    foamDecay: 0.85,
    fizz: 0.0,
    steam: 0.85,
    colorStops: <int>[0xFFF6E3C3, 0xFFD9A26B, 0xFF9F6331],
    flavorText: 'Tangawizi Chai — spiced warmth with velvety milk skin.',
    viscosity: 0.00024,
    hasMilkSkin: true,
  );

  /// Cold carbonated soda — damping 0.7, fizz 0.9 (foams over after hard shakes).
  static const LiquidSpec soda = LiquidSpec(
    id: 'soda',
    name: 'Soda',
    density: 1.03,
    damping: 0.7,
    foamGain: 1.35,
    foamDecay: 0.48,
    fizz: 0.9,
    steam: 0.0,
    colorStops: <int>[0xFF7B4128, 0xFF421C10, 0xFF1F0B06],
    flavorText: 'Baridi Soda — shake it too hard and the fizz stages a mutiny!',
    viscosity: 0.00012,
  );

  /// Thick Kenyan honey tea — damping 3.0, density 1.4, lazy & slowest to settle.
  static const LiquidSpec honeyTea = LiquidSpec(
    id: 'honey_tea',
    name: 'Honey Tea',
    density: 1.4,
    damping: 3.0,
    foamGain: 0.30,
    foamDecay: 0.70,
    fizz: 0.0,
    steam: 0.65,
    colorStops: <int>[0xFFFFCD57, 0xFFE38E12, 0xFFA34E04],
    flavorText:
        'Three bees filed for overtime brewing this. Moves slower than Friday traffic on Uhuru Highway!',
    viscosity: 0.00120,
  );

  /// Coastal mango juice — damping 1.5, visual pulp specks drifting inside.
  static const LiquidSpec mangoJuice = LiquidSpec(
    id: 'mango_juice',
    name: 'Mango Juice',
    density: 1.12,
    damping: 1.5,
    foamGain: 0.35,
    foamDecay: 0.85,
    fizz: 0.0,
    steam: 0.0,
    colorStops: <int>[0xFFFFCE52, 0xFFF39C18, 0xFFD96408],
    flavorText: 'Ngong Mango Press — lush golden nectar packed with real pulp.',
    viscosity: 0.00038,
    hasPulp: true,
  );

  /// Harambee strawberry milkshake — damping 2.5, whipped cream + sliding cherry!
  static const LiquidSpec milkshake = LiquidSpec(
    id: 'milkshake',
    name: 'Milkshake',
    density: 1.24,
    damping: 2.5,
    foamGain: 0.85,
    foamDecay: 0.35,
    fizz: 0.0,
    steam: 0.0,
    colorStops: <int>[0xFFFFDDE9, 0xFFF49BB8, 0xFFD9678E],
    flavorText:
        'Wedding Berry Shake — thick whipped cream crown and a prima-donna cherry that refuses steep slopes.',
    viscosity: 0.00080,
    initialFoamFraction: 0.08,
    hasCherry: true,
  );

  /// Orbit Cafe glowing potion — damping 0.4, zero-G aura glow + sparkles.
  static const LiquidSpec glowingPotion = LiquidSpec(
    id: 'glowing_potion',
    name: 'Glowing Potion',
    density: 0.92,
    damping: 0.4,
    foamGain: 0.25,
    foamDecay: 1.40,
    fizz: 0.35,
    steam: 0.0,
    colorStops: <int>[0xFFE0FFFF, 0xFF33F2D4, 0xFF6B38FB],
    flavorText:
        'Orbit Elixir #9 — bouncy low-drag stardust that shimmers like Lake Victoria at midnight.',
    viscosity: 0.00004,
    glowIntensity: 1.0,
  );

  /// Iced citrus/tamarind cooler — 4 floating 1D ice cubes clinking off the walls.
  static const LiquidSpec icedDrink = LiquidSpec(
    id: 'iced_drink',
    name: 'Iced Drink',
    density: 1.02,
    damping: 0.56,
    foamGain: 0.10,
    foamDecay: 1.60,
    fizz: 0.15,
    steam: 0.0,
    colorStops: <int>[0xFFFFD08B, 0xFFE67824, 0xFFA63B0A],
    flavorText:
        'Ukwaju on Rocks — four rowdy ice cubes ricocheting against your glass with every bump!',
    viscosity: 0.00011,
    iceCubeCount: 4,
  );

  /// Complete built-in drink catalog (`Water`, `Chai`, `Soda`, `Honey Tea`,
  /// `Mango Juice`, `Milkshake`, `Glowing Potion`, `Iced Drink`).
  static const List<LiquidSpec> presets = <LiquidSpec>[
    water,
    chai,
    soda,
    honeyTea,
    mangoJuice,
    milkshake,
    glowingPotion,
    icedDrink,
  ];

  /// Looks up a built-in [LiquidSpec] by [id] or known alias.
  static LiquidSpec byId(String id) {
    final normalized = id.trim().toLowerCase();
    for (final spec in presets) {
      if (spec.id == normalized) {
        return spec;
      }
    }
    return switch (normalized) {
      'honeytea' => honeyTea,
      'mango' || 'mangojuice' => mangoJuice,
      'potion' || 'glowingpotion' => glowingPotion,
      'iced' || 'iceddrink' || 'iced_tea' => icedDrink,
      _ => throw FormatException('Unknown drink id "$id"'),
    };
  }
}
