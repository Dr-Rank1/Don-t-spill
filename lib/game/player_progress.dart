/// Persistent-in-memory player progression, tips wallet, unlocks, and active loadout.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/game_catalog.dart';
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

  final Set<String> _unlockedDrinkIds = <String>{};
  final Set<String> _unlockedCupIds = <String>{};
  final Set<String> _unlockedTrayIds = <String>{};
  final Set<String> _unlockedPerkIds = <String>{};
  final Map<String, int> _bestStarsByLevel = <String, int>{};

  String? _selectedDrinkOverrideId;
  GlassShape? _selectedCupOverride;
  String _selectedTrayId = TraySpec.standard.id;
  PerkType _selectedPerk = PerkType.none;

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

  /// Current spendable tip coins.
  int get tipsBalance => _tipsBalance;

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
      notifyListeners();
    }
  }
}
