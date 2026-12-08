/// Procedural 20-badge Achievement catalog and evaluation engine.
///
/// Pure-Dart definitions and deterministic rule evaluators operating against
/// [SaveSnapshot], [LevelScore], and campaign progression data.
library;

import 'dart:math' as math;

import '../data/save_store.dart';
import 'scoring.dart';

/// Unique identifier for each of the 20 achievements in Don't Spill.
enum AchievementId {
  firstDelivery,
  firstZeroSpill,
  w1ThreeStars,
  w2ThreeStars,
  w3ThreeStars,
  bossHunter,
  tenSneakySips,
  monkeyAmbush100,
  dailyFirst,
  dailyStreak7,
  trayThreeAbove80,
  marathonCheckpoint,
  marathon1000m,
  marathonScore50k,
  relayMatch,
  cherrySaver,
  specialOrderVip,
  coasterSave,
  icyNerves,
  orbitChampion,
}

/// Visual geometric emblem category rendered by [AchievementIconPainter].
enum AchievementEmblem {
  cupStar,
  dropletZero,
  crownOne,
  crownTwo,
  crownThree,
  bossMedal,
  strawSip,
  monkeyZen,
  sunCalendar,
  flameSeven,
  tripleTray,
  roadSign200,
  roadRunner,
  goldenCup,
  dualBatons,
  cherryFruit,
  sparkleHeart,
  wovenCoaster,
  iceCubeCrystal,
  orbitRing,
}

/// Immutable specification for a single achievement badge.
class AchievementSpec {
  /// Creates an achievement specification.
  const AchievementSpec({
    required this.id,
    required this.storageKey,
    required this.title,
    required this.subtitle,
    required this.titleSw,
    required this.subtitleSw,
    required this.emblem,
    required this.accentHex,
    this.targetCount = 1,
  });

  /// Enum identifier.
  final AchievementId id;

  /// Stable JSON key stored in [SaveSnapshot.unlockedAchievements].
  final String storageKey;

  /// English badge title.
  final String title;

  /// English unlock condition text.
  final String subtitle;

  /// Swahili badge title.
  final String titleSw;

  /// Swahili unlock condition text.
  final String subtitleSw;

  /// Geometric emblem rendered with shapes in [AchievementIconPainter].
  final AchievementEmblem emblem;

  /// Hex ARGB accent tint (`0xFF...`).
  final int accentHex;

  /// Optional integer target used to render progress bars (`10` sips, `7` streak, etc.).
  final int targetCount;
}

/// Run-level context forwarded when evaluating achievements after any delivery.
class AchievementRunContext {
  /// Creates run telemetry for achievement evaluation.
  const AchievementRunContext({
    required this.score,
    required this.drinkId,
    required this.cupId,
    this.cupCount = 1,
    this.minCupRemainingFraction,
    this.survivedMonkeyAmbushAt100 = false,
  });

  /// Completed run score.
  final LevelScore score;

  /// Drink served during the run.
  final String drinkId;

  /// Cup used during the run.
  final String cupId;

  /// Number of cups carried (`3` for Tray of Three).
  final int cupCount;

  /// Lowest single-cup remaining ratio across a multi-cup run.
  final double? minCupRemainingFraction;

  /// True when a `monkey_ambush` happened while liquid was still 100% and run completed cleanly.
  final bool survivedMonkeyAmbushAt100;
}

/// Canonical registry of all 20 procedural achievements & pure evaluator.
abstract final class AchievementCatalog {
  /// Ordered list of all 20 achievements.
  static const List<AchievementSpec> all = <AchievementSpec>[
    AchievementSpec(
      id: AchievementId.firstDelivery,
      storageKey: 'first_delivery',
      title: 'First Order Up',
      subtitle: 'Complete your very first delivery',
      titleSw: 'Agizo la Kwanza',
      subtitleSw: 'Kamilisha uwasilishaji wako wa kwanza',
      emblem: AchievementEmblem.cupStar,
      accentHex: 0xFF169E8E,
    ),
    AchievementSpec(
      id: AchievementId.firstZeroSpill,
      storageKey: 'first_zero_spill',
      title: 'First Zero Spill',
      subtitle: 'Finish any delivery losing < 0.5% liquid',
      titleSw: 'Hakuna Kudondoka',
      subtitleSw: 'Maliza bila kumwaga (< 0.5%)',
      emblem: AchievementEmblem.dropletZero,
      accentHex: 0xFF0E7C7B,
    ),
    AchievementSpec(
      id: AchievementId.w1ThreeStars,
      storageKey: 'w1_three_stars',
      title: 'Kibera Legend',
      subtitle: 'Earn 3 stars on all 6 World 1 levels',
      titleSw: 'Gwiji wa Kibera',
      subtitleSw: 'Pata nyota 3 kwa ngazi zote 6 za Dunia 1',
      emblem: AchievementEmblem.crownOne,
      accentHex: 0xFFF4A922,
      targetCount: 6,
    ),
    AchievementSpec(
      id: AchievementId.w2ThreeStars,
      storageKey: 'w2_three_stars',
      title: 'Matatu Surfing Pro',
      subtitle: 'Earn 3 stars on all 6 World 2 levels',
      titleSw: 'Bingwa wa Matatu',
      subtitleSw: 'Pata nyota 3 kwa ngazi zote 6 za Dunia 2',
      emblem: AchievementEmblem.crownTwo,
      accentHex: 0xFFE85D3F,
      targetCount: 6,
    ),
    AchievementSpec(
      id: AchievementId.w3ThreeStars,
      storageKey: 'w3_three_stars',
      title: 'Garden Party Royal',
      subtitle: 'Earn 3 stars on all 6 World 3 levels',
      titleSw: 'Mkuu wa Sherehe',
      subtitleSw: 'Pata nyota 3 kwa ngazi zote 6 za Dunia 3',
      emblem: AchievementEmblem.crownThree,
      accentHex: 0xFFD97706,
      targetCount: 6,
    ),
    AchievementSpec(
      id: AchievementId.bossHunter,
      storageKey: 'boss_hunter',
      title: 'Boss Tamer',
      subtitle: 'Clear all 6 world boss shifts (W1–W6)',
      titleSw: 'Mshindi wa Mabosi',
      subtitleSw: 'Shinda zamu zote 6 za mabosi (W1–W6)',
      emblem: AchievementEmblem.bossMedal,
      accentHex: 0xFFB45309,
      targetCount: 6,
    ),
    AchievementSpec(
      id: AchievementId.tenSneakySips,
      storageKey: 'ten_sneaky_sips',
      title: '10 Sneaky Sips',
      subtitle: 'Take 10 emergency sneaky sips lifetime',
      titleSw: 'Funda 10 za Siri',
      subtitleSw: 'Kunywa funda 10 za siri jumla',
      emblem: AchievementEmblem.strawSip,
      accentHex: 0xFF9B5DE5,
      targetCount: 10,
    ),
    AchievementSpec(
      id: AchievementId.monkeyAmbush100,
      storageKey: 'monkey_ambush_100',
      title: 'Monkey Proof',
      subtitle: 'Survive a monkey ambush while at 100%',
      titleSw: 'Imara Kuliko Tumbili',
      subtitleSw: 'Vuka shambulio la tumbili ukiwa na 100%',
      emblem: AchievementEmblem.monkeyZen,
      accentHex: 0xFF2D6A4F,
    ),
    AchievementSpec(
      id: AchievementId.dailyFirst,
      storageKey: 'daily_first',
      title: 'Daily Shift Regular',
      subtitle: 'Complete an official UTC Daily Delivery',
      titleSw: 'Mhudumu wa Kila Siku',
      subtitleSw: 'Kamilisha uwasilishaji rasmi wa Daily Delivery',
      emblem: AchievementEmblem.sunCalendar,
      accentHex: 0xFF2563EB,
    ),
    AchievementSpec(
      id: AchievementId.dailyStreak7,
      storageKey: 'daily_streak_7',
      title: 'Daily Streak of 7',
      subtitle: 'Complete 7 consecutive UTC Daily Deliveries',
      titleSw: 'Mfululizo wa Siku 7',
      subtitleSw: 'Kamilisha siku 7 mfululizo za Daily Delivery',
      emblem: AchievementEmblem.flameSeven,
      accentHex: 0xFFEF4444,
      targetCount: 7,
    ),
    AchievementSpec(
      id: AchievementId.trayThreeAbove80,
      storageKey: 'tray_three_above_80',
      title: 'Triple Balance Master',
      subtitle: 'Finish Tray of Three with all 3 cups > 80%',
      titleSw: 'Bingwa wa Vikombe Vitatu',
      subtitleSw: 'Maliza Tray of Three vikombe vyote > 80%',
      emblem: AchievementEmblem.tripleTray,
      accentHex: 0xFF169E8E,
    ),
    AchievementSpec(
      id: AchievementId.marathonCheckpoint,
      storageKey: 'marathon_checkpoint',
      title: 'First 200 m Table',
      subtitle: 'Reach a 200 m checkpoint in Marathon',
      titleSw: 'Kituo cha 200 m',
      subtitleSw: 'Fikia kituo cha 200 m kwenye Marathon',
      emblem: AchievementEmblem.roadSign200,
      accentHex: 0xFF0284C7,
    ),
    AchievementSpec(
      id: AchievementId.marathon1000m,
      storageKey: 'marathon_1000m',
      title: 'Kilometer Carrier',
      subtitle: 'Cover 1,000 m in Endless Marathon',
      titleSw: 'Mtembezi wa Kilomita',
      subtitleSw: 'Tembea mita 1,000 kwenye Marathon',
      emblem: AchievementEmblem.roadRunner,
      accentHex: 0xFF0D9488,
      targetCount: 1000,
    ),
    AchievementSpec(
      id: AchievementId.marathonScore50k,
      storageKey: 'marathon_score_50k',
      title: '50K Marathoner',
      subtitle: 'Record 50,000+ score in Endless Marathon',
      titleSw: 'Alama 50,000+',
      subtitleSw: 'Pata alama 50,000+ kwenye Marathon',
      emblem: AchievementEmblem.goldenCup,
      accentHex: 0xFFF59E0B,
    ),
    AchievementSpec(
      id: AchievementId.relayMatch,
      storageKey: 'relay_match',
      title: 'Pass & Carry Duo',
      subtitle: 'Finish a 2-player Pass-and-Play Relay',
      titleSw: 'Mechi ya Wachezaji Wawili',
      subtitleSw: 'Maliza mechi ya Pass-and-Play Relay',
      emblem: AchievementEmblem.dualBatons,
      accentHex: 0xFFEC4899,
    ),
    AchievementSpec(
      id: AchievementId.cherrySaver,
      storageKey: 'cherry_saver',
      title: 'Cherry On Top',
      subtitle: 'Deliver a Milkshake with its cherry intact',
      titleSw: 'Cheri Imebaki',
      subtitleSw: 'Wasilisha Milkshake na cheri juu',
      emblem: AchievementEmblem.cherryFruit,
      accentHex: 0xFFE11D48,
    ),
    AchievementSpec(
      id: AchievementId.specialOrderVip,
      storageKey: 'special_order_vip',
      title: 'Baraka Knows Best',
      subtitle: 'Nail a customer Special Order for +20% tips',
      titleSw: 'Agizo Maalum Bora',
      subtitleSw: 'Patia agizo maalum la mteja (+20% bakshishi)',
      emblem: AchievementEmblem.sparkleHeart,
      accentHex: 0xFFF43F5E,
    ),
    AchievementSpec(
      id: AchievementId.coasterSave,
      storageKey: 'coaster_save',
      title: 'Clean Catcher',
      subtitle: 'Catch spilled drops with a Coaster perk',
      titleSw: 'Kishikio Safi',
      subtitleSw: 'Okoa matone kwa Coaster perk',
      emblem: AchievementEmblem.wovenCoaster,
      accentHex: 0xFF78716C,
    ),
    AchievementSpec(
      id: AchievementId.icyNerves,
      storageKey: 'icy_nerves',
      title: 'Sub-Zero Nerves',
      subtitle: 'Clear an Iced Drink shift with >= 90% left',
      titleSw: 'Baridi Kama Barafu',
      subtitleSw: 'Maliza kinywaji cha barafu na >= 90%',
      emblem: AchievementEmblem.iceCubeCrystal,
      accentHex: 0xFF38BDF8,
    ),
    AchievementSpec(
      id: AchievementId.orbitChampion,
      storageKey: 'orbit_champion',
      title: 'Zero-G Waiter',
      subtitle: 'Clear World 6 boss Gravity Storm (w6_l06)',
      titleSw: 'Mhudumu wa Angani',
      subtitleSw: 'Shinda bosi wa Dunia 6 Gravity Storm',
      emblem: AchievementEmblem.orbitRing,
      accentHex: 0xFF6366F1,
    ),
  ];

  /// Looks up a badge specification by [id].
  static AchievementSpec byId(AchievementId id) =>
      all.firstWhere((spec) => spec.id == id);

  /// Looks up a badge specification by [storageKey], or null.
  static AchievementSpec? byKey(String storageKey) {
    for (final spec in all) {
      if (spec.storageKey == storageKey) {
        return spec;
      }
    }
    return null;
  }

  static const List<String> _w1Ids = <String>[
    'w1_l01',
    'w1_l02',
    'w1_l03',
    'w1_l04',
    'w1_l05',
    'w1_l06',
  ];
  static const List<String> _w2Ids = <String>[
    'w2_l01',
    'w2_l02',
    'w2_l03',
    'w2_l04',
    'w2_l05',
    'w2_l06',
  ];
  static const List<String> _w3Ids = <String>[
    'w3_l01',
    'w3_l02',
    'w3_l03',
    'w3_l04',
    'w3_l05',
    'w3_l06',
  ];
  static const List<String> _bossIds = <String>[
    'w1_l06',
    'w2_l06',
    'w3_l06',
    'w4_l06',
    'w5_l06',
    'w6_l06',
  ];

  /// Returns integer progress in `[0, spec.targetCount]` for [spec].
  static int progressFor(
    AchievementSpec spec, {
    required SaveSnapshot snapshot,
    required Map<String, int> bestStarsByLevel,
  }) {
    if (snapshot.unlockedAchievements.containsKey(spec.storageKey)) {
      return spec.targetCount;
    }
    switch (spec.id) {
      case AchievementId.w1ThreeStars:
        return _countAtLeast(bestStarsByLevel, _w1Ids, 3);
      case AchievementId.w2ThreeStars:
        return _countAtLeast(bestStarsByLevel, _w2Ids, 3);
      case AchievementId.w3ThreeStars:
        return _countAtLeast(bestStarsByLevel, _w3Ids, 3);
      case AchievementId.bossHunter:
        return _countAtLeast(bestStarsByLevel, _bossIds, 1);
      case AchievementId.tenSneakySips:
        return snapshot.totalSneakySips.clamp(0, 10);
      case AchievementId.dailyStreak7:
        return snapshot.bestDailyStreak.clamp(0, 7);
      case AchievementId.marathon1000m:
        return snapshot.marathonBestMeters.floor().clamp(0, 1000);
      default:
        return 0;
    }
  }

  /// Evaluates all 20 achievement conditions against current [snapshot],
  /// [bestStarsByLevel], and optional [run], returning newly unlocked IDs in
  /// stable display order along with the updated [SaveSnapshot].
  static ({SaveSnapshot snapshot, List<AchievementSpec> newlyUnlocked})
  evaluate({
    required SaveSnapshot snapshot,
    required Map<String, int> bestStarsByLevel,
    AchievementRunContext? run,
    DateTime? nowUtc,
  }) {
    final timestamp = (nowUtc ?? DateTime.now().toUtc()).toIso8601String();
    var updated = snapshot;
    final unlockedMap = Map<String, String>.from(updated.unlockedAchievements);

    if (run != null) {
      final s = run.score;
      final int newSips =
          updated.totalSneakySips + math.max<int>(0, s.sneakySipCount);
      final newCoaster =
          updated.coasterTotalAbsorbed +
          math.max(0.0, s.coasterAbsorbedFraction);
      final isTray3AllAbove80 =
          s.isCleared &&
          (s.levelId == 'w3_l06' || run.cupCount >= 3) &&
          (run.minCupRemainingFraction ?? s.finalPercent) > 0.80;

      updated = updated.copyWith(
        totalSneakySips: newSips,
        coasterTotalAbsorbed: newCoaster,
        survivedMonkeyAt100:
            updated.survivedMonkeyAt100 || run.survivedMonkeyAmbushAt100,
        trayOfThreeAllAbove80:
            updated.trayOfThreeAllAbove80 || isTray3AllAbove80,
        deliveredZeroSpillCount:
            updated.deliveredZeroSpillCount +
            (s.isCleared && s.isZeroSpill ? 1 : 0),
      );
    }

    final newlyUnlocked = <AchievementSpec>[];

    bool checkCondition(AchievementId id) {
      final s = run?.score;
      switch (id) {
        case AchievementId.firstDelivery:
          return (s?.isCleared ?? false) ||
              bestStarsByLevel.values.any((st) => st >= 1);
        case AchievementId.firstZeroSpill:
          return updated.deliveredZeroSpillCount > 0 ||
              (s != null && s.isCleared && s.isZeroSpill);
        case AchievementId.w1ThreeStars:
          return _countAtLeast(bestStarsByLevel, _w1Ids, 3) >= _w1Ids.length;
        case AchievementId.w2ThreeStars:
          return _countAtLeast(bestStarsByLevel, _w2Ids, 3) >= _w2Ids.length;
        case AchievementId.w3ThreeStars:
          return _countAtLeast(bestStarsByLevel, _w3Ids, 3) >= _w3Ids.length;
        case AchievementId.bossHunter:
          return _countAtLeast(bestStarsByLevel, _bossIds, 1) >= _bossIds.length;
        case AchievementId.tenSneakySips:
          return updated.totalSneakySips >= 10;
        case AchievementId.monkeyAmbush100:
          return updated.survivedMonkeyAt100;
        case AchievementId.dailyFirst:
          return updated.dailyRecords.values.any((d) => d.officialCompleted);
        case AchievementId.dailyStreak7:
          return updated.bestDailyStreak >= 7 || updated.dailyStreak >= 7;
        case AchievementId.trayThreeAbove80:
          return updated.trayOfThreeAllAbove80;
        case AchievementId.marathonCheckpoint:
          return updated.marathonBestCheckpoints >= 1 ||
              updated.marathonBestMeters >= 200.0;
        case AchievementId.marathon1000m:
          return updated.marathonBestMeters >= 1000.0;
        case AchievementId.marathonScore50k:
          return updated.marathonTop10.any((e) => e.score >= 50000);
        case AchievementId.relayMatch:
          return updated.relayMatchesCompleted >= 1;
        case AchievementId.cherrySaver:
          return s != null &&
              s.isCleared &&
              run!.drinkId == 'milkshake' &&
              !s.droppedCherry;
        case AchievementId.specialOrderVip:
          return s != null && s.isCleared && s.specialOrderMatched;
        case AchievementId.coasterSave:
          return updated.coasterTotalAbsorbed > 0.001 ||
              (s != null && s.coasterAbsorbedFraction > 0.001);
        case AchievementId.icyNerves:
          return s != null &&
              s.isCleared &&
              run!.drinkId == 'iced_drink' &&
              s.finalPercent >= 0.90;
        case AchievementId.orbitChampion:
          return (bestStarsByLevel['w6_l06'] ?? 0) >= 1 ||
              (s != null && s.levelId == 'w6_l06' && s.isCleared);
      }
    }

    for (final spec in all) {
      if (unlockedMap.containsKey(spec.storageKey)) {
        continue;
      }
      if (checkCondition(spec.id)) {
        unlockedMap[spec.storageKey] = timestamp;
        newlyUnlocked.add(spec);
      }
    }

    if (newlyUnlocked.isNotEmpty) {
      updated = updated.copyWith(unlockedAchievements: unlockedMap);
    }

    return (snapshot: updated, newlyUnlocked: newlyUnlocked);
  }

  static int _countAtLeast(
    Map<String, int> starsByLevel,
    List<String> ids,
    int minStars,
  ) {
    var count = 0;
    for (final id in ids) {
      if ((starsByLevel[id] ?? 0) >= minStars) {
        count++;
      }
    }
    return count;
  }
}
