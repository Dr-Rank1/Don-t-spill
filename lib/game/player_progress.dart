/// Persistent-in-memory player progression, tips wallet, unlocks, and active loadout.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/game_catalog.dart';
import '../data/level_spec.dart';
import '../data/world_spec.dart';
import '../sim/glass_shape.dart';
import '../sim/liquid_spec.dart';
import '../sim/perk_spec.dart';
import '../sim/tray_spec.dart';
import 'scoring.dart';

/// Tracks tip coins, total stars, unlocked drinks/cups/trays/perks, and
/// pre-level player gear choices cleanly via [ChangeNotifier].
class PlayerProgress extends ChangeNotifier {
  /// Creates progression seeded with starter unlocks & catalog.
  PlayerProgress({
    GameContentCatalog? catalog,
    int initialTips = 120,
    bool devUnlockAll = false,
  }) : _catalog = catalog ?? GameContentCatalog.builtIn(),
       _tipsBalance = initialTips,
       // ignore: prefer_initializing_formals
       _devUnlockAll = devUnlockAll {
    _seedDefaultUnlocks();
  }

  GameContentCatalog _catalog;
  int _tipsBalance;
  bool _devUnlockAll;
  List<WorldSpec> _worlds = const <WorldSpec>[];
  List<LevelSpec> _levels = const <LevelSpec>[];

  final Set<String> _unlockedDrinkIds = <String>{};
  final Set<String> _unlockedCupIds = <String>{};
  final Set<String> _unlockedTrayIds = <String>{};
  final Set<String> _unlockedPerkIds = <String>{};
  final Map<String, int> _bestStarsByLevel = <String, int>{};
  final Map<String, double> _bestPercentByLevel = <String, double>{};

  String? _selectedDrinkOverrideId;
  GlassShape? _selectedCupOverride;
  String _selectedTrayId = TraySpec.standard.id;
  PerkType _selectedPerk = PerkType.none;
  int? _lastDailyGiftUtcDay;

  /// Canonical progression star gates for all 6 world chapters.
  static const Map<String, int> worldStarGates = <String, int>{
    'mama_chai_stall': 0,
    'matatu_ride': 6,
    'harambee_wedding': 14,
    'lamu_dhow': 24,
    'mara_sundowner': 34,
    'orbit_cafe': 44,
  };

  void _seedDefaultUnlocks() {
    for (final item in _catalog.shopItems) {
      if (item.defaultUnlocked) {
        _markUnlocked(item.category, item.id);
      }
    }
    _unlockedDrinkIds.addAll(const <String>['water', 'chai']);
    _unlockedCupIds.add('tumbler');
    _unlockedTrayIds.add('standard');
    _unlockedPerkIds.add('steady_hands');
  }

  void _markUnlocked(ShopCategory cat, String id) {
    switch (cat) {
      case ShopCategory.drink:
        _unlockedDrinkIds.add(id);
      case ShopCategory.cup:
        _unlockedCupIds.add(id);
      case ShopCategory.tray:
        _unlockedTrayIds.add(id);
      case ShopCategory.perk:
        _unlockedPerkIds.add(id);
    }
  }

  /// Active loaded shop/content catalog.
  GameContentCatalog get catalog => _catalog;

  /// Replaces catalog once async JSON files finish loading.
  void updateCatalog(GameContentCatalog nextCatalog) {
    _catalog = nextCatalog;
    _seedDefaultUnlocks();
    notifyListeners();
  }

  /// Cached world specs loaded during splash (empty until preloaded).
  List<WorldSpec> get worlds => _worlds;

  /// Cached campaign level specs loaded during splash (empty until preloaded).
  List<LevelSpec> get levels => _levels;

  /// Stores preloaded world and level definitions so navigation never shows spinners.
  void setWorldAndLevelData(List<WorldSpec> worlds, List<LevelSpec> levels) {
    _worlds = List<WorldSpec>.unmodifiable(worlds);
    _levels = List<LevelSpec>.unmodifiable(levels);
    notifyListeners();
  }

  /// Required total stars to pass the gate into [worldId].
  int requiredStarsForWorld(String worldId) => worldStarGates[worldId] ?? 0;

  /// True when player has earned enough stars (or dev unlock is active) for [worldId].
  bool isWorldUnlocked(String worldId) =>
      _devUnlockAll || totalStars >= requiredStarsForWorld(worldId);

  /// Best delivered liquid fraction `[0..1]` for [levelId], or `null` if unplayed.
  double? bestPercentForLevel(String levelId) => _bestPercentByLevel[levelId];

  /// Stars earned summed across all campaign levels inside [worldId].
  int starsInWorld(String worldId) {
    var sum = 0;
    for (final l in _levels) {
      if (l.worldId == worldId) {
        sum += bestStarsForLevel(l.id);
      }
    }
    return sum;
  }

  /// Maximum possible stars from authored levels inside [worldId].
  int maxStarsInWorld(String worldId) {
    var count = 0;
    for (final l in _levels) {
      if (l.worldId == worldId) {
        count += 3;
      }
    }
    return count;
  }

  /// Campaign level index in [_levels] where mini Baraka is currently headed.
  int get currentFrontierLevelIndex {
    if (_levels.isEmpty) {
      return 0;
    }
    for (var i = 0; i < _levels.length; i++) {
      final level = _levels[i];
      if (!isWorldUnlocked(level.worldId)) {
        return math.max(0, i - 1);
      }
      if (bestStarsForLevel(level.id) == 0) {
        return i;
      }
    }
    return _levels.length - 1;
  }

  /// Index `0..5` in [_worlds] corresponding to the player's current frontier world.
  int currentFrontierWorldIndex(List<WorldSpec> worldList) {
    if (worldList.isEmpty) {
      return 0;
    }
    if (_levels.isNotEmpty) {
      final frontierWorldId = _levels[currentFrontierLevelIndex].worldId;
      final idx = worldList.indexWhere((w) => w.id == frontierWorldId);
      if (idx >= 0) {
        return idx;
      }
    }
    var highest = 0;
    for (var i = 0; i < worldList.length; i++) {
      if (isWorldUnlocked(worldList[i].id)) {
        highest = i;
      }
    }
    return highest;
  }

  /// Current spendable tip coins.
  int get tipsBalance => _tipsBalance;

  /// Last UTC `YYYYMMDD` calendar day a free daily shop gift was claimed.
  int? get lastDailyGiftUtcDay => _lastDailyGiftUtcDay;

  /// True if today's UTC free daily shop gift can still be claimed.
  bool canClaimDailyShopGift([DateTime? nowUtc]) {
    final d = (nowUtc ?? DateTime.now()).toUtc();
    final key = d.year * 10000 + d.month * 100 + d.day;
    return _lastDailyGiftUtcDay != key;
  }

  /// Grants optional rewarded ad bonus tips (or doubles tips on result screen).
  void grantBonusTips(int amount) {
    if (amount <= 0) {
      return;
    }
    _tipsBalance += amount;
    notifyListeners();
  }

  /// Records claiming today's free daily shop gift for [giftTips] coins.
  bool claimDailyShopGift({int giftTips = 60, DateTime? nowUtc}) {
    final d = (nowUtc ?? DateTime.now()).toUtc();
    final key = d.year * 10000 + d.month * 100 + d.day;
    if (_lastDailyGiftUtcDay == key) {
      return false;
    }
    _lastDailyGiftUtcDay = key;
    _tipsBalance += giftTips;
    notifyListeners();
    return true;
  }

  /// Sum of best star counts across all completed campaign levels.
  int get totalStars =>
      _bestStarsByLevel.values.fold<int>(0, (sum, s) => sum + s);

  /// Dev toggle unlocking all drinks, cups, trays, and perks immediately.
  bool get devUnlockAll => _devUnlockAll;
  set devUnlockAll(bool value) {
    if (_devUnlockAll == value) {
      return;
    }
    _devUnlockAll = value;
    notifyListeners();
  }

  /// Selected drink override (`null` = level's default ordered drink).
  String? get selectedDrinkOverrideId => _selectedDrinkOverrideId;

  /// Selected cup override (`null` = level's default cup).
  GlassShape? get selectedCupOverride => _selectedCupOverride;

  /// Active selected tray spec.
  TraySpec get selectedTray => _catalog.trayById(_selectedTrayId);

  /// Active selected one-use perk for the upcoming run.
  PerkType get selectedPerk => _selectedPerk;

  /// Best stars earned on [levelId] (`0..3`).
  int bestStarsForLevel(String levelId) => _bestStarsByLevel[levelId] ?? 0;

  /// Read-only view of best stars earned per level ID.
  Map<String, int> get bestStarsByLevel =>
      Map<String, int>.unmodifiable(_bestStarsByLevel);

  /// Returns true if an item is unlocked natively or via [devUnlockAll].
  bool isUnlocked(ShopCategory category, String id) {
    if (_devUnlockAll) {
      return true;
    }
    return switch (category) {
      ShopCategory.drink => _unlockedDrinkIds.contains(id),
      ShopCategory.cup => _unlockedCupIds.contains(id),
      ShopCategory.tray => _unlockedTrayIds.contains(id),
      ShopCategory.perk => _unlockedPerkIds.contains(id),
    };
  }

  /// Unlocked drinks in catalog order.
  List<LiquidSpec> get unlockedDrinks => <LiquidSpec>[
    for (final d in _catalog.drinks)
      if (isUnlocked(ShopCategory.drink, d.id)) d,
  ];

  /// Unlocked cup specs in catalog order.
  List<GlassShapeSpec> get unlockedCups => <GlassShapeSpec>[
    for (final c in _catalog.cups)
      if (isUnlocked(ShopCategory.cup, c.id)) c,
  ];

  /// Unlocked tray specs in catalog order.
  List<TraySpec> get unlockedTrays => <TraySpec>[
    for (final t in _catalog.trays)
      if (isUnlocked(ShopCategory.tray, t.id)) t,
  ];

  /// Unlocked perks (`none` always available).
  List<PerkSpec> get unlockedPerks => <PerkSpec>[
    PerkSpec.none,
    for (final p in PerkSpec.all.where((e) => e.type != PerkType.none))
      if (isUnlocked(ShopCategory.perk, p.id)) p,
  ];

  /// Checks whether player meets both star gate and tip cost to buy [item].
  bool canPurchase(ShopItemSpec item) {
    if (isUnlocked(item.category, item.id)) {
      return false;
    }
    return totalStars >= item.requiredStars && _tipsBalance >= item.costTips;
  }

  /// Purchases and unlocks [item] if affordable and star requirement is met.
  bool purchase(ShopItemSpec item) {
    if (!canPurchase(item)) {
      return false;
    }
    _tipsBalance -= item.costTips;
    _markUnlocked(item.category, item.id);
    notifyListeners();
    return true;
  }

  /// Unlocks every shop item in memory (for dev testing).
  void unlockAllNow() {
    _devUnlockAll = true;
    notifyListeners();
  }

  /// Selects an explicit drink override (`null` uses level default drink).
  void selectDrinkOverride(String? drinkId) {
    _selectedDrinkOverrideId = drinkId;
    notifyListeners();
  }

  /// Selects an explicit cup override (`null` uses level default cup).
  void selectCupOverride(GlassShape? cup) {
    _selectedCupOverride = cup;
    notifyListeners();
  }

  /// Selects active tray (`standard`, `grippy`, `heavy_wedding`, `rubber_duck`).
  void selectTray(String trayId) {
    _selectedTrayId = trayId;
    notifyListeners();
  }

  /// Selects active one-use perk (`none`, `steadyHands`, `coaster`, `antiFoamPill`).
  void selectPerk(PerkType perk) {
    _selectedPerk = perk;
    notifyListeners();
  }

  /// Records a completed level run, crediting tips & highest stars cleanly.
  void recordRunResult(LevelScore score) {
    if (!score.didSpillFail) {
      _tipsBalance += math.max(0, score.tips);
      final prev = _bestStarsByLevel[score.levelId] ?? 0;
      if (score.stars > prev) {
        _bestStarsByLevel[score.levelId] = score.stars;
      }
      final prevPct = _bestPercentByLevel[score.levelId] ?? 0.0;
      if (score.finalPercent > prevPct) {
        _bestPercentByLevel[score.levelId] = score.finalPercent;
      }
      notifyListeners();
    }
  }

  /// Wipes stars, tips, best percentages, and shop unlocks back to starter state.
  void resetProgress({int starterTips = 120}) {
    _tipsBalance = starterTips;
    _devUnlockAll = false;
    _unlockedDrinkIds.clear();
    _unlockedCupIds.clear();
    _unlockedTrayIds.clear();
    _unlockedPerkIds.clear();
    _bestStarsByLevel.clear();
    _bestPercentByLevel.clear();
    _selectedDrinkOverrideId = null;
    _selectedCupOverride = null;
    _selectedTrayId = TraySpec.standard.id;
    _selectedPerk = PerkType.none;
    _lastDailyGiftUtcDay = null;
    _seedDefaultUnlocks();
    notifyListeners();
  }

  /// Serializes progression wallet, unlocks, best stars/percentages, and loadout.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'tipsBalance': _tipsBalance,
    'devUnlockAll': _devUnlockAll,
    'unlockedDrinks': _unlockedDrinkIds.toList(growable: false),
    'unlockedCups': _unlockedCupIds.toList(growable: false),
    'unlockedTrays': _unlockedTrayIds.toList(growable: false),
    'unlockedPerks': _unlockedPerkIds.toList(growable: false),
    'bestStars': _bestStarsByLevel,
    'bestPercent': _bestPercentByLevel,
    'selectedDrinkOverrideId': _selectedDrinkOverrideId,
    'selectedCupOverride': _selectedCupOverride?.name,
    'selectedTrayId': _selectedTrayId,
    'selectedPerk': _selectedPerk.name,
    'lastDailyGiftUtcDay': _lastDailyGiftUtcDay,
  };

  /// Hydrates progression strictly from validated [json] payload.
  void applyJson(Map<String, dynamic> json) {
    _tipsBalance = (json['tipsBalance'] as num).toInt();
    _devUnlockAll = json['devUnlockAll'] as bool? ?? false;

    _unlockedDrinkIds
      ..clear()
      ..addAll((json['unlockedDrinks'] as List<dynamic>).map((e) => '$e'));
    _unlockedCupIds
      ..clear()
      ..addAll((json['unlockedCups'] as List<dynamic>).map((e) => '$e'));
    _unlockedTrayIds
      ..clear()
      ..addAll((json['unlockedTrays'] as List<dynamic>).map((e) => '$e'));
    _unlockedPerkIds
      ..clear()
      ..addAll((json['unlockedPerks'] as List<dynamic>).map((e) => '$e'));
    _seedDefaultUnlocks();

    _bestStarsByLevel.clear();
    final starsRaw = json['bestStars'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    starsRaw.forEach((k, v) {
      _bestStarsByLevel[k] = (v as num).toInt().clamp(0, 3);
    });

    _bestPercentByLevel.clear();
    final pctRaw = json['bestPercent'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    pctRaw.forEach((k, v) {
      _bestPercentByLevel[k] = (v as num).toDouble().clamp(0.0, 1.0);
    });

    _selectedDrinkOverrideId = json['selectedDrinkOverrideId'] as String?;
    final cupName = json['selectedCupOverride'] as String?;
    _selectedCupOverride = cupName == null
        ? null
        : GlassShape.values.cast<GlassShape?>().firstWhere(
            (e) => e?.name == cupName,
            orElse: () => null,
          );
    _selectedTrayId = json['selectedTrayId'] as String? ?? TraySpec.standard.id;
    final perkName = json['selectedPerk'] as String? ?? PerkType.none.name;
    _selectedPerk = PerkType.values.firstWhere(
      (e) => e.name == perkName,
      orElse: () => PerkType.none,
    );
    _lastDailyGiftUtcDay = (json['lastDailyGiftUtcDay'] as num?)?.toInt();
    notifyListeners();
  }
}
