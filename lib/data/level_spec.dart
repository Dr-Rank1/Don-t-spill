/// Level JSON schemas, canonical ID aliases, strict validation, and asset catalog.
library;

import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/config.dart';
import '../sim/character_state.dart';
import '../sim/glass_shape.dart';
import '../sim/hazards.dart';
import '../sim/liquid_spec.dart';

/// Exception thrown when a level JSON fails schema or gameplay validation.
class LevelValidationException implements Exception {
  /// Creates a validation exception listing all actionable failure messages.
  LevelValidationException(this.levelId, this.errors);

  final String levelId;
  final List<String> errors;

  @override
  String toString() =>
      'LevelValidationException($levelId): ${errors.join(' | ')}';
}

/// Playable stage level specification parsed from `assets/levels/<id>.json`
/// or generated procedurally for Endless / Daily runs.
class LevelSpec {
  /// Creates a level specification.
  const LevelSpec({
    required this.id,
    required this.worldId,
    required this.drink,
    required this.cup,
    required this.fill,
    required this.lengthMeters,
    required this.baseSpeed,
    required this.starThresholds,
    required this.customer,
    required this.events,
    this.title,
    this.subtitle,
    this.ambientFatigueStrength = 0.0,
    this.isBoss = false,
    this.specialOrderDrinkId,
    this.allowDrinkChoice = true,
    this.cupCount = 1,
  });

  /// Parses JSON map into [LevelSpec]. Throws [FormatException] or
  /// [LevelValidationException] on malformed fields.
  factory LevelSpec.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String?)?.trim() ?? '';
    final worldRaw = (json['world'] as String?)?.trim() ?? '';
    final drinkRaw = (json['drink'] as String?)?.trim() ?? '';
    final cupRaw = (json['cup'] as String?)?.trim() ?? '';
    final custRaw = (json['customer'] as String?)?.trim() ?? 'patient_mzee';
    final specialOrderRaw = (json['specialOrder'] as String?)?.trim();

    final worldId = resolveWorldId(worldRaw);
    final drink = resolveDrink(drinkRaw);
    final cup = resolveCup(cupRaw);
    final customer = resolveCustomer(custRaw);
    final specialOrderDrinkId =
        (specialOrderRaw != null && specialOrderRaw.isNotEmpty)
        ? resolveDrink(specialOrderRaw).id
        : null;

    final fill = (json['fill'] as num).toDouble();
    final lengthMeters = (json['lengthMeters'] as num).toDouble();
    final baseSpeed = (json['baseSpeed'] as num).toDouble();
    final rawThresholds = json['starThresholds'] as List<dynamic>;
    final starThresholds = rawThresholds
        .map((e) => (e as num).toDouble())
        .toList(growable: false);

    final rawEvents = (json['events'] as List<dynamic>?) ?? const <dynamic>[];
    final events = rawEvents
        .map((e) => HazardEventSpec.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);

    final spec = LevelSpec(
      id: id,
      worldId: worldId,
      drink: drink,
      cup: cup,
      fill: fill,
      lengthMeters: lengthMeters,
      baseSpeed: baseSpeed,
      starThresholds: starThresholds,
      customer: customer,
      events: events,
      title: json['title'] as String?,
      subtitle: json['subtitle'] as String?,
      ambientFatigueStrength: json['fatigueStrength'] != null
          ? (json['fatigueStrength'] as num).toDouble()
          : 0.0,
      isBoss: json['isBoss'] as bool? ?? false,
      specialOrderDrinkId: specialOrderDrinkId,
      allowDrinkChoice: json['allowDrinkChoice'] as bool? ?? true,
      cupCount: (json['cupCount'] as num?)?.toInt() ?? 1,
    );

    LevelValidator.assertValid(spec);
    return spec;
  }

  /// Parses and validates a [LevelSpec] from raw JSON text.
  factory LevelSpec.fromJsonString(String rawJson) {
    return LevelSpec.fromJson(jsonDecode(rawJson) as Map<String, dynamic>);
  }

  final String id;
  final String worldId;
  final LiquidSpec drink;
  final GlassShape cup;
  final double fill;
  final double lengthMeters;
  final double baseSpeed;
  final List<double> starThresholds;
  final CustomerArchetype customer;
  final List<HazardEventSpec> events;
  final String? title;
  final String? subtitle;
  final double ambientFatigueStrength;
  final bool isBoss;

  /// Optional customer special-order drink id rewarding `+20%` tips if chosen.
  final String? specialOrderDrinkId;

  /// Whether player may freely swap among unlocked drinks before starting.
  final bool allowDrinkChoice;

  /// Explicit cup count configured for this shift (`3` on Tray of Three).
  final int cupCount;

  /// Effective cup count carried on Baraka's tray (`3` on `w3_l06` / Tray of Three).
  int get effectiveCupCount => cupCount > 1 ? cupCount : (id == 'w3_l06' ? 3 : 1);

  /// True when this level carries multiple independent glasses on one tray.
  bool get isTrayOfThree => effectiveCupCount >= 3;

  /// Resolves display title falling back to formatted [id].
  String get displayTitle => title ?? id.toUpperCase();

  /// Effective Special Order [LiquidSpec] if requested by this level.
  LiquidSpec? get specialOrderDrink => specialOrderDrinkId != null
      ? LiquidSpec.byId(specialOrderDrinkId!)
      : null;

  /// Resolves world ID aliases cleanly (`nairobi_chai` -> `mama_chai_stall`, etc.).
  static String resolveWorldId(String raw) => switch (raw.toLowerCase()) {
    'nairobi_chai' || 'mama_chai_stall' || 'world_1' => 'mama_chai_stall',
    'matatu_ride' || 'matatu' || 'world_2' => 'matatu_ride',
    'harambee_wedding' || 'wedding' || 'world_3' => 'harambee_wedding',
    'lamu_dhow' || 'dhow' || 'world_4' => 'lamu_dhow',
    'mara_sundowner' || 'mara' || 'world_5' => 'mara_sundowner',
    'orbit_cafe' || 'orbit' || 'world_6' => 'orbit_cafe',
    _ => throw FormatException('Unknown world id "$raw"'),
  };

  /// Resolves all 8 drinks (`water`, `chai`, `soda`, `honey_tea`, `mango_juice`,
  /// `milkshake`, `glowing_potion`, `iced_drink`) and known aliases.
  static LiquidSpec resolveDrink(String raw) => LiquidSpec.byId(raw);

  /// Resolves all 5 cup silhouettes (`tumbler`, `mug`, `tall_glass`, `wide_bowl`,
  /// `lidded_paper_cup` / `paper_cup`).
  static GlassShape resolveCup(String raw) => GlassShapeSpec.shapeFromId(raw);

  /// Resolves customer names cleanly (`patient_mzee` -> `CustomerArchetype.patientMzee`).
  static CustomerArchetype resolveCustomer(String raw) =>
      switch (raw.toLowerCase()) {
        'patient_mzee' || 'patientmzee' => CustomerArchetype.patientMzee,
        'impatient_boda' || 'impatientboda' => CustomerArchetype.impatientBoda,
        'diva_bride' || 'divabride' => CustomerArchetype.divaBride,
        'hungry_kid' || 'hungrykid' => CustomerArchetype.hungryKid,
        'strict_auntie' || 'strictauntie' => CustomerArchetype.strictAuntie,
        'curious_tourist' || 'curioustourist' => CustomerArchetype.curiousTourist,
        _ => throw FormatException('Unknown customer archetype "$raw"'),
      };
}

/// Validates [LevelSpec] constraints with human-readable error diagnostics.
abstract final class LevelValidator {
  /// Validates [spec] and returns a list of error strings (empty if valid).
  static List<String> validate(LevelSpec spec) {
    final errors = <String>[];

    if (spec.id.isEmpty) {
      errors.add('Level id must be non-empty.');
    }
    if (!spec.fill.isFinite || spec.fill <= 0.20 || spec.fill > 0.95) {
      errors.add('Initial fill (${spec.fill}) must be in (0.20, 0.95].');
    }
    if (!spec.lengthMeters.isFinite ||
        spec.lengthMeters < 15.0 ||
        spec.lengthMeters > 300.0) {
      errors.add(
        'lengthMeters (${spec.lengthMeters}) must be between 15 and 300 m.',
      );
    }
    if (!spec.baseSpeed.isFinite ||
        spec.baseSpeed < 0.5 ||
        spec.baseSpeed > 2.0) {
      errors.add('baseSpeed (${spec.baseSpeed}) must be within [0.5, 2.0].');
    }
    if (spec.starThresholds.length != 3) {
      errors.add(
        'starThresholds must contain exactly 3 ascending entries (got ${spec.starThresholds.length}).',
      );
    } else {
      final t1 = spec.starThresholds[0];
      final t2 = spec.starThresholds[1];
      final t3 = spec.starThresholds[2];
      if (!(t1 > 0.0 && t1 < t2 && t2 < t3 && t3 <= 1.0)) {
        errors.add(
          'starThresholds [$t1, $t2, $t3] must be strictly ascending inside (0, 1.0].',
        );
      }
    }

    final minTelegraphMeters =
        LevelConfig.minTelegraphLeadSeconds *
        spec.baseSpeed *
        PaceConfig.baseWalkSpeedMetersPerSec;

    var prevAt = -1.0;
    for (var i = 0; i < spec.events.length; i++) {
      final e = spec.events[i];
      if (!e.atMeters.isFinite ||
          e.atMeters < 1.0 ||
          e.atMeters >= spec.lengthMeters - 1.0) {
        errors.add(
          'Event[$i] (${e.type.jsonName}) at=${e.atMeters} must lie in [1.0, ${spec.lengthMeters - 1.0}).',
        );
      }
      if (e.atMeters < prevAt) {
        errors.add(
          'Event[$i] (${e.type.jsonName}) at=${e.atMeters} is out of order (previous was $prevAt).',
        );
      }
      prevAt = e.atMeters;

      if (e.type != HazardType.restStop &&
          (!e.magnitude.isFinite || e.magnitude <= 0.0 || e.magnitude > 2.0)) {
        errors.add(
          'Event[$i] (${e.type.jsonName}) magnitude=${e.magnitude} must be in (0, 2.0].',
        );
      }
      if (e.effectiveDuration < 0.0 || !e.effectiveDuration.isFinite) {
        errors.add(
          'Event[$i] (${e.type.jsonName}) duration=${e.effectiveDuration} must be >= 0.',
        );
      }
      if (e.direction != -1 && e.direction != 0 && e.direction != 1) {
        errors.add(
          'Event[$i] (${e.type.jsonName}) dir=${e.direction} must be -1, 0, or 1.',
        );
      }
      if (e.effectiveTelegraphDistance < minTelegraphMeters - 1e-6) {
        errors.add(
          'Event[$i] (${e.type.jsonName}) telegraphDistance=${e.effectiveTelegraphDistance.toStringAsFixed(2)} m '
          'provides < 1.2 s warning at baseSpeed ${spec.baseSpeed}x (need >= ${minTelegraphMeters.toStringAsFixed(2)} m).',
        );
      }
      if (e.type == HazardType.waveRoll &&
          (e.periodSeconds < 3.0 || e.periodSeconds > 5.0)) {
        errors.add(
          'Event[$i] wave_roll period=${e.periodSeconds} must be between 3.0 and 5.0 s.',
        );
      }
    }

    return errors;
  }

  /// Throws [LevelValidationException] if [spec] contains any validation error.
  static void assertValid(LevelSpec spec) {
    final errors = validate(spec);
    if (errors.isNotEmpty) {
      throw LevelValidationException(
        spec.id.isEmpty ? '<unnamed>' : spec.id,
        errors,
      );
    }
  }
}

/// Asset catalog loading and validating all authored campaign levels (`w1_l01..w3_l06`).
abstract final class LevelCatalog {
  /// Ordered campaign level IDs across Worlds 1, 2, and 3 (18 levels total).
  static const List<String> levelIds = <String>[
    'w1_l01',
    'w1_l02',
    'w1_l03',
    'w1_l04',
    'w1_l05',
    'w1_l06',
    'w2_l01',
    'w2_l02',
    'w2_l03',
    'w2_l04',
    'w2_l05',
    'w2_l06',
    'w3_l01',
    'w3_l02',
    'w3_l03',
    'w3_l04',
    'w3_l05',
    'w3_l06',
    'w4_l06',
    'w5_l06',
    'w6_l06',
  ];

  /// Returns asset path for level [id].
  static String assetPath(String id) => 'assets/levels/$id.json';

  /// Loads and validates a single level from `assets/levels/<id>.json`.
  static Future<LevelSpec> loadLevel(
    String id, {
    AssetBundle? bundle,
  }) async {
    final src = bundle ?? rootBundle;
    final raw = await src.loadString(assetPath(id));
    return LevelSpec.fromJsonString(raw);
  }

  /// Loads and validates all 12 campaign levels in order.
  static Future<List<LevelSpec>> loadAll({AssetBundle? bundle}) async {
    final result = <LevelSpec>[];
    for (final id in levelIds) {
      result.add(await loadLevel(id, bundle: bundle));
    }
    return List<LevelSpec>.unmodifiable(result);
  }
}
