/// Level completion scoring calculator and result telemetry model.
library;

import 'dart:math' as math;

import '../core/config.dart';
import '../data/level_spec.dart';
import '../sim/character_state.dart';

/// Final delivery / spill summary computed when a level concludes.
class LevelScore {
  /// Creates a score summary snapshot.
  const LevelScore({
    required this.levelId,
    required this.finalPercent,
    required this.spilledFraction,
    required this.steadiness,
    required this.paceBonus,
    required this.stars,
    required this.isZeroSpill,
    required this.tips,
    required this.sneakySipCount,
    required this.elapsedSeconds,
    required this.didSpillFail,
    required this.reaction,
    this.specialOrderMatched = false,
    this.droppedCherry = false,
    this.cupTipMultiplier = 1.0,
    this.coasterAbsorbedFraction = 0.0,
  });

  /// Completed or failed level ID.
  final String levelId;

  /// Remaining liquid ratio in `[0, 1]` relative to initial glass fill
  /// (after deducting any Milkshake cherry drop penalty).
  final double finalPercent;

  /// Spilled liquid ratio relative to initial glass fill (plus cherry penalty).
  final double spilledFraction;

  /// Normalized smoothness (`1.0 - averageSloshEnergy`) in `[0, 1]`.
  final double steadiness;

  /// Bonus ratio earned for beating target course pace time cleanly.
  final double paceBonus;

  /// Stars earned (`0..3`) checked against `LevelSpec.starThresholds`.
  final int stars;

  /// True when cumulative spilled fraction remained `< 0.5%` and cherry intact.
  final bool isZeroSpill;

  /// Earned coin tips including cup multiplier & Special Order `+20%` bonus.
  final int tips;

  /// Count of emergency sneaky sips taken during delivery.
  final int sneakySipCount;

  /// Run duration in seconds.
  final double elapsedSeconds;

  /// True when glass drained below minimum threshold mid-run.
  final bool didSpillFail;

  /// Customer reaction bucket based on delivered fill percentage.
  final CustomerReaction reaction;

  /// True when player picked and delivered the customer's Special Order drink.
  final bool specialOrderMatched;

  /// True when a Milkshake cherry tumbled off during the run (`-8%` penalty).
  final bool droppedCherry;

  /// Tip scalar applied by the chosen cup (e.g. `0.50` for Lidded Paper Cup).
  final double cupTipMultiplier;

  /// Total spill fraction intercepted cleanly by a Coaster perk.
  final double coasterAbsorbedFraction;

  /// Whether at least 1 star was earned on delivery.
  bool get isCleared => !didSpillFail && stars >= 1;
}

/// Evaluates deliveries according to the canonical Game Bible formula.
abstract final class ScoringCalculator {
  /// Computes [LevelScore] for [level].
  ///
  /// Tips follow:
  /// `floor(base * percent^2 * (1 + streakBonus) * sipPenalty * cupTipMultiplier * specialOrderBonus)`.
  static LevelScore compute({
    required LevelSpec level,
    required double remainingFraction,
    required double spilledFraction,
    required double averageSloshEnergy,
    required double elapsedSeconds,
    required int sneakySipCount,
    int winStreak = 0,
    double baseTips = LevelConfig.baseTipCoins,
    bool didSpillFail = false,
    double cherryPenaltyFraction = 0.0,
    double cupTipMultiplier = 1.0,
    bool specialOrderMatched = false,
    double coasterAbsorbedFraction = 0.0,
  }) {
    final safeCherryPenalty = math.max(0.0, cherryPenaltyFraction);
    final droppedCherry = safeCherryPenalty > 0.0;

    final finalPercent = didSpillFail
        ? 0.0
        : (remainingFraction - safeCherryPenalty).clamp(0.0, 1.0);
    final safeSpilled = math.max(0.0, spilledFraction) + safeCherryPenalty;
    final steadiness = (1.0 - averageSloshEnergy).clamp(0.0, 1.0);

    final parTime =
        level.lengthMeters /
        math.max(0.5, level.baseSpeed * PaceConfig.baseWalkSpeedMetersPerSec);
    final safeElapsed = math.max(0.5, elapsedSeconds);
    final speedMargin = ((parTime - safeElapsed) / parTime).clamp(0.0, 0.5);
    final paceBonus = didSpillFail ? 0.0 : speedMargin * 0.5;

    final int stars;
    if (didSpillFail) {
      stars = 0;
    } else if (finalPercent >= level.starThresholds[2]) {
      stars = 3;
    } else if (finalPercent >= level.starThresholds[1]) {
      stars = 2;
    } else if (finalPercent >= level.starThresholds[0]) {
      stars = 1;
    } else {
      stars = 0;
    }

    final isZeroSpill =
        !didSpillFail &&
        !droppedCherry &&
        safeSpilled < LevelConfig.zeroSpillMaxFraction;

    final streakBonus =
        (math.max(0, winStreak) * LevelConfig.streakBonusPerLevel).clamp(
          0.0,
          LevelConfig.maxStreakBonus,
        );
    final sipPenalty = math.pow(
      LevelConfig.sipTipPenaltyFactor,
      math.max(0, sneakySipCount),
    );
    final specialBonus = specialOrderMatched
        ? LevelConfig.specialOrderBonusMultiplier
        : 1.0;
    final rawTips =
        baseTips *
        (finalPercent * finalPercent) *
        (1.0 + streakBonus) *
        sipPenalty *
        cupTipMultiplier *
        specialBonus;
    final tips = math.max(0, rawTips.floor());

    return LevelScore(
      levelId: level.id,
      finalPercent: finalPercent,
      spilledFraction: safeSpilled,
      steadiness: steadiness,
      paceBonus: paceBonus,
      stars: stars,
      isZeroSpill: isZeroSpill,
      tips: tips,
      sneakySipCount: sneakySipCount,
      elapsedSeconds: elapsedSeconds,
      didSpillFail: didSpillFail,
      reaction: didSpillFail
          ? CustomerReaction.furious
          : CustomerReaction.fromRemainingFraction(finalPercent),
      specialOrderMatched: specialOrderMatched,
      droppedCherry: droppedCherry,
      cupTipMultiplier: cupTipMultiplier,
      coasterAbsorbedFraction: coasterAbsorbedFraction,
    );
  }
}
