/// Pure offline analytics interface and per-level tuning telemetry store.
///
/// Tracks attempts, fail x-positions, final remaining percentages, steadiness,
/// and the hazard that caused each run's first spill so levels can be balanced
/// without network calls or third-party SDK dependencies. Swapping in Firebase
/// Analytics later is a single adapter implementing [AnalyticsService].
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Backend-agnostic analytics sink for gameplay & monetization tuning events.
abstract class AnalyticsService {
  /// Records that a playable attempt started for [levelId].
  void logLevelAttemptStart({required String levelId});

  /// Records a spill event occurring at normalized course position [normalizedCourseX]
  /// (`0..1`), optionally attributed to an active [hazardType].
  void logSpillEvent({
    required String levelId,
    required double normalizedCourseX,
    String? hazardType,
  });

  /// Records completion or failure telemetry at end of run.
  void logLevelEnded({
    required String levelId,
    required double finalPercent,
    required double steadiness,
    required bool didSpillFail,
    double? failXNorm,
    String? firstSpillHazard,
  });

  /// Records an optional in-game tip/unlock purchase.
  void logPurchase({
    required String itemId,
    required String category,
    required int costTips,
  });

  /// Records a local ad policy/delivery event for fair-monetization auditing.
  void logAdEvent({
    required String adType,
    required String placement,
    required String outcome,
  });
}

/// Aggregated tuning statistics collected locally for a single level.
class LevelTuningStats {
  /// Creates stats for [levelId].
  LevelTuningStats({
    required this.levelId,
    this.attempts = 0,
    this.fails = 0,
    List<double>? failXPositions,
    List<int>? spillBins,
    List<double>? finalPercents,
    List<double>? steadinessSamples,
    Map<String, int>? firstSpillHazards,
  }) : failXPositions = List<double>.from(
         failXPositions ?? const <double>[],
       ),
       spillBins = List<int>.from(
         spillBins ?? List<int>.filled(LocalStats.heatmapBinCount, 0),
       ),
       finalPercents = List<double>.from(finalPercents ?? const <double>[]),
       steadinessSamples = List<double>.from(
         steadinessSamples ?? const <double>[],
       ),
       firstSpillHazards = Map<String, int>.from(
         firstSpillHazards ?? const <String, int>{},
       ) {
    while (this.spillBins.length < LocalStats.heatmapBinCount) {
      this.spillBins.add(0);
    }
  }

  /// Parses stats from saved JSON.
  factory LevelTuningStats.fromJson(String levelId, Map<String, dynamic> json) {
    final rawFails = json['failXPositions'] as List<dynamic>? ?? const <dynamic>[];
    final rawBins = json['spillBins'] as List<dynamic>? ?? const <dynamic>[];
    final rawPcts = json['finalPercents'] as List<dynamic>? ?? const <dynamic>[];
    final rawSteady =
        json['steadinessSamples'] as List<dynamic>? ?? const <dynamic>[];
    final rawHaz =
        json['firstSpillHazards'] as Map<String, dynamic>? ??
        const <String, dynamic>{};

    return LevelTuningStats(
      levelId: levelId,
      attempts: (json['attempts'] as num?)?.toInt() ?? 0,
      fails: (json['fails'] as num?)?.toInt() ?? 0,
      failXPositions: rawFails.map((e) => (e as num).toDouble()).toList(),
      spillBins: rawBins.map((e) => (e as num).toInt()).toList(),
      finalPercents: rawPcts.map((e) => (e as num).toDouble()).toList(),
      steadinessSamples: rawSteady.map((e) => (e as num).toDouble()).toList(),
      firstSpillHazards: {
        for (final entry in rawHaz.entries) entry.key: (entry.value as num).toInt(),
      },
    );
  }

  /// Level ID (`w1_l01`, `w3_l06`, etc.).
  final String levelId;

  /// Total starts recorded on this level.
  int attempts;

  /// Total spill failures (`didSpillFail`).
  int fails;

  /// Normalized course progress `[0..1]` where each failed run ended.
  final List<double> failXPositions;

  /// 10-bucket normalized position histogram of spill & fail events `[0..1]`.
  final List<int> spillBins;

  /// Final remaining percentage `[0..1]` recorded at the end of runs.
  final List<double> finalPercents;

  /// Average run steadiness `[0..1]` recorded per run.
  final List<double> steadinessSamples;

  /// Counts of hazards responsible for each run's first spill (`hazardType -> count`).
  final Map<String, int> firstSpillHazards;

  /// Mean final remaining percent across finished runs (`0..1`).
  double get averageFinalPercent => finalPercents.isEmpty
      ? 0.0
      : finalPercents.reduce((a, b) => a + b) / finalPercents.length;

  /// Mean steadiness across finished runs (`0..1`).
  double get averageSteadiness => steadinessSamples.isEmpty
      ? 0.0
      : steadinessSamples.reduce((a, b) => a + b) / steadinessSamples.length;

  /// Most frequent hazard that triggered the first spill, or null.
  String? get topFirstSpillHazard {
    if (firstSpillHazards.isEmpty) {
      return null;
    }
    var bestKey = '';
    var bestVal = -1;
    firstSpillHazards.forEach((k, v) {
      if (v > bestVal) {
        bestVal = v;
        bestKey = k;
      }
    });
    return bestKey.isEmpty ? null : bestKey;
  }

  /// Records a normalized spill or failure location into [spillBins].
  void recordSpillBin(double normalizedCourseX) {
    final x = normalizedCourseX.clamp(0.0, 0.9999);
    final idx = (x * LocalStats.heatmapBinCount).floor().clamp(
      0,
      LocalStats.heatmapBinCount - 1,
    );
    spillBins[idx] += 1;
  }

  /// Serializes this level's tuning data to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'attempts': attempts,
    'fails': fails,
    'failXPositions': failXPositions,
    'spillBins': spillBins,
    'finalPercents': finalPercents,
    'steadinessSamples': steadinessSamples,
    'firstSpillHazards': firstSpillHazards,
  };
}

/// Pure-local [AnalyticsService] storing per-level balance telemetry in memory
/// and synchronizing cleanly with [SaveService].
class LocalStats extends ChangeNotifier implements AnalyticsService {
  /// Number of spatial buckets (`0..1` course progress) shown per level heatmap.
  static const int heatmapBinCount = 10;

  static const int _maxStoredSamplesPerLevel = 60;

  final Map<String, LevelTuningStats> _statsByLevel =
      <String, LevelTuningStats>{};
  final Set<String> _firstSpillLoggedForActiveAttempt = <String>{};
  final List<Map<String, dynamic>> _recentAdLog = <Map<String, dynamic>>[];
  bool _notifyScheduled = false;
  bool _disposed = false;

  void _scheduleNotify() {
    if (_disposed || _notifyScheduled || !hasListeners) {
      return;
    }
    _notifyScheduled = true;
    // Coalesce and defer outside synchronous initState()/build() scopes so
    // ancestor InheritedProvider<LocalStats> never marks dirty mid-build.
    scheduleMicrotask(() {
      _notifyScheduled = false;
      if (!_disposed && hasListeners) {
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Unmodifiable view of all per-level tuning metrics.
  Map<String, LevelTuningStats> get statsByLevel =>
      Map<String, LevelTuningStats>.unmodifiable(_statsByLevel);

  /// Read-only list of recent ad/consent audit log entries (capped at 50).
  List<Map<String, dynamic>> get recentAdLog =>
      List<Map<String, dynamic>>.unmodifiable(_recentAdLog);

  /// Returns existing stats for [levelId] or creates an empty entry.
  LevelTuningStats statsFor(String levelId) =>
      _statsByLevel.putIfAbsent(levelId, () => LevelTuningStats(levelId: levelId));

  @override
  void logLevelAttemptStart({required String levelId}) {
    final s = statsFor(levelId);
    s.attempts += 1;
    _firstSpillLoggedForActiveAttempt.remove(levelId);
    _scheduleNotify();
  }

  @override
  void logSpillEvent({
    required String levelId,
    required double normalizedCourseX,
    String? hazardType,
  }) {
    final s = statsFor(levelId);
    s.recordSpillBin(normalizedCourseX);
    if (_firstSpillLoggedForActiveAttempt.add(levelId)) {
      final haz = (hazardType != null && hazardType.isNotEmpty)
          ? hazardType
          : 'balance_drift';
      s.firstSpillHazards[haz] = (s.firstSpillHazards[haz] ?? 0) + 1;
    }
    _scheduleNotify();
  }

  @override
  void logLevelEnded({
    required String levelId,
    required double finalPercent,
    required double steadiness,
    required bool didSpillFail,
    double? failXNorm,
    String? firstSpillHazard,
  }) {
    final s = statsFor(levelId);
    _appendBounded(s.finalPercents, finalPercent.clamp(0.0, 1.0));
    _appendBounded(s.steadinessSamples, steadiness.clamp(0.0, 1.0));
    if (firstSpillHazard != null &&
        firstSpillHazard.isNotEmpty &&
        _firstSpillLoggedForActiveAttempt.add(levelId)) {
      s.firstSpillHazards[firstSpillHazard] =
          (s.firstSpillHazards[firstSpillHazard] ?? 0) + 1;
    }
    if (didSpillFail) {
      s.fails += 1;
      if (failXNorm != null && failXNorm.isFinite) {
        final clamped = failXNorm.clamp(0.0, 1.0);
        _appendBounded(s.failXPositions, clamped);
        s.recordSpillBin(clamped);
      }
    }
    _firstSpillLoggedForActiveAttempt.remove(levelId);
    _scheduleNotify();
  }

  @override
  void logPurchase({
    required String itemId,
    required String category,
    required int costTips,
  }) {
    // Recorded cleanly for future Firebase adapter parity; zero network I/O.
  }

  @override
  void logAdEvent({
    required String adType,
    required String placement,
    required String outcome,
  }) {
    _recentAdLog.add(<String, dynamic>{
      'adType': adType,
      'placement': placement,
      'outcome': outcome,
      'ts': DateTime.now().toUtc().toIso8601String(),
    });
    if (_recentAdLog.length > 50) {
      _recentAdLog.removeAt(0);
    }
  }

  void _appendBounded(List<double> target, double value) {
    target.add(value);
    if (target.length > _maxStoredSamplesPerLevel) {
      target.removeRange(0, target.length - _maxStoredSamplesPerLevel);
    }
  }

  /// Clears all locally collected stats (typically paired with Save reset).
  void clear() {
    _statsByLevel.clear();
    _firstSpillLoggedForActiveAttempt.clear();
    _recentAdLog.clear();
    _scheduleNotify();
  }

  /// Serializes all tuning stats into JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'levels': {
      for (final entry in _statsByLevel.entries)
        entry.key: entry.value.toJson(),
    },
  };

  /// Restores saved stats cleanly from [json].
  void applyJson(Map<String, dynamic> json) {
    _statsByLevel.clear();
    _firstSpillLoggedForActiveAttempt.clear();
    final rawLevels =
        json['levels'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    for (final entry in rawLevels.entries) {
      _statsByLevel[entry.key] = LevelTuningStats.fromJson(
        entry.key,
        entry.value as Map<String, dynamic>,
      );
    }
    // Trim any unexpected legacy bin counts cleanly.
    for (final s in _statsByLevel.values) {
      if (s.spillBins.length > heatmapBinCount) {
        s.spillBins.removeRange(heatmapBinCount, s.spillBins.length);
      }
      while (s.failXPositions.length > _maxStoredSamplesPerLevel) {
        s.failXPositions.removeAt(0);
      }
      s.attempts = math.max(0, s.attempts);
      s.fails = math.max(0, s.fails);
    }
    _scheduleNotify();
  }

  /// Non-[Listenable] interface view safe to expose via plain `Provider<AnalyticsService>`.
  AnalyticsService asAnalyticsService() => _LocalStatsAnalyticsProxy(this);
}

class _LocalStatsAnalyticsProxy implements AnalyticsService {
  const _LocalStatsAnalyticsProxy(this._target);

  final LocalStats _target;

  @override
  void logLevelAttemptStart({required String levelId}) =>
      _target.logLevelAttemptStart(levelId: levelId);

  @override
  void logSpillEvent({
    required String levelId,
    required double normalizedCourseX,
    String? hazardType,
  }) => _target.logSpillEvent(
    levelId: levelId,
    normalizedCourseX: normalizedCourseX,
    hazardType: hazardType,
  );

  @override
  void logLevelEnded({
    required String levelId,
    required double finalPercent,
    required double steadiness,
    required bool didSpillFail,
    double? failXNorm,
    String? firstSpillHazard,
  }) => _target.logLevelEnded(
    levelId: levelId,
    finalPercent: finalPercent,
    steadiness: steadiness,
    didSpillFail: didSpillFail,
    failXNorm: failXNorm,
    firstSpillHazard: firstSpillHazard,
  );

  @override
  void logPurchase({
    required String itemId,
    required String category,
    required int costTips,
  }) => _target.logPurchase(
    itemId: itemId,
    category: category,
    costTips: costTips,
  );

  @override
  void logAdEvent({
    required String adType,
    required String placement,
    required String outcome,
  }) => _target.logAdEvent(
    adType: adType,
    placement: placement,
    outcome: outcome,
  );
}
