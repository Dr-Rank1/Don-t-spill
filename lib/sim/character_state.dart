/// Pure-Dart character expression, outfit skin, and customer reaction models.
library;

/// Facial expression states for Baraka driven by liquid slosh & rim danger.
enum WaiterExpression {
  /// Balanced glass and calm slosh (`sloshEnergy < 0.42 && nearRimRatio < 0.72`).
  calm,

  /// High slosh or approaching rim (`wide eyes + brow tension + sweat drop`).
  strain,

  /// Liquid right at rim spill limit or actively spilling (`nearRimRatio >= 0.94`).
  oops;

  /// Resolves Baraka's facial expression from current [LiquidSim] telemetry.
  static WaiterExpression fromTelemetry({
    required double sloshEnergy,
    required double nearRimRatio,
    required double remainingFraction,
  }) {
    if (remainingFraction <= 0.02 || nearRimRatio >= 0.94) {
      return WaiterExpression.oops;
    }
    if (nearRimRatio >= 0.72 || sloshEnergy >= 0.42) {
      return WaiterExpression.strain;
    }
    return WaiterExpression.calm;
  }
}

/// Pure color parameterization for Baraka's waiter outfit skins.
class WaiterOutfitSkin {
  /// Creates an outfit palette using ARGB hex colors.
  const WaiterOutfitSkin({
    required this.id,
    required this.name,
    required this.capArgb,
    required this.shirtArgb,
    required this.apronArgb,
    required this.bowtieArgb,
    required this.trouserArgb,
    required this.trayArgb,
    required this.accentArgb,
  });

  /// Skin identifier.
  final String id;

  /// Display name.
  final String name;

  /// Waiter cap & crown color.
  final int capArgb;

  /// Shirt body & sleeves color.
  final int shirtArgb;

  /// Apron bib & waist skirt color.
  final int apronArgb;

  /// Bowtie fill color.
  final int bowtieArgb;

  /// Trousers/legs color.
  final int trouserArgb;

  /// Default calm tray color.
  final int trayArgb;

  /// Pocket/trim accent color.
  final int accentArgb;

  /// Classic warm-gold Nairobi waiter outfit.
  static const WaiterOutfitSkin classicChai = WaiterOutfitSkin(
    id: 'classic_chai',
    name: 'Classic Chai',
    capArgb: 0xFFFFFDF7,
    shirtArgb: 0xFFFFF5DC,
    apronArgb: 0xFFFFFFFF,
    bowtieArgb: 0xFFE85D3F,
    trouserArgb: 0xFF33303B,
    trayArgb: 0xFF169E8E,
    accentArgb: 0xFFF4A922,
  );

  /// Swahili coast Lamu teal & cream outfit.
  static const WaiterOutfitSkin coastalLamu = WaiterOutfitSkin(
    id: 'coastal_lamu',
    name: 'Lamu Teal',
    capArgb: 0xFF169E8E,
    shirtArgb: 0xFFDFF8F4,
    apronArgb: 0xFFFFFDF7,
    bowtieArgb: 0xFFF4A922,
    trouserArgb: 0xFF284B59,
    trayArgb: 0xFFF4A922,
    accentArgb: 0xFF169E8E,
  );

  /// Harambee celebratory gold-and-coral formal wear.
  static const WaiterOutfitSkin harambeeGold = WaiterOutfitSkin(
    id: 'harambee_gold',
    name: 'Harambee Gold',
    capArgb: 0xFFF4A922,
    shirtArgb: 0xFFFFF7E6,
    apronArgb: 0xFF169E8E,
    bowtieArgb: 0xFFE85D3F,
    trouserArgb: 0xFF3E2D24,
    trayArgb: 0xFFE85D3F,
    accentArgb: 0xFFFFD87D,
  );

  /// Orbit Cafe futuristic indigo & neon-mint livery.
  static const WaiterOutfitSkin orbitLounge = WaiterOutfitSkin(
    id: 'orbit_lounge',
    name: 'Orbit Livery',
    capArgb: 0xFF2E4063,
    shirtArgb: 0xFFE4F7FF,
    apronArgb: 0xFF52E5D5,
    bowtieArgb: 0xFFF4A922,
    trouserArgb: 0xFF1F2A44,
    trayArgb: 0xFF52E5D5,
    accentArgb: 0xFFF4A922,
  );

  /// Ordered skin presets for UI/gallery cycling.
  static const List<WaiterOutfitSkin> presets = <WaiterOutfitSkin>[
    classicChai,
    coastalLamu,
    harambeeGold,
    orbitLounge,
  ];
}

/// Six procedural blob-style customer personalities waiting at delivery tables.
enum CustomerArchetype {
  /// Gentle elderly regular with round spectacles and kofia.
  patientMzee,

  /// High-energy motorbike courier with hi-vis vest and helmet visor.
  impatientBoda,

  /// Glamorous wedding guest wearing a pearl tiara & bridal veil.
  divaBride,

  /// Wide-eyed youngster wearing a sideways cap and striped tee.
  hungryKid,

  /// Eagle-eyed matriarch in bright Kitenge headwrap and square specs.
  strictAuntie,

  /// Camera-toting traveler in a wide safari sunhat.
  curiousTourist;

  /// Display title shown in UI and galleries.
  String get displayName => switch (this) {
    CustomerArchetype.patientMzee => 'Patient Mzee',
    CustomerArchetype.impatientBoda => 'Impatient Boda Rider',
    CustomerArchetype.divaBride => 'Diva Bride',
    CustomerArchetype.hungryKid => 'Hungry Kid',
    CustomerArchetype.strictAuntie => 'Strict Auntie',
    CustomerArchetype.curiousTourist => 'Curious Tourist',
  };

  /// Characteristic accent color ARGB for clothing/accessories.
  int get accentArgb => switch (this) {
    CustomerArchetype.patientMzee => 0xFFF4A922,
    CustomerArchetype.impatientBoda => 0xFF8CE038,
    CustomerArchetype.divaBride => 0xFFFFC2D4,
    CustomerArchetype.hungryKid => 0xFF42A5F5,
    CustomerArchetype.strictAuntie => 0xFFE85D3F,
    CustomerArchetype.curiousTourist => 0xFF169E8E,
  };

  /// Body shirt tunic color ARGB.
  int get tunicArgb => switch (this) {
    CustomerArchetype.patientMzee => 0xFFFFF1CF,
    CustomerArchetype.impatientBoda => 0xFF2B6777,
    CustomerArchetype.divaBride => 0xFFFFFDF9,
    CustomerArchetype.hungryKid => 0xFFFFD87D,
    CustomerArchetype.strictAuntie => 0xFFA23E6D,
    CustomerArchetype.curiousTourist => 0xFFE8D5B0,
  };

  /// Warm Kenyan/Swahili flavor caption for the customer's [CustomerReaction].
  String reactionLine(CustomerReaction reaction) => switch ((this, reaction)) {
    (_, CustomerReaction.delighted) => 'Safi sana! Full cup!',
    (_, CustomerReaction.fine) => 'Asante, Baraka!',
    (_, CustomerReaction.concerned) => 'Si mbaya... careful!',
    (_, CustomerReaction.disappointed) => 'Eish, half a cup?',
    (_, CustomerReaction.furious) => 'Pole! Empty glass!!',
  };
}

/// Customer mood reaction computed strictly from delivered liquid percentage.
enum CustomerReaction {
  /// Remaining liquid >= 95%.
  delighted,

  /// Remaining liquid in [80%, 95%).
  fine,

  /// Remaining liquid in [50%, 80%).
  concerned,

  /// Remaining liquid in [20%, 50%).
  disappointed,

  /// Remaining liquid < 20%.
  furious;

  /// Human-readable label for debug galleries & HUD badges.
  String get label => switch (this) {
    CustomerReaction.delighted => 'Delighted (95%+)',
    CustomerReaction.fine => 'Fine (80%+)',
    CustomerReaction.concerned => 'Borderline (50–79%)',
    CustomerReaction.disappointed => 'Disappointed (<50%)',
    CustomerReaction.furious => 'Furious (<20%)',
  };

  /// Maps remaining fraction in `[0, 1]` to a [CustomerReaction].
  static CustomerReaction fromRemainingFraction(double remainingFraction) {
    final pct = remainingFraction.isFinite ? remainingFraction : 0.0;
    if (pct >= 0.95) {
      return CustomerReaction.delighted;
    }
    if (pct >= 0.80) {
      return CustomerReaction.fine;
    }
    if (pct >= 0.50) {
      return CustomerReaction.concerned;
    }
    if (pct >= 0.20) {
      return CustomerReaction.disappointed;
    }
    return CustomerReaction.furious;
  }
}
