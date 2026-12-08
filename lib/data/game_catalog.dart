/// Asset catalog loading and validation for `assets/data/drinks.json`,
/// `assets/data/cups.json`, and `assets/data/shop.json`.
library;

import 'dart:convert';

import 'package:flutter/services.dart';

import '../sim/glass_shape.dart';
import '../sim/liquid_spec.dart';
import '../sim/perk_spec.dart';
import '../sim/tray_spec.dart';

/// Item category inside `assets/data/shop.json`.
enum ShopCategory {
  drink,
  cup,
  tray,
  perk;

  static ShopCategory parse(String raw) => switch (raw.trim().toLowerCase()) {
    'drink' => ShopCategory.drink,
    'cup' => ShopCategory.cup,
    'tray' => ShopCategory.tray,
    'perk' => ShopCategory.perk,
    _ => throw FormatException('Unknown shop category "$raw"'),
  };
}

/// Shop & unlock requirement entry loaded from `assets/data/shop.json`.
class ShopItemSpec {
  /// Creates an immutable shop entry.
  const ShopItemSpec({
    required this.id,
    required this.category,
    required this.name,
    required this.description,
    required this.costTips,
    required this.requiredStars,
    required this.defaultUnlocked,
    this.traySpec,
    this.perkSpec,
  });

  /// Parses an entry from `assets/data/shop.json`.
  factory ShopItemSpec.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String).trim();
    final category = ShopCategory.parse(json['category'] as String);
    final name = (json['name'] as String).trim();
    final description = (json['description'] as String).trim();
    final costTips = (json['costTips'] as num).toInt();
    final requiredStars = (json['requiredStars'] as num).toInt();
    final defaultUnlocked = json['defaultUnlocked'] as bool? ?? false;

    TraySpec? tray;
    if (category == ShopCategory.tray) {
      tray = TraySpec(
        id: id,
        name: name,
        description: description,
        disturbanceGainMultiplier:
            (json['disturbanceGainMultiplier'] as num?)?.toDouble() ?? 1.0,
        inertiaMultiplier:
            (json['inertiaMultiplier'] as num?)?.toDouble() ?? 1.0,
        colorArgb: json['colorHex'] != null
            ? _parseHex(json['colorHex'] as String)
            : TraySpec.byId(id).colorArgb,
        accentArgb: json['accentHex'] != null
            ? _parseHex(json['accentHex'] as String)
            : TraySpec.byId(id).accentArgb,
        hasGripPattern: json['hasGripPattern'] as bool? ?? false,
        hasOrnateRim: json['hasOrnateRim'] as bool? ?? false,
        hasDuckProp: json['hasDuckProp'] as bool? ?? false,
      );
    }

    PerkSpec? perk;
    if (category == ShopCategory.perk) {
      final type = PerkSpec.typeFromId(id);
      final base = PerkSpec.forType(type);
      perk = PerkSpec(
        id: id,
        type: type,
        name: name,
        description: description,
        durationSeconds:
            (json['durationSeconds'] as num?)?.toDouble() ??
            base.durationSeconds,
        maxAbsorbFraction:
            (json['maxAbsorbFraction'] as num?)?.toDouble() ??
            base.maxAbsorbFraction,
      );
    }

    return ShopItemSpec(
      id: id,
      category: category,
      name: name,
      description: description,
      costTips: costTips,
      requiredStars: requiredStars,
      defaultUnlocked: defaultUnlocked,
      traySpec: tray,
      perkSpec: perk,
    );
  }

  static int _parseHex(String hex) {
    final cleaned = hex.trim().replaceFirst('#', '').toUpperCase();
    if (cleaned.length == 6) {
      return int.parse('FF$cleaned', radix: 16);
    }
    if (cleaned.length == 8) {
      return int.parse(cleaned, radix: 16);
    }
    throw FormatException('Invalid ARGB hex "$hex"');
  }

  final String id;
  final ShopCategory category;
  final String name;
  final String description;
  final int costTips;
  final int requiredStars;
  final bool defaultUnlocked;
  final TraySpec? traySpec;
  final PerkSpec? perkSpec;
}

/// Complete parsed contents of `drinks.json`, `cups.json`, and `shop.json`.
class GameContentCatalog {
  /// Creates a loaded game catalog.
  const GameContentCatalog({
    required this.drinks,
    required this.cups,
    required this.shopItems,
    required this.trays,
  });

  /// Synchronous built-in defaults used before async JSON loading or in unit tests.
  factory GameContentCatalog.builtIn() {
    return GameContentCatalog(
      drinks: LiquidSpec.presets,
      cups: GlassShapeSpec.all,
      trays: TraySpec.presets,
      shopItems: <ShopItemSpec>[
        for (final d in LiquidSpec.presets)
          ShopItemSpec(
            id: d.id,
            category: ShopCategory.drink,
            name: d.name,
            description: d.flavorText,
            costTips: (d.id == 'water' || d.id == 'chai') ? 0 : 80,
            requiredStars: (d.id == 'water' || d.id == 'chai') ? 0 : 3,
            defaultUnlocked: d.id == 'water' || d.id == 'chai',
          ),
        for (final c in GlassShapeSpec.all)
          ShopItemSpec(
            id: c.id,
            category: ShopCategory.cup,
            name: c.name,
            description: c.flavorText,
            costTips: c.id == 'tumbler' ? 0 : 75,
            requiredStars: c.id == 'tumbler' ? 0 : 2,
            defaultUnlocked: c.id == 'tumbler',
          ),
        for (final t in TraySpec.presets)
          ShopItemSpec(
            id: t.id,
            category: ShopCategory.tray,
            name: t.name,
            description: t.description,
            costTips: t.id == 'standard' ? 0 : 120,
            requiredStars: t.id == 'standard' ? 0 : 6,
            defaultUnlocked: t.id == 'standard',
            traySpec: t,
          ),
        for (final p in PerkSpec.all.where((p) => p.type != PerkType.none))
          ShopItemSpec(
            id: p.id,
            category: ShopCategory.perk,
            name: p.name,
            description: p.description,
            costTips: p.type == PerkType.steadyHands ? 40 : 75,
            requiredStars: p.type == PerkType.steadyHands ? 0 : 3,
            defaultUnlocked: p.type == PerkType.steadyHands,
            perkSpec: p,
          ),
      ],
    );
  }

  final List<LiquidSpec> drinks;
  final List<GlassShapeSpec> cups;
  final List<ShopItemSpec> shopItems;
  final List<TraySpec> trays;

  /// Resolves a drink spec by ID (falls back to built-in aliases).
  LiquidSpec drinkById(String id) {
    final norm = id.trim().toLowerCase();
    for (final d in drinks) {
      if (d.id == norm) {
        return d;
      }
    }
    return LiquidSpec.byId(id);
  }

  /// Resolves a cup spec by [GlassShape].
  GlassShapeSpec cupForShape(GlassShape shape) {
    for (final c in cups) {
      if (c.shape == shape) {
        return c;
      }
    }
    return GlassShapeSpec.forShape(shape);
  }

  /// Resolves a tray spec by ID.
  TraySpec trayById(String id) {
    final norm = id.trim().toLowerCase();
    for (final t in trays) {
      if (t.id == norm) {
        return t;
      }
    }
    return TraySpec.byId(id);
  }

  /// Looks up matching shop entry for [id] and [category].
  ShopItemSpec? shopItemFor(ShopCategory category, String id) {
    for (final item in shopItems) {
      if (item.category == category && item.id == id) {
        return item;
      }
    }
    return null;
  }
}

/// Asset loader for `assets/data/drinks.json`, `assets/data/cups.json`, and
/// `assets/data/shop.json`.
abstract final class GameCatalogLoader {
  static const String drinksAssetPath = 'assets/data/drinks.json';
  static const String cupsAssetPath = 'assets/data/cups.json';
  static const String shopAssetPath = 'assets/data/shop.json';

  /// Loads and validates `assets/data/drinks.json`.
  static Future<List<LiquidSpec>> loadDrinks({AssetBundle? bundle}) async {
    final src = bundle ?? rootBundle;
    final raw = await src.loadString(drinksAssetPath);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final list = decoded['drinks'] as List<dynamic>;
    final result = list
        .map((e) => LiquidSpec.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    if (result.isEmpty) {
      throw const FormatException('drinks.json must contain at least one drink.');
    }
    return List<LiquidSpec>.unmodifiable(result);
  }

  /// Loads and validates `assets/data/cups.json`.
  static Future<List<GlassShapeSpec>> loadCups({AssetBundle? bundle}) async {
    final src = bundle ?? rootBundle;
    final raw = await src.loadString(cupsAssetPath);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final list = decoded['cups'] as List<dynamic>;
    final result = list
        .map((e) => GlassShapeSpec.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    if (result.isEmpty) {
      throw const FormatException('cups.json must contain at least one cup.');
    }
    return List<GlassShapeSpec>.unmodifiable(result);
  }

  /// Loads and validates `assets/data/shop.json`.
  static Future<List<ShopItemSpec>> loadShop({AssetBundle? bundle}) async {
    final src = bundle ?? rootBundle;
    final raw = await src.loadString(shopAssetPath);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final list = decoded['items'] as List<dynamic>;
    final result = list
        .map((e) => ShopItemSpec.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    if (result.isEmpty) {
      throw const FormatException('shop.json must contain at least one item.');
    }
    return List<ShopItemSpec>.unmodifiable(result);
  }

  /// Loads all three data files and validates consistency across categories.
  static Future<GameContentCatalog> loadAll({AssetBundle? bundle}) async {
    final drinks = await loadDrinks(bundle: bundle);
    final cups = await loadCups(bundle: bundle);
    final shop = await loadShop(bundle: bundle);
    final trays = <TraySpec>[
      for (final item in shop)
        if (item.traySpec != null) item.traySpec!,
    ];
    return GameContentCatalog(
      drinks: drinks,
      cups: cups,
      shopItems: shop,
      trays: trays.isNotEmpty ? List<TraySpec>.unmodifiable(trays) : TraySpec.presets,
    );
  }
}
