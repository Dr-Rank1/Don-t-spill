/// World stage schemas, JSON parsing, and asset catalog for all 6 game worlds.
library;

import 'dart:convert';

import 'package:flutter/services.dart';

import '../sim/character_state.dart';
import '../sim/glass_shape.dart';
import '../sim/liquid_spec.dart';

/// Procedural ground surface styles rendered along the walking track.
enum GroundType {
  sidewalk,
  matatuAisle,
  gardenTurf,
  dhowDeck,
  savannahTrail,
  orbitStation;

  static GroundType parse(String raw) => switch (raw) {
    'sidewalk' => GroundType.sidewalk,
    'matatu_aisle' => GroundType.matatuAisle,
    'garden_turf' => GroundType.gardenTurf,
    'dhow_deck' => GroundType.dhowDeck,
    'savannah_trail' => GroundType.savannahTrail,
    'orbit_station' => GroundType.orbitStation,
    _ => GroundType.sidewalk,
  };
}

/// Ambient floating atmosphere particle style per world.
enum AmbientParticleType {
  dust,
  confetti,
  seaSpray,
  fireflies,
  floatingDebris;

  static AmbientParticleType parse(String raw) => switch (raw) {
    'dust' => AmbientParticleType.dust,
    'confetti' => AmbientParticleType.confetti,
    'sea_spray' => AmbientParticleType.seaSpray,
    'fireflies' => AmbientParticleType.fireflies,
    'floating_debris' => AmbientParticleType.floatingDebris,
    _ => AmbientParticleType.dust,
  };
}

/// Procedural silhouette & prop generator types used in parallax layers.
enum PropGeneratorType {
  hillSkyline,
  buildings,
  matatu,
  tents,
  acacia,
  palm,
  dhowSails,
  starsAndPlanets;

  static PropGeneratorType parse(String raw) => switch (raw) {
    'hill_skyline' => PropGeneratorType.hillSkyline,
    'buildings' => PropGeneratorType.buildings,
    'matatu' => PropGeneratorType.matatu,
    'tents' => PropGeneratorType.tents,
    'acacia' => PropGeneratorType.acacia,
    'palm' => PropGeneratorType.palm,
    'dhow_sails' => PropGeneratorType.dhowSails,
    'stars_and_planets' => PropGeneratorType.starsAndPlanets,
    _ => PropGeneratorType.hillSkyline,
  };
}

/// Parses `#RRGGBB` or `#AARRGGBB` JSON hex strings into 32-bit ARGB integers.
int parseHexArgb(String hex) {
  final cleaned = hex.trim().replaceFirst('#', '').toUpperCase();
  if (cleaned.length == 6) {
    return int.parse('FF$cleaned', radix: 16);
  }
  if (cleaned.length == 8) {
    return int.parse(cleaned, radix: 16);
  }
  throw FormatException('Invalid hex color "$hex"');
}

/// World-level sky, accent, ground, and outline palette.
class WorldPalette {
  /// Creates a world palette from parsed ARGB color values.
  const WorldPalette({
    required this.skyTopArgb,
    required this.skyBottomArgb,
    required this.celestialArgb,
    required this.accentPrimaryArgb,
    required this.accentSecondaryArgb,
    required this.groundPrimaryArgb,
    required this.groundSecondaryArgb,
    required this.inkArgb,
  });

  /// Parses palette colors from decoded JSON map.
  factory WorldPalette.fromJson(Map<String, dynamic> json) {
    return WorldPalette(
      skyTopArgb: parseHexArgb(json['skyTop'] as String),
      skyBottomArgb: parseHexArgb(json['skyBottom'] as String),
      celestialArgb: parseHexArgb(json['celestial'] as String),
      accentPrimaryArgb: parseHexArgb(json['accentPrimary'] as String),
      accentSecondaryArgb: parseHexArgb(json['accentSecondary'] as String),
      groundPrimaryArgb: parseHexArgb(json['groundPrimary'] as String),
      groundSecondaryArgb: parseHexArgb(json['groundSecondary'] as String),
      inkArgb: parseHexArgb(json['ink'] as String),
    );
  }

  final int skyTopArgb;
  final int skyBottomArgb;
  final int celestialArgb;
  final int accentPrimaryArgb;
  final int accentSecondaryArgb;
  final int groundPrimaryArgb;
  final int groundSecondaryArgb;
  final int inkArgb;
}

/// Single parallax scroll plane specification & deterministic prop generator.
class ParallaxLayerSpec {
  /// Creates a parallax layer spec.
  const ParallaxLayerSpec({
    required this.id,
    required this.scrollFactor,
    required this.tileWidth,
    required this.baseHeightFrac,
    required this.colorArgb,
    required this.windowColorArgb,
    required this.trimColorArgb,
    required this.generator,
    this.secondaryGenerator,
    required this.seed,
    required this.count,
  });

  /// Parses a parallax layer spec from JSON map.
  factory ParallaxLayerSpec.fromJson(Map<String, dynamic> json) {
    final secondary = json['secondaryGenerator'] as String?;
    return ParallaxLayerSpec(
      id: json['id'] as String,
      scrollFactor: (json['scrollFactor'] as num).toDouble(),
      tileWidth: (json['tileWidth'] as num).toDouble(),
      baseHeightFrac: (json['baseHeightFrac'] as num).toDouble(),
      colorArgb: parseHexArgb(json['colorHex'] as String),
      windowColorArgb: parseHexArgb(json['windowColorHex'] as String),
      trimColorArgb: parseHexArgb(json['trimColorHex'] as String),
      generator: PropGeneratorType.parse(json['generator'] as String),
      secondaryGenerator: secondary == null
          ? null
          : PropGeneratorType.parse(secondary),
      seed: (json['seed'] as num).toInt(),
      count: (json['count'] as num).toInt(),
    );
  }

  final String id;
  final double scrollFactor;
  final double tileWidth;
  final double baseHeightFrac;
  final int colorArgb;
  final int windowColorArgb;
  final int trimColorArgb;
  final PropGeneratorType generator;
  final PropGeneratorType? secondaryGenerator;
  final int seed;
  final int count;
}

/// Full visual & ambient stage specification loaded from `assets/worlds/<id>.json`.
class WorldSpec {
  /// Creates a world stage specification.
  const WorldSpec({
    required this.id,
    required this.worldNumber,
    required this.name,
    required this.subtitle,
    required this.defaultDrink,
    required this.defaultShape,
    required this.defaultCustomer,
    required this.groundType,
    required this.ambientParticle,
    required this.palette,
    required this.layers,
  });

  /// Parses a [WorldSpec] from a JSON map.
  factory WorldSpec.fromJson(Map<String, dynamic> json) {
    final drinkId = json['defaultDrinkId'] as String? ?? 'chai';
    final shapeName = json['defaultShapeId'] as String? ?? 'tumbler';
    final custName = json['defaultCustomer'] as String? ?? 'patientMzee';

    final drink = LiquidSpec.presets.firstWhere(
      (d) => d.id == drinkId,
      orElse: () => LiquidSpec.chai,
    );
    final shape = GlassShape.values.firstWhere(
      (s) => s.name == shapeName,
      orElse: () => GlassShape.tumbler,
    );
    final customer = CustomerArchetype.values.firstWhere(
      (c) => c.name == custName,
      orElse: () => CustomerArchetype.patientMzee,
    );

    final rawLayers = json['layers'] as List<dynamic>;
    final layers = rawLayers
        .map((e) => ParallaxLayerSpec.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);

    return WorldSpec(
      id: json['id'] as String,
      worldNumber: (json['worldNumber'] as num).toInt(),
      name: json['name'] as String,
      subtitle: json['subtitle'] as String,
      defaultDrink: drink,
      defaultShape: shape,
      defaultCustomer: customer,
      groundType: GroundType.parse(json['groundType'] as String),
      ambientParticle: AmbientParticleType.parse(
        json['ambientParticle'] as String,
      ),
      palette: WorldPalette.fromJson(json['palette'] as Map<String, dynamic>),
      layers: layers,
    );
  }

  /// Parses a [WorldSpec] directly from a JSON string.
  factory WorldSpec.fromJsonString(String rawJson) {
    return WorldSpec.fromJson(jsonDecode(rawJson) as Map<String, dynamic>);
  }

  final String id;
  final int worldNumber;
  final String name;
  final String subtitle;
  final LiquidSpec defaultDrink;
  final GlassShape defaultShape;
  final CustomerArchetype defaultCustomer;
  final GroundType groundType;
  final AmbientParticleType ambientParticle;
  final WorldPalette palette;
  final List<ParallaxLayerSpec> layers;
}

/// Asset catalog loader for the 6 worlds under `assets/worlds/<id>.json`.
abstract final class WorldCatalog {
  /// Ordered canonical world asset IDs matching [GAME_BIBLE.md].
  static const List<String> worldIds = <String>[
    'mama_chai_stall',
    'matatu_ride',
    'harambee_wedding',
    'lamu_dhow',
    'mara_sundowner',
    'orbit_cafe',
  ];

  /// Returns asset bundle path for world [id].
  static String assetPath(String id) => 'assets/worlds/$id.json';

  /// Loads and parses a single world JSON file via [bundle] (or [rootBundle]).
  static Future<WorldSpec> loadWorld(
    String id, {
    AssetBundle? bundle,
  }) async {
    final src = bundle ?? rootBundle;
    final jsonStr = await src.loadString(assetPath(id));
    return WorldSpec.fromJsonString(jsonStr);
  }

  /// Loads all 6 worlds in chapter order via [bundle] (or [rootBundle]).
  static Future<List<WorldSpec>> loadAll({AssetBundle? bundle}) async {
    final result = <WorldSpec>[];
    for (final id in worldIds) {
      result.add(await loadWorld(id, bundle: bundle));
    }
    return List<WorldSpec>.unmodifiable(result);
  }
}
