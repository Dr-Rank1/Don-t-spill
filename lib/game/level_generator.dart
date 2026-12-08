/// Seed-deterministic procedural generator for Endless & Daily challenge levels.
library;

import 'dart:math' as math;

import '../core/config.dart';
import '../data/level_spec.dart';
import '../sim/character_state.dart';
import '../sim/glass_shape.dart';
import '../sim/hazards.dart';
import '../sim/liquid_spec.dart';

/// Generates deterministic, validated [LevelSpec] courses for Endless and Daily modes.
///
/// Enforces:
/// - Minimum `0.9 s` time gap between consecutive hazards
/// - Minimum `1.2 s` time gap between consecutive high-impulse shocks
/// - Gradual hazard unlocking as [difficulty] increases from `0.0 -> 1.0+`
class LevelGenerator {
  /// Creates a deterministic level generator for [world], [difficulty] (`0..1+`), and [seed].
  LevelGenerator({
    required String world,
    required double difficulty,
    required this.seed,
  }) : worldId = LevelSpec.resolveWorldId(world),
       difficulty = difficulty.clamp(0.0, 1.5);

  /// Canonical target world identifier (`mama_chai_stall` .. `orbit_cafe`).
  final String worldId;

  /// Difficulty factor in `[0.0, 1.5]`.
  final double difficulty;

  /// Deterministic RNG seed.
  final int seed;

  /// Computes the canonical `YYYYMMDD` UTC seed for a Daily Delivery date so
  /// players across all time zones receive the identical course.
  static int dailySeedForDate(DateTime date) {
    final utc = date.toUtc();
    return utc.year * 10000 + utc.month * 100 + utc.day;
  }

  /// Generates a playable, validated [LevelSpec].
  LevelSpec generate({
    String? customId,
    int? waveIndex,
    bool isDaily = false,
  }) {
    final rng = math.Random(seed ^ (waveIndex ?? 0) * 7919);
    final d = difficulty.clamp(0.0, 1.25);

    final baseSpeed = (0.95 + d * 0.25).clamp(0.85, 1.30);
    final metersPerSec = baseSpeed * PaceConfig.baseWalkSpeedMetersPerSec;
    final lengthMeters = (36.0 + d * 28.0).clamp(36.0, 72.0);
    final fill = (0.80 + (d * 0.08)).clamp(0.80, 0.88);

    final drink = _pickDrink(worldId, rng);
    final cup = _pickCup(worldId, d, rng);
    final customer = CustomerArchetype.values[rng.nextInt(CustomerArchetype.values.length)];

    // Unlock hazard pool gradually with difficulty + world theme flavor.
    final pool = _unlockedPoolFor(worldId: worldId, difficulty: d);

    final events = <HazardEventSpec>[];
    final minGapMeters = LevelConfig.minHazardGapSeconds * metersPerSec;
    final minBigImpulseGapMeters =
        LevelConfig.minBigImpulseGapSeconds * metersPerSec;

    // Leave generous opening calm stretch (~5-6 s) and ending delivery stretch (~4 s).
    var cursorMeters = 6.5;
    final endCutoffMeters = lengthMeters - 5.5;
    final densitySpacingBonus = math.max(1.2, 4.6 - d * 2.5);

    var prevBigImpulse = false;
    var placedRestStop = false;

    while (cursorMeters < endCutoffMeters) {
      // Optional rest stop around halfway if course is >= 48 m and fatigue present.
      if (!placedRestStop &&
          d >= 0.45 &&
          cursorMeters >= lengthMeters * 0.46 &&
          cursorMeters <= lengthMeters * 0.62) {
        events.add(
          HazardEventSpec(
            atMeters: double.parse(cursorMeters.toStringAsFixed(2)),
            type: HazardType.restStop,
            magnitude: 0.0,
            durationSeconds: LevelConfig.restStopDurationSeconds,
            direction: 1,
            telegraphDistanceMeters: HazardType.restStop.defaultTelegraphDistanceMeters,
          ),
        );
        placedRestStop = true;
        cursorMeters +=
            LevelConfig.restStopDurationSeconds * metersPerSec +
            math.max(minBigImpulseGapMeters, 2.0);
        prevBigImpulse = false;
        continue;
      }

      var chosenType = pool[rng.nextInt(pool.length)];
      // Enforce never placing two big impulses within 1.2 s of each other.
      if (prevBigImpulse && chosenType.isBigImpulse && pool.length > 1) {
        final calmer = pool.where((t) => !t.isBigImpulse).toList();
        if (calmer.isNotEmpty) {
          chosenType = calmer[rng.nextInt(calmer.length)];
        }
      }

      final mag = (0.35 + d * 0.45 + rng.nextDouble() * 0.14).clamp(0.32, 0.90);
      final dir = rng.nextBool() ? 1 : -1;
      final duration = chosenType.defaultDurationSeconds;
      final telegraphDist = math.max(
        chosenType.defaultTelegraphDistanceMeters,
        LevelConfig.minTelegraphLeadSeconds * metersPerSec + 0.35,
      );

      events.add(
        HazardEventSpec(
          atMeters: double.parse(cursorMeters.toStringAsFixed(2)),
          type: chosenType,
          magnitude: double.parse(mag.toStringAsFixed(2)),
          durationSeconds: duration,
          direction: dir,
          telegraphDistanceMeters: double.parse(telegraphDist.toStringAsFixed(2)),
          periodSeconds: chosenType == HazardType.waveRoll
              ? 3.2 + rng.nextDouble() * 1.5
              : 4.0,
        ),
      );

      final isBig = chosenType.isBigImpulse;
      final durationMeters = duration * metersPerSec;
      final stepMeters =
          durationMeters +
          (isBig ? minBigImpulseGapMeters : minGapMeters) +
          rng.nextDouble() * densitySpacingBonus;

      prevBigImpulse = isBig;
      cursorMeters += stepMeters;
    }

    final prefix = isDaily ? 'daily' : 'endless';
    final spec = LevelSpec(
      id: customId ?? '${prefix}_${worldId}_$seed',
      title: isDaily
          ? 'Daily Shift'
          : 'Endless Shift #${waveIndex ?? 1}',
      subtitle: 'Seed $seed • ${(d * 100).round()}% chaos',
      worldId: worldId,
      drink: drink,
      cup: cup,
      fill: double.parse(fill.toStringAsFixed(2)),
      lengthMeters: double.parse(lengthMeters.toStringAsFixed(1)),
      baseSpeed: double.parse(baseSpeed.toStringAsFixed(2)),
      starThresholds: const <double>[0.58, 0.78, 0.92],
      customer: customer,
      events: List<HazardEventSpec>.unmodifiable(events),
      ambientFatigueStrength: d >= 0.55 ? (d - 0.45) * 0.55 : 0.0,
    );

    LevelValidator.assertValid(spec);
    return spec;
  }

  static List<HazardType> _unlockedPoolFor({
    required String worldId,
    required double difficulty,
  }) {
    final pool = <HazardType>[HazardType.speedBump];
    if (difficulty >= 0.15) {
      pool.add(HazardType.pothole);
    }
    if (difficulty >= 0.28) {
      pool.add(HazardType.gust);
    }
    if (difficulty >= 0.44) {
      pool.add(HazardType.shove);
      pool.add(HazardType.stairs);
    }
    if (difficulty >= 0.55) {
      switch (worldId) {
        case 'matatu_ride':
          pool.addAll(const <HazardType>[HazardType.brake, HazardType.launch]);
          break;
        case 'lamu_dhow':
          pool.add(HazardType.waveRoll);
          break;
        case 'mara_sundowner':
          pool.add(HazardType.monkeyAmbush);
          break;
        case 'orbit_cafe':
          pool.add(HazardType.lowGPulse);
          break;
        case 'harambee_wedding':
          pool.addAll(const <HazardType>[HazardType.gust, HazardType.shove]);
          break;
        default:
          pool.add(HazardType.pothole);
      }
    }
    if (difficulty >= 0.78) {
      pool.add(HazardType.tremor);
    }
    return pool;
  }

  static LiquidSpec _pickDrink(String worldId, math.Random rng) => switch (worldId) {
    'mama_chai_stall' => rng.nextBool() ? LiquidSpec.chai : LiquidSpec.water,
    'matatu_ride' => rng.nextBool() ? LiquidSpec.soda : LiquidSpec.icedDrink,
    'harambee_wedding' =>
      rng.nextBool() ? LiquidSpec.milkshake : LiquidSpec.honeyTea,
    'lamu_dhow' => rng.nextBool() ? LiquidSpec.mangoJuice : LiquidSpec.water,
    'mara_sundowner' =>
      rng.nextBool() ? LiquidSpec.honeyTea : LiquidSpec.icedDrink,
    'orbit_cafe' => LiquidSpec.glowingPotion,
    _ => LiquidSpec.presets[rng.nextInt(LiquidSpec.presets.length)],
  };

  static GlassShape _pickCup(
    String worldId,
    double difficulty,
    math.Random rng,
  ) {
    if (difficulty < 0.25) {
      return GlassShape.tumbler;
    }
    return switch (worldId) {
      'mama_chai_stall' => rng.nextBool() ? GlassShape.tallGlass : GlassShape.tumbler,
      'matatu_ride' => rng.nextBool() ? GlassShape.paperCup : GlassShape.tumbler,
      'harambee_wedding' =>
        rng.nextBool() ? GlassShape.wideBowl : GlassShape.mug,
      'lamu_dhow' => rng.nextBool() ? GlassShape.paperCup : GlassShape.wideBowl,
      _ => GlassShape.values[rng.nextInt(GlassShape.values.length)],
    };
  }
}
