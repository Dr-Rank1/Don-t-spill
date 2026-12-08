/// Pure-Dart one-use pre-level perk definitions.
library;

import '../core/config.dart';

/// Selectable one-use perk carried into a level from the Pre-Level Order Card.
enum PerkType {
  /// No perk equipped.
  none,

  /// Triggers 2.0 s of bullet-time slow motion (`0.42x`) on activation.
  steadyHands,

  /// Absorbs the first spill burst up to 5% of glass fill automatically.
  coaster,

  /// Flattens active foam and cuts new foam/fizz generation by 90% for 8 s.
  antiFoamPill,
}

/// Metadata describing each [PerkType] for shop catalogs, HUD, and tests.
class PerkSpec {
  /// Creates a perk specification.
  const PerkSpec({
    required this.id,
    required this.type,
    required this.name,
    required this.description,
    this.durationSeconds = 0.0,
    this.maxAbsorbFraction = 0.0,
  });

  /// Stable JSON key matching `assets/data/shop.json`.
  final String id;

  /// Enum identifier.
  final PerkType type;

  /// Player-facing title.
  final String name;

  /// Concise UI explanation.
  final String description;

  /// Active effect duration in seconds (for timed perks).
  final double durationSeconds;

  /// Max spill volume fraction absorbed (for `Coaster`).
  final double maxAbsorbFraction;

  static const PerkSpec none = PerkSpec(
    id: 'none',
    type: PerkType.none,
    name: 'No Perk',
    description: 'Pure wrist skill — no assist gadgets.',
  );

  static const PerkSpec steadyHands = PerkSpec(
    id: 'steady_hands',
    type: PerkType.steadyHands,
    name: 'Steady Hands',
    description: '2 s focus slow-mo (0.42x) to thread chaotic hazards cleanly.',
    durationSeconds: DrinkVarietyConfig.steadyHandsDurationSeconds,
  );

  static const PerkSpec coaster = PerkSpec(
    id: 'coaster',
    type: PerkType.coaster,
    name: 'Coaster',
    description: 'Automatically absorbs one spill event up to 5% fill.',
    maxAbsorbFraction: DrinkVarietyConfig.coasterMaxAbsorbFraction,
  );

  static const PerkSpec antiFoamPill = PerkSpec(
    id: 'anti_foam_pill',
    type: PerkType.antiFoamPill,
    name: 'Anti-Foam Pill',
    description: 'Dissolves foam instantly and calms fizz for 8 s.',
    durationSeconds: DrinkVarietyConfig.antiFoamDurationSeconds,
  );

  /// All selectable perk entries including `None`.
  static const List<PerkSpec> all = <PerkSpec>[
    none,
    steadyHands,
    coaster,
    antiFoamPill,
  ];

  /// Looks up [PerkSpec] by [PerkType].
  static PerkSpec forType(PerkType type) => switch (type) {
    PerkType.none => none,
    PerkType.steadyHands => steadyHands,
    PerkType.coaster => coaster,
    PerkType.antiFoamPill => antiFoamPill,
  };

  /// Parses [PerkType] from string id.
  static PerkType typeFromId(String raw) => switch (raw.trim().toLowerCase()) {
    'none' || '' => PerkType.none,
    'steady_hands' || 'steadyhands' => PerkType.steadyHands,
    'coaster' => PerkType.coaster,
    'anti_foam_pill' || 'antifoampill' || 'anti_foam' => PerkType.antiFoamPill,
    _ => throw FormatException('Unknown perk id "$raw"'),
  };
}
