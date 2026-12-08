/// Deterministic endless street hazard generator for Endless Marathon mode.
///
/// Streams clean, physically spaced hazard chunks as Baraka advances past each
/// distance window, ramping difficulty continuously and placing a physical
/// 200 m checkpoint `rest_stop` table on every 200 m milestone.
library;

import 'dart:math' as math;

import '../core/config.dart';
import '../data/level_spec.dart';
import '../sim/character_state.dart';
import '../sim/glass_shape.dart';
import '../sim/hazards.dart';
import '../sim/liquid_spec.dart';

/// Stateless deterministic generator producing endless Marathon street chunks.
class MarathonGenerator {
  /// Creates a deterministic endless generator seeded by [seed].
  const MarathonGenerator({
    this.worldId = 'mama_chai_stall',
    this.seed = 2026,
    this.baseSpeed = 1.05,
  });

  /// Visual world theme used for the Marathon street.
  final String worldId;

  /// Base RNG seed so identical seeds replay the exact same endless course.
  final int seed;

  /// Base walking pace multiplier.
  final double baseSpeed;

  /// Distance interval (meters) between official Marathon checkpoints.
  static const double checkpointIntervalMeters = 200.0;

  /// Chunk length generated per lookahead pass (matches checkpoint interval).
  static const double chunkMeters = 200.0;

  /// Builds the initial Marathon [LevelSpec] plus chunk 0 events (`[0, 200)` m).
  LevelSpec buildInitialSpec({
    LiquidSpec? drink,
    GlassShape cup = GlassShape.tumbler,
  }) {
    final safeWorld = LevelSpec.resolveWorldId(worldId);
    final events = generateChunk(chunkIndex: 0);
    return LevelSpec(
      id: 'marathon_$seed',
      worldId: safeWorld,
      title: 'Endless Marathon',
      subtitle: 'Hold steady as long as you can — checkpoints every 200 m!',
      drink: drink ?? LiquidSpec.chai,
      cup: cup,
      fill: 0.85,
      lengthMeters: 240.0,
      baseSpeed: baseSpeed,
      starThresholds: const <double>[0.50, 0.72, 0.88],
      customer: CustomerArchetype.patientMzee,
      events: events,
      ambientFatigueStrength: 0.16,
      isBoss: false,
      allowDrinkChoice: true,
    );
  }

  /// Generates hazard events cleanly covering `[chunkIndex * 200, (chunkIndex + 1) * 200)` m,
  /// ending with a physical `rest_stop` checkpoint table at `(chunkIndex + 1) * 200 - 4` m.
  List<HazardEventSpec> generateChunk({required int chunkIndex}) {
    final chunkStart = chunkIndex * chunkMeters;
    final chunkEnd = chunkStart + chunkMeters;
    final rng = math.Random(seed ^ (chunkIndex * 7919 + 104729));
    final mps = baseSpeed * PaceConfig.baseWalkSpeedMetersPerSec;
    final minTelegraph = math.max(
      4.0,
      LevelConfig.minTelegraphLeadSeconds * mps + 0.4,
    );

    // Ramp difficulty smoothly from 0.22 in chunk 0 up toward 0.94 by 1,400 m.
    final difficulty = (0.22 + chunkIndex * 0.14).clamp(0.22, 0.94);
    final pool = _poolForDistance(chunkStart, difficulty);
    final events = <HazardEventSpec>[];

    // Safe first hazard cursor respecting telegraph distance.
    var cursor = chunkStart + (chunkIndex == 0 ? 8.5 : 6.0);
    final checkpointPos = chunkEnd - 4.0;

    while (cursor < checkpointPos - 8.5) {
      final type = pool[rng.nextInt(pool.length)];
      final prevBig = events.isNotEmpty && events.last.type.isBigImpulse;
      final minGapSec = (prevBig && type.isBigImpulse)
          ? LevelConfig.minBigImpulseGapSeconds + 0.35
          : LevelConfig.minHazardGapSeconds + 0.30;

      final dir = rng.nextBool() ? 1 : -1;
      final magnitude = (0.36 + difficulty * 0.46 + (rng.nextDouble() - 0.5) * 0.14)
          .clamp(0.32, 0.96);
      final duration = switch (type) {
        HazardType.waveRoll => 3.2 + rng.nextDouble() * 0.9,
        HazardType.gust => 1.6 + rng.nextDouble() * 1.1,
        HazardType.lowGPulse => 2.2 + rng.nextDouble() * 0.6,
        HazardType.tremor => 3.5 + rng.nextDouble() * 1.2,
        HazardType.brake || HazardType.launch => 1.25 + rng.nextDouble() * 0.35,
        _ => type.defaultDurationSeconds,
      };
      final period = type == HazardType.waveRoll
          ? 3.2 + rng.nextDouble() * 1.4
          : 4.0;

      events.add(
        HazardEventSpec(
          atMeters: cursor,
          type: type,
          magnitude: magnitude,
          durationSeconds: duration,
          direction: dir,
          telegraphDistanceMeters: math.max(
            minTelegraph,
            type.defaultTelegraphDistanceMeters,
          ),
          periodSeconds: period,
        ),
      );

      final extraBreatherSec = (1.6 - difficulty * 0.75).clamp(0.45, 1.8) +
          rng.nextDouble() * 1.1;
      final totalAdvanceMeters = (duration + minGapSec + extraBreatherSec) * mps;
      cursor += math.max(6.2, totalAdvanceMeters);
    }

    // Place official 200 m checkpoint rest table near the end of each 200 m segment.
    events.add(
      HazardEventSpec(
        atMeters: checkpointPos,
        type: HazardType.restStop,
        magnitude: 0.0,
        telegraphDistanceMeters: math.max(minTelegraph, 4.0),
      ),
    );

    return events;
  }

  List<HazardType> _poolForDistance(double startMeters, double difficulty) {
    final pool = <HazardType>[
      HazardType.pothole,
      HazardType.speedBump,
      HazardType.shove,
    ];
    if (startMeters >= 100.0 || difficulty >= 0.30) {
      pool.addAll(<HazardType>[HazardType.gust, HazardType.stairs]);
    }
    if (startMeters >= 200.0 || difficulty >= 0.45) {
      pool.addAll(<HazardType>[
        HazardType.brake,
        HazardType.launch,
        HazardType.tremor,
      ]);
    }
    if (startMeters >= 400.0 || difficulty >= 0.60) {
      pool.addAll(<HazardType>[
        HazardType.waveRoll,
        HazardType.monkeyAmbush,
        HazardType.lowGPulse,
      ]);
    }
    return pool;
  }
}
