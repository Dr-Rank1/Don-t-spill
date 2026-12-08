/// Local persistence abstraction and JSON-serializable snapshot store.
///
/// Pure-Dart storage contract so simulation and progression tests run
/// deterministically headlessly and cross-platform (including Flutter Web).
/// Backing this interface with `SharedPreferences` or a local JSON file is a
/// single-adapter swap tracked in `docs/TODO.md`.
library;

import 'dart:convert';
import 'dart:math' as math;

/// A single leaderboard entry recorded from an Endless Marathon run.
class MarathonScoreEntry {
  /// Creates a marathon score entry.
  const MarathonScoreEntry({
    required this.score,
    required this.distanceMeters,
    required this.remainingFraction,
    required this.checkpointsReached,
    required this.recordedAtIso,
    required this.drinkId,
    required this.cupId,
  });

  /// Parses an entry from JSON.
  factory MarathonScoreEntry.fromJson(Map<String, dynamic> json) {
    return MarathonScoreEntry(
      score: (json['score'] as num).toInt(),
      distanceMeters: (json['distanceMeters'] as num).toDouble(),
      remainingFraction: (json['remainingFraction'] as num).toDouble(),
      checkpointsReached: (json['checkpointsReached'] as num?)?.toInt() ?? 0,
      recordedAtIso: json['recordedAtIso'] as String? ?? '',
      drinkId: json['drinkId'] as String? ?? 'water',
      cupId: json['cupId'] as String? ?? 'tumbler',
    );
  }

  /// Final score: `round(distanceMeters * (remainingFraction * 100))`.
  final int score;

  /// Distance covered along the endless street in meters.
  final double distanceMeters;

  /// Remaining liquid ratio in `[0, 1]` when score was banked/finished.
  final double remainingFraction;

  /// Count of 200 m checkpoints reached during this run.
  final int checkpointsReached;

  /// UTC ISO-8601 timestamp when the run was recorded.
  final String recordedAtIso;

  /// Selected drink identifier for display context.
  final String drinkId;

  /// Selected cup identifier for display context.
  final String cupId;

  /// Remaining liquid percentage `0..100`.
  double get remainingPercent => remainingFraction * 100.0;

  /// Serializes this entry to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'score': score,
    'distanceMeters': distanceMeters,
    'remainingFraction': remainingFraction,
    'checkpointsReached': checkpointsReached,
    'recordedAtIso': recordedAtIso,
    'drinkId': drinkId,
    'cupId': cupId,
  };

  /// Computes canonical score `round(distanceMeters * remaining%)`.
  static int computeScore({
    required double distanceMeters,
    required double remainingFraction,
  }) {
    final pct = (remainingFraction.clamp(0.0, 1.0)) * 100.0;
    return math.max(0, (math.max(0.0, distanceMeters) * pct).round());
  }
}

/// Official attempt & practice metadata for a single UTC Daily Delivery day.
class DailyRecord {
  /// Creates a daily record for [utcDayKey] (`YYYYMMDD`).
  const DailyRecord({
    required this.utcDayKey,
    this.officialCompleted = false,
    this.officialPercent,
    this.officialSteadiness,
    this.officialStars,
    this.officialTips,
    this.officialSneakySips = 0,
    this.officialDroppedCherry = false,
    this.officialDidSpillFail = false,
    this.officialEmojiSummary = '',
    this.officialDrinkId = 'chai',
    this.officialCupId = 'tumbler',
    this.practiceRunsCount = 0,
  });

  /// Parses a daily record from JSON.
  factory DailyRecord.fromJson(Map<String, dynamic> json) {
    return DailyRecord(
      utcDayKey: (json['utcDayKey'] as num).toInt(),
      officialCompleted: json['officialCompleted'] as bool? ?? false,
      officialPercent: (json['officialPercent'] as num?)?.toDouble(),
      officialSteadiness: (json['officialSteadiness'] as num?)?.toDouble(),
      officialStars: (json['officialStars'] as num?)?.toInt(),
      officialTips: (json['officialTips'] as num?)?.toInt(),
      officialSneakySips: (json['officialSneakySips'] as num?)?.toInt() ?? 0,
      officialDroppedCherry: json['officialDroppedCherry'] as bool? ?? false,
      officialDidSpillFail: json['officialDidSpillFail'] as bool? ?? false,
      officialEmojiSummary: json['officialEmojiSummary'] as String? ?? '',
      officialDrinkId: json['officialDrinkId'] as String? ?? 'chai',
      officialCupId: json['officialCupId'] as String? ?? 'tumbler',
      practiceRunsCount: (json['practiceRunsCount'] as num?)?.toInt() ?? 0,
    );
  }

  /// UTC calendar seed (`YYYYMMDD`, e.g. `20261208`).
  final int utcDayKey;

  /// True once the day's first (official) attempt has completed.
  final bool officialCompleted;

  /// Remaining fraction `[0, 1]` on the official attempt.
  final double? officialPercent;

  /// Steadiness `[0, 1]` on the official attempt.
  final double? officialSteadiness;

  /// Stars (`0..3`) on the official attempt.
  final int? officialStars;

  /// Tips earned on the official attempt.
  final int? officialTips;

  /// Sneaky sips used on the official attempt.
  final int officialSneakySips;

  /// Whether a Milkshake cherry dropped on the official attempt.
  final bool officialDroppedCherry;

  /// Whether the official attempt spilled dry mid-run.
  final bool officialDidSpillFail;

  /// Emoji run strip for sharing.
  final String officialEmojiSummary;

  /// Drink ID used in the official attempt.
  final String officialDrinkId;

  /// Cup ID used in the official attempt.
  final String officialCupId;

  /// Unlimited practice attempts played after the official run.
  final int practiceRunsCount;

  /// Serializes this record to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'utcDayKey': utcDayKey,
    'officialCompleted': officialCompleted,
    'officialPercent': officialPercent,
    'officialSteadiness': officialSteadiness,
    'officialStars': officialStars,
    'officialTips': officialTips,
    'officialSneakySips': officialSneakySips,
    'officialDroppedCherry': officialDroppedCherry,
    'officialDidSpillFail': officialDidSpillFail,
    'officialEmojiSummary': officialEmojiSummary,
    'officialDrinkId': officialDrinkId,
    'officialCupId': officialCupId,
    'practiceRunsCount': practiceRunsCount,
  };

  /// Returns an updated copy of this record.
  DailyRecord copyWith({
    bool? officialCompleted,
    double? officialPercent,
    double? officialSteadiness,
    int? officialStars,
    int? officialTips,
    int? officialSneakySips,
    bool? officialDroppedCherry,
    bool? officialDidSpillFail,
    String? officialEmojiSummary,
    String? officialDrinkId,
    String? officialCupId,
    int? practiceRunsCount,
  }) {
    return DailyRecord(
      utcDayKey: utcDayKey,
      officialCompleted: officialCompleted ?? this.officialCompleted,
      officialPercent: officialPercent ?? this.officialPercent,
      officialSteadiness: officialSteadiness ?? this.officialSteadiness,
      officialStars: officialStars ?? this.officialStars,
      officialTips: officialTips ?? this.officialTips,
      officialSneakySips: officialSneakySips ?? this.officialSneakySips,
      officialDroppedCherry:
          officialDroppedCherry ?? this.officialDroppedCherry,
      officialDidSpillFail: officialDidSpillFail ?? this.officialDidSpillFail,
      officialEmojiSummary: officialEmojiSummary ?? this.officialEmojiSummary,
      officialDrinkId: officialDrinkId ?? this.officialDrinkId,
      officialCupId: officialCupId ?? this.officialCupId,
      practiceRunsCount: practiceRunsCount ?? this.practiceRunsCount,
    );
  }
}

/// Complete replay & progression snapshot persisted via [SaveStore].
class SaveSnapshot {
  /// Creates an immutable replay save snapshot.
  const SaveSnapshot({
    this.marathonTop10 = const <MarathonScoreEntry>[],
    this.dailyStreak = 0,
    this.bestDailyStreak = 0,
    this.lastOfficialUtcDay,
    this.dailyRecords = const <int, DailyRecord>{},
    this.unlockedAchievements = const <String, String>{},
    this.totalSneakySips = 0,
    this.relayMatchesCompleted = 0,
    this.marathonBestMeters = 0.0,
    this.marathonBestCheckpoints = 0,
    this.survivedMonkeyAt100 = false,
    this.trayOfThreeAllAbove80 = false,
    this.coasterTotalAbsorbed = 0.0,
    this.deliveredZeroSpillCount = 0,
  });

  /// Restores a snapshot from decoded JSON.
  factory SaveSnapshot.fromJson(Map<String, dynamic> json) {
    final topRaw = json['marathonTop10'] as List<dynamic>? ?? const <dynamic>[];
    final dailyRaw =
        json['dailyRecords'] as Map<String, dynamic>? ??
        const <String, dynamic>{};
    final achRaw =
        json['unlockedAchievements'] as Map<String, dynamic>? ??
        const <String, dynamic>{};

    return SaveSnapshot(
      marathonTop10: topRaw
          .map((e) => MarathonScoreEntry.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      dailyStreak: (json['dailyStreak'] as num?)?.toInt() ?? 0,
      bestDailyStreak: (json['bestDailyStreak'] as num?)?.toInt() ?? 0,
      lastOfficialUtcDay: (json['lastOfficialUtcDay'] as num?)?.toInt(),
      dailyRecords: {
        for (final entry in dailyRaw.entries)
          int.parse(entry.key): DailyRecord.fromJson(
            entry.value as Map<String, dynamic>,
          ),
      },
      unlockedAchievements: {
        for (final entry in achRaw.entries) entry.key: '${entry.value}',
      },
      totalSneakySips: (json['totalSneakySips'] as num?)?.toInt() ?? 0,
      relayMatchesCompleted:
          (json['relayMatchesCompleted'] as num?)?.toInt() ?? 0,
      marathonBestMeters:
          (json['marathonBestMeters'] as num?)?.toDouble() ?? 0.0,
      marathonBestCheckpoints:
          (json['marathonBestCheckpoints'] as num?)?.toInt() ?? 0,
      survivedMonkeyAt100: json['survivedMonkeyAt100'] as bool? ?? false,
      trayOfThreeAllAbove80: json['trayOfThreeAllAbove80'] as bool? ?? false,
      coasterTotalAbsorbed:
          (json['coasterTotalAbsorbed'] as num?)?.toDouble() ?? 0.0,
      deliveredZeroSpillCount:
          (json['deliveredZeroSpillCount'] as num?)?.toInt() ?? 0,
    );
  }

  /// Maximum entries kept in the local Marathon leaderboard.
  static const int maxMarathonEntries = 10;

  /// Top 10 local Marathon runs sorted descending by score.
  final List<MarathonScoreEntry> marathonTop10;

  /// Current consecutive UTC Daily Delivery streak.
  final int dailyStreak;

  /// Highest recorded consecutive UTC Daily Delivery streak.
  final int bestDailyStreak;

  /// UTC calendar integer (`YYYYMMDD`) of the most recent official Daily run.
  final int? lastOfficialUtcDay;

  /// Map of UTC day key (`YYYYMMDD`) -> official + practice record.
  final Map<int, DailyRecord> dailyRecords;

  /// Unlocked achievement ID -> ISO-8601 unlock timestamp.
  final Map<String, String> unlockedAchievements;

  /// Lifetime sneaky sips consumed across all game modes.
  final int totalSneakySips;

  /// Total 2-player Pass-and-Play Relay matches completed.
  final int relayMatchesCompleted;

  /// Furthest distance reached in Endless Marathon (meters).
  final double marathonBestMeters;

  /// Highest checkpoint index (`distance ~/ 200`) reached in Marathon.
  final int marathonBestCheckpoints;

  /// True once player survived a Monkey Ambush event at 100% remaining liquid.
  final bool survivedMonkeyAt100;

  /// True once player finished Tray of Three (`w3_l06`) with all 3 cups > 80%.
  final bool trayOfThreeAllAbove80;

  /// Lifetime spill fraction intercepted by the Coaster perk.
  final double coasterTotalAbsorbed;

  /// Total deliveries completed with zero spill (`< 0.5%`).
  final int deliveredZeroSpillCount;

  /// Serializes the full snapshot to a JSON map.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'marathonTop10': marathonTop10.map((e) => e.toJson()).toList(),
    'dailyStreak': dailyStreak,
    'bestDailyStreak': bestDailyStreak,
    'lastOfficialUtcDay': lastOfficialUtcDay,
    'dailyRecords': {
      for (final entry in dailyRecords.entries)
        '${entry.key}': entry.value.toJson(),
    },
    'unlockedAchievements': unlockedAchievements,
    'totalSneakySips': totalSneakySips,
    'relayMatchesCompleted': relayMatchesCompleted,
    'marathonBestMeters': marathonBestMeters,
    'marathonBestCheckpoints': marathonBestCheckpoints,
    'survivedMonkeyAt100': survivedMonkeyAt100,
    'trayOfThreeAllAbove80': trayOfThreeAllAbove80,
    'coasterTotalAbsorbed': coasterTotalAbsorbed,
    'deliveredZeroSpillCount': deliveredZeroSpillCount,
  };

  /// Returns an updated snapshot copy.
  SaveSnapshot copyWith({
    List<MarathonScoreEntry>? marathonTop10,
    int? dailyStreak,
    int? bestDailyStreak,
    int? lastOfficialUtcDay,
    Map<int, DailyRecord>? dailyRecords,
    Map<String, String>? unlockedAchievements,
    int? totalSneakySips,
    int? relayMatchesCompleted,
    double? marathonBestMeters,
    int? marathonBestCheckpoints,
    bool? survivedMonkeyAt100,
    bool? trayOfThreeAllAbove80,
    double? coasterTotalAbsorbed,
    int? deliveredZeroSpillCount,
  }) {
    return SaveSnapshot(
      marathonTop10: marathonTop10 ?? this.marathonTop10,
      dailyStreak: dailyStreak ?? this.dailyStreak,
      bestDailyStreak: bestDailyStreak ?? this.bestDailyStreak,
      lastOfficialUtcDay: lastOfficialUtcDay ?? this.lastOfficialUtcDay,
      dailyRecords: dailyRecords ?? this.dailyRecords,
      unlockedAchievements: unlockedAchievements ?? this.unlockedAchievements,
      totalSneakySips: totalSneakySips ?? this.totalSneakySips,
      relayMatchesCompleted:
          relayMatchesCompleted ?? this.relayMatchesCompleted,
      marathonBestMeters: marathonBestMeters ?? this.marathonBestMeters,
      marathonBestCheckpoints:
          marathonBestCheckpoints ?? this.marathonBestCheckpoints,
      survivedMonkeyAt100: survivedMonkeyAt100 ?? this.survivedMonkeyAt100,
      trayOfThreeAllAbove80:
          trayOfThreeAllAbove80 ?? this.trayOfThreeAllAbove80,
      coasterTotalAbsorbed: coasterTotalAbsorbed ?? this.coasterTotalAbsorbed,
      deliveredZeroSpillCount:
          deliveredZeroSpillCount ?? this.deliveredZeroSpillCount,
    );
  }
}

/// Abstract persistence boundary for replay scores, daily streaks, and badges.
abstract class SaveStore {
  /// Shared process-wide default store used unless overridden by DI/tests.
  static SaveStore instance = InMemorySaveStore();

  /// Loads the latest persisted snapshot synchronously or from cache.
  SaveSnapshot loadSnapshot();

  /// Saves [snapshot] durably.
  void saveSnapshot(SaveSnapshot snapshot);

  /// Exports serialized JSON state for debugging or device backup.
  String exportJson();

  /// Restores state from a previously exported JSON payload.
  void importJson(String rawJson);

  /// Wipes all saved replay & achievement state back to defaults.
  void clear();
}

/// Stubbed pure-Dart in-memory [SaveStore] preserving JSON serialization
/// contracts across headless unit runs and single-session play.
class InMemorySaveStore implements SaveStore {
  /// Creates an in-memory save store seeded with optional [initial] state.
  InMemorySaveStore({SaveSnapshot initial = const SaveSnapshot()})
    : _encoded = jsonEncode(initial.toJson());

  String _encoded;

  @override
  SaveSnapshot loadSnapshot() {
    final decoded = jsonDecode(_encoded) as Map<String, dynamic>;
    return SaveSnapshot.fromJson(decoded);
  }

  @override
  void saveSnapshot(SaveSnapshot snapshot) {
    _encoded = jsonEncode(snapshot.toJson());
  }

  @override
  String exportJson() => _encoded;

  @override
  void importJson(String rawJson) {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    // Validate schema eagerly before swapping state.
    final validated = SaveSnapshot.fromJson(decoded);
    _encoded = jsonEncode(validated.toJson());
  }

  @override
  void clear() {
    _encoded = jsonEncode(const SaveSnapshot().toJson());
  }
}

/// Helper computing UTC calendar arithmetic for Daily Delivery streaks.
abstract final class DailyCalendar {
  /// Formats [date] into canonical `YYYYMMDD` UTC seed.
  static int utcDayKey(DateTime date) {
    final utc = date.toUtc();
    return utc.year * 10000 + utc.month * 100 + utc.day;
  }

  /// Parses a `YYYYMMDD` key back into a UTC midnight `DateTime`.
  static DateTime dateFromUtcKey(int key) {
    final year = key ~/ 10000;
    final month = (key ~/ 100) % 100;
    final day = key % 100;
    return DateTime.utc(year, month, day);
  }

  /// Formats `YYYYMMDD` into `YYYY-MM-DD` for display on Share Cards.
  static String formatIsoDate(int key) {
    final d = dateFromUtcKey(key);
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  /// Returns true when [currentKey] is the exact UTC calendar day after [prevKey].
  static bool isNextConsecutiveUtcDay(int prevKey, int currentKey) {
    final prev = dateFromUtcKey(prevKey);
    final next = DateTime.utc(prev.year, prev.month, prev.day + 1);
    return utcDayKey(next) == currentKey;
  }
}
