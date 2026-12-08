/// Replay & local persistence coordinator for Marathon, Daily Delivery,
/// Pass-and-Play Relay, and all 20 Achievements.
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../data/save_store.dart';
import 'achievements.dart';
import 'scoring.dart';

/// Outcome returned when recording a Daily Delivery shift.
class DailySubmissionResult {
  /// Creates a daily submission summary.
  const DailySubmissionResult({
    required this.utcDayKey,
    required this.isOfficialAttempt,
    required this.record,
    required this.streak,
    required this.newlyUnlocked,
  });

  /// Canonical `YYYYMMDD` UTC seed.
  final int utcDayKey;

  /// True for the first run of the UTC day; false for unlimited practice runs.
  final bool isOfficialAttempt;

  /// Updated record for [utcDayKey].
  final DailyRecord record;

  /// Current consecutive UTC streak after recording.
  final int streak;

  /// Any achievements unlocked by this run.
  final List<AchievementSpec> newlyUnlocked;
}

/// Manages local persistence for Endless Marathon, Daily Delivery, Relay stats,
/// and Achievements via an injected [SaveStore].
class ReplayProgress extends ChangeNotifier {
  /// Creates a [ReplayProgress] backed by [store].
  ReplayProgress({SaveStore? store, DateTime Function()? nowProvider})
    : _store = store ?? SaveStore.instance,
      _now = nowProvider ?? (() => DateTime.now().toUtc()) {
    _snapshot = _store.loadSnapshot();
  }

  final SaveStore _store;
  final DateTime Function() _now;
  late SaveSnapshot _snapshot;
  final Queue<AchievementSpec> _toastQueue = Queue<AchievementSpec>();

  /// Current persisted snapshot.
  SaveSnapshot get snapshot => _snapshot;

  /// Top 10 local Marathon runs sorted descending by score.
  List<MarathonScoreEntry> get marathonTop10 => _snapshot.marathonTop10;

  /// Current consecutive UTC Daily Delivery streak.
  int get dailyStreak => _snapshot.dailyStreak;

  /// Highest consecutive UTC Daily Delivery streak achieved.
  int get bestDailyStreak => _snapshot.bestDailyStreak;

  /// Today's UTC calendar key (`YYYYMMDD`).
  int get todayUtcKey => DailyCalendar.utcDayKey(_now());

  /// Daily record for [todayUtcKey], if any attempt has finished today.
  DailyRecord? get todayDailyRecord => _snapshot.dailyRecords[todayUtcKey];

  /// Daily record for an explicit [utcDate].
  DailyRecord? recordForUtcDate(DateTime utcDate) =>
      _snapshot.dailyRecords[DailyCalendar.utcDayKey(utcDate)];

  /// Whether today's single official UTC Daily Delivery attempt has been used.
  bool get hasUsedOfficialDailyToday =>
      todayDailyRecord?.officialCompleted ?? false;

  /// Unlocked achievement map (`storageKey -> ISO timestamp`).
  Map<String, String> get unlockedAchievements =>
      _snapshot.unlockedAchievements;

  /// Count of unlocked achievements (`0..20`).
  int get unlockedCount => _snapshot.unlockedAchievements.length;

  /// True when achievement [id] is unlocked.
  bool isUnlocked(AchievementId id) {
    final spec = AchievementCatalog.byId(id);
    return _snapshot.unlockedAchievements.containsKey(spec.storageKey);
  }

  /// Next queued unlocked badge toast, or null when empty.
  AchievementSpec? consumeNextUnlockedToast() {
    if (_toastQueue.isEmpty) {
      return null;
    }
    return _toastQueue.removeFirst();
  }

  /// Pending toast count for HUD display.
  int get pendingToastCount => _toastQueue.length;

  /// Reloads state from [SaveStore] (useful after external restore/import).
  void reloadFromStore() {
    _snapshot = _store.loadSnapshot();
    notifyListeners();
  }

  /// Hydrates [snapshot] directly and synchronizes the backing [SaveStore].
  void applySnapshot(SaveSnapshot snapshot) {
    _snapshot = snapshot;
    _store.saveSnapshot(snapshot);
    notifyListeners();
  }

  /// Records a completed or banked Endless Marathon run into the local Top 10.
  ({
    MarathonScoreEntry entry,
    int? rankIndex,
    List<AchievementSpec> newlyUnlocked,
  })
  recordMarathonRun({
    required double distanceMeters,
    required double remainingFraction,
    required String drinkId,
    required String cupId,
    required Map<String, int> bestStarsByLevel,
  }) {
    final checkpointsReached = math.max(0, distanceMeters ~/ 200);
    final entry = MarathonScoreEntry(
      score: MarathonScoreEntry.computeScore(
        distanceMeters: distanceMeters,
        remainingFraction: remainingFraction,
      ),
      distanceMeters: distanceMeters,
      remainingFraction: remainingFraction.clamp(0.0, 1.0),
      checkpointsReached: checkpointsReached,
      recordedAtIso: _now().toUtc().toIso8601String(),
      drinkId: drinkId,
      cupId: cupId,
    );

    final list = List<MarathonScoreEntry>.from(_snapshot.marathonTop10)
      ..add(entry)
      ..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) {
          return byScore;
        }
        return b.distanceMeters.compareTo(a.distanceMeters);
      });

    final capped = list
        .take(SaveSnapshot.maxMarathonEntries)
        .toList(growable: false);
    final rank = capped.indexWhere(
      (e) => identical(e, entry) || (e.recordedAtIso == entry.recordedAtIso && e.score == entry.score),
    );

    _snapshot = _snapshot.copyWith(
      marathonTop10: capped,
      marathonBestMeters: math.max(_snapshot.marathonBestMeters, distanceMeters),
      marathonBestCheckpoints: math.max(
        _snapshot.marathonBestCheckpoints,
        checkpointsReached,
      ),
    );

    final newly = _evaluateAndPersist(bestStarsByLevel: bestStarsByLevel);
    return (
      entry: entry,
      rankIndex: rank >= 0 ? rank : null,
      newlyUnlocked: newly,
    );
  }

  /// Records a finished Daily Delivery attempt for [utcDate] (default: now UTC).
  ///
  /// The very first run completed on a UTC calendar day records the official
  /// score and advances the consecutive UTC streak. Subsequent runs on the same
  /// UTC day increment `practiceRunsCount` without modifying official metrics.
  DailySubmissionResult recordDailyRun({
    required LevelScore score,
    required String drinkId,
    required String cupId,
    required String emojiSummary,
    required Map<String, int> bestStarsByLevel,
    DateTime? utcDate,
    bool survivedMonkeyAmbushAt100 = false,
  }) {
    final now = (utcDate ?? _now()).toUtc();
    final dayKey = DailyCalendar.utcDayKey(now);
    final existing =
        _snapshot.dailyRecords[dayKey] ?? DailyRecord(utcDayKey: dayKey);
    final records = Map<int, DailyRecord>.from(_snapshot.dailyRecords);

    final bool isOfficial = !existing.officialCompleted;
    late final DailyRecord updatedRecord;
    var streak = _snapshot.dailyStreak;
    var bestStreak = _snapshot.bestDailyStreak;
    var lastDay = _snapshot.lastOfficialUtcDay;

    if (isOfficial) {
      updatedRecord = existing.copyWith(
        officialCompleted: true,
        officialPercent: score.finalPercent,
        officialSteadiness: score.steadiness,
        officialStars: score.stars,
        officialTips: score.tips,
        officialSneakySips: score.sneakySipCount,
        officialDroppedCherry: score.droppedCherry,
        officialDidSpillFail: score.didSpillFail,
        officialEmojiSummary: emojiSummary,
        officialDrinkId: drinkId,
        officialCupId: cupId,
      );
      if (lastDay == null) {
        streak = 1;
      } else if (lastDay == dayKey) {
        streak = math.max(1, streak);
      } else if (DailyCalendar.isNextConsecutiveUtcDay(lastDay, dayKey)) {
        streak += 1;
      } else {
        streak = 1;
      }
      bestStreak = math.max(bestStreak, streak);
      lastDay = dayKey;
    } else {
      updatedRecord = existing.copyWith(
        practiceRunsCount: existing.practiceRunsCount + 1,
      );
    }

    records[dayKey] = updatedRecord;
    _snapshot = _snapshot.copyWith(
      dailyRecords: records,
      dailyStreak: streak,
      bestDailyStreak: bestStreak,
      lastOfficialUtcDay: lastDay,
    );

    final newly = _evaluateAndPersist(
      bestStarsByLevel: bestStarsByLevel,
      run: AchievementRunContext(
        score: score,
        drinkId: drinkId,
        cupId: cupId,
        survivedMonkeyAmbushAt100: survivedMonkeyAmbushAt100,
      ),
    );

    return DailySubmissionResult(
      utcDayKey: dayKey,
      isOfficialAttempt: isOfficial,
      record: updatedRecord,
      streak: streak,
      newlyUnlocked: newly,
    );
  }

  /// Records a completed 2-player Pass-and-Play Relay match.
  List<AchievementSpec> recordRelayCompleted({
    required Map<String, int> bestStarsByLevel,
  }) {
    _snapshot = _snapshot.copyWith(
      relayMatchesCompleted: _snapshot.relayMatchesCompleted + 1,
    );
    return _evaluateAndPersist(bestStarsByLevel: bestStarsByLevel);
  }

  /// Evaluates campaign run outcomes & achievement unlocks and saves snapshot.
  List<AchievementSpec> recordCampaignRun({
    required AchievementRunContext run,
    required Map<String, int> bestStarsByLevel,
  }) {
    return _evaluateAndPersist(
      bestStarsByLevel: bestStarsByLevel,
      run: run,
    );
  }

  /// Clears persisted replay state back to factory defaults.
  void resetAll() {
    _store.clear();
    _snapshot = _store.loadSnapshot();
    _toastQueue.clear();
    notifyListeners();
  }

  List<AchievementSpec> _evaluateAndPersist({
    required Map<String, int> bestStarsByLevel,
    AchievementRunContext? run,
  }) {
    final res = AchievementCatalog.evaluate(
      snapshot: _snapshot,
      bestStarsByLevel: bestStarsByLevel,
      run: run,
      nowUtc: _now(),
    );
    _snapshot = res.snapshot;
    if (res.newlyUnlocked.isNotEmpty) {
      _toastQueue.addAll(res.newlyUnlocked);
    }
    _store.saveSnapshot(_snapshot);
    notifyListeners();
    return res.newlyUnlocked;
  }
}
