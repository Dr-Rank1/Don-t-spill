/// Pure-Dart disturbance catalog, 1D Perlin noise, hazard telegraphs,
/// fatigue tremor, and rest-stop mechanics.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../core/config.dart';

/// Deterministic 1D gradient Perlin noise generator with zero runtime allocations.
class Perlin1D {
  /// Builds a permutation table seeded deterministically from [seed].
  Perlin1D({int seed = 1337}) : _perm = Uint8List(512) {
    final rng = math.Random(seed);
    final base = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      base[i] = i;
    }
    for (var i = 255; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final tmp = base[i];
      base[i] = base[j];
      base[j] = tmp;
    }
    for (var i = 0; i < 512; i++) {
      _perm[i] = base[i & 255];
    }
  }

  final Uint8List _perm;

  /// Evaluates smooth zero-mean Perlin noise in approximately `[-1, 1]` at [x].
  double sample(double x) {
    final xi = x.floor();
    final xf = x - xi;
    final i0 = xi & 255;
    final i1 = (xi + 1) & 255;

    final g0 = (_perm[i0] & 1) == 0 ? 1.0 : -1.0;
    final g1 = (_perm[i1] & 1) == 0 ? 1.0 : -1.0;

    final d0 = g0 * xf;
    final d1 = g1 * (xf - 1.0);

    // Quintic fade curve 6t^5 - 15t^4 + 10t^3.
    final u = xf * xf * xf * (xf * (xf * 6.0 - 15.0) + 10.0);
    return d0 + u * (d1 - d0);
  }
}

/// All gameplay hazards plus optional fatigue-reset rest-stop tables.
enum HazardType {
  pothole,
  speedBump,
  stairs,
  gust,
  shove,
  brake,
  launch,
  waveRoll,
  monkeyAmbush,
  lowGPulse,
  tremor,
  restStop;

  /// Wire JSON name for serialization and level authoring.
  String get jsonName => switch (this) {
    HazardType.pothole => 'pothole',
    HazardType.speedBump => 'speed_bump',
    HazardType.stairs => 'stairs',
    HazardType.gust => 'gust',
    HazardType.shove => 'shove',
    HazardType.brake => 'brake',
    HazardType.launch => 'launch',
    HazardType.waveRoll => 'wave_roll',
    HazardType.monkeyAmbush => 'monkey_ambush',
    HazardType.lowGPulse => 'low_g_pulse',
    HazardType.tremor => 'tremor',
    HazardType.restStop => 'rest_stop',
  };

  /// Parses level JSON hazard string cleanly, throwing [FormatException] if unknown.
  static HazardType parse(String raw) => switch (raw.trim().toLowerCase()) {
    'pothole' => HazardType.pothole,
    'speed_bump' || 'speedbump' => HazardType.speedBump,
    'stairs' => HazardType.stairs,
    'gust' => HazardType.gust,
    'shove' => HazardType.shove,
    'brake' => HazardType.brake,
    'launch' => HazardType.launch,
    'wave_roll' || 'waveroll' => HazardType.waveRoll,
    'monkey_ambush' || 'monkeyambush' => HazardType.monkeyAmbush,
    'low_g_pulse' || 'lowgpulse' => HazardType.lowGPulse,
    'tremor' => HazardType.tremor,
    'rest_stop' || 'reststop' => HazardType.restStop,
    _ => throw FormatException('Unknown hazard type "$raw"'),
  };

  /// Default duration (seconds) when omitted in JSON.
  double get defaultDurationSeconds => switch (this) {
    HazardType.pothole => 0.0,
    HazardType.speedBump => 0.55,
    HazardType.stairs => 1.45,
    HazardType.gust => 2.0,
    HazardType.shove => 0.0,
    HazardType.brake => 1.35,
    HazardType.launch => 1.35,
    HazardType.waveRoll => 4.2,
    HazardType.monkeyAmbush => 2.0,
    HazardType.lowGPulse => 3.0,
    HazardType.tremor => 6.0,
    HazardType.restStop => 0.0,
  };

  /// Default telegraph lead distance (meters) guaranteeing >= 1.2 s warning at base speed.
  double get defaultTelegraphDistanceMeters => switch (this) {
    HazardType.pothole => 2.8,
    HazardType.speedBump => 2.8,
    HazardType.stairs => 3.4,
    HazardType.gust => 3.2,
    HazardType.shove => 3.6,
    HazardType.brake => 3.4,
    HazardType.launch => 3.4,
    HazardType.waveRoll => 3.6,
    HazardType.monkeyAmbush => 3.8,
    HazardType.lowGPulse => 3.2,
    HazardType.tremor => 2.4,
    HazardType.restStop => 3.5,
  };

  /// Whether this hazard delivers a sharp high-energy impulse (pacing check).
  bool get isBigImpulse => switch (this) {
    HazardType.pothole ||
    HazardType.shove ||
    HazardType.monkeyAmbush ||
    HazardType.stairs ||
    HazardType.brake ||
    HazardType.launch => true,
    _ => false,
  };
}

/// Authored hazard or rest-stop placement along a level's course meters.
class HazardEventSpec {
  /// Creates a hazard event specification.
  const HazardEventSpec({
    required this.atMeters,
    required this.type,
    this.magnitude = 0.5,
    double? durationSeconds,
    this.direction = 0,
    double? telegraphDistanceMeters,
    this.periodSeconds = 4.0,
  }) : durationSeconds = durationSeconds ?? 0.0,
       hasExplicitDuration = durationSeconds != null,
       telegraphDistanceMeters = telegraphDistanceMeters ?? 0.0,
       hasExplicitTelegraph = telegraphDistanceMeters != null;

  /// Parses a level JSON event map.
  factory HazardEventSpec.fromJson(Map<String, dynamic> json) {
    final type = HazardType.parse(json['type'] as String);
    final atMeters = (json['at'] as num).toDouble();
    final magnitude = json['magnitude'] != null
        ? (json['magnitude'] as num).toDouble()
        : (type == HazardType.restStop ? 0.0 : 0.5);
    final dirRaw = json['dir'] ?? json['direction'];
    final direction = dirRaw != null ? (dirRaw as num).toInt() : 0;
    final dur = json['duration'] != null
        ? (json['duration'] as num).toDouble()
        : type.defaultDurationSeconds;
    final tele = json['telegraphDistance'] != null
        ? (json['telegraphDistance'] as num).toDouble()
        : type.defaultTelegraphDistanceMeters;
    final period = json['period'] != null
        ? (json['period'] as num).toDouble()
        : 4.0;

    return HazardEventSpec(
      atMeters: atMeters,
      type: type,
      magnitude: magnitude,
      durationSeconds: dur,
      direction: direction,
      telegraphDistanceMeters: tele,
      periodSeconds: period,
    );
  }

  /// Position along track (meters) where the hazard impact begins.
  final double atMeters;

  /// Hazard category (`pothole`, `gust`, `brake`, etc.).
  final HazardType type;

  /// Normalized severity scalar typically in `[0.2, 1.0]`.
  final double magnitude;

  /// Duration of sustained effects once triggered (seconds).
  final double durationSeconds;
  final bool hasExplicitDuration;

  /// Direction modifier (`-1` or `+1`, `0` = deterministic random sign).
  final int direction;

  /// Ahead warning distance (meters) >= 1.2 * baseSpeed * 1.5 m/s.
  final double telegraphDistanceMeters;
  final bool hasExplicitTelegraph;

  /// Wave period (seconds) for `wave_roll` hazards (`3..5 s`).
  final double periodSeconds;

  double get effectiveDuration =>
      hasExplicitDuration ? durationSeconds : type.defaultDurationSeconds;

  double get effectiveTelegraphDistance => hasExplicitTelegraph
      ? telegraphDistanceMeters
      : type.defaultTelegraphDistanceMeters;
}

/// Active telegraph state exposed to renderers (`distanceAheadMeters <= telegraph`).
class ActiveHazardTelegraph {
  /// Creates an active telegraph readout for UI/canvas rendering.
  const ActiveHazardTelegraph({
    required this.eventIndex,
    required this.spec,
    required this.distanceAheadMeters,
    required this.warningProgress,
    required this.isActive,
    required this.activeProgress,
    required this.resolvedDirection,
  });

  final int eventIndex;
  final HazardEventSpec spec;

  /// Meters between Baraka and `spec.atMeters` (`<= 0` once entered).
  final double distanceAheadMeters;

  /// Progress `[0, 1]` through the warning zone (`1.0` = right at impact).
  final double warningProgress;

  /// Whether the hazard's physical effect is currently firing.
  final bool isActive;

  /// Normalized progress `[0, 1]` through active duration (`0` for point hits).
  final double activeProgress;

  /// Resolved direction (`-1` or `+1`).
  final int resolvedDirection;
}

/// Combined instantaneous physical disturbance output produced each step.
class HazardFrameOutput {
  /// Creates a frame disturbance sample.
  const HazardFrameOutput({
    required this.impulseTorque,
    required this.continuousTorque,
    required this.lateralForce,
    required this.verticalJolt,
    required this.directGlassAccelX,
    required this.directGlassAccelY,
    required this.gravityMultiplier,
    required this.upcomingBotHintRad,
    required this.fatigueLevel,
  });

  /// Zero disturbance idle sample.
  static const HazardFrameOutput zero = HazardFrameOutput(
    impulseTorque: 0.0,
    continuousTorque: 0.0,
    lateralForce: 0.0,
    verticalJolt: 0.0,
    directGlassAccelX: 0.0,
    directGlassAccelY: 0.0,
    gravityMultiplier: 1.0,
    upcomingBotHintRad: 0.0,
    fatigueLevel: 0.0,
  );

  /// Instantaneous angular velocity impulse added to tray disturbance oscillator.
  final double impulseTorque;

  /// Sustained external torque applied to tray disturbance oscillator (`setContinuous`).
  final double continuousTorque;

  /// Transient lateral shove force applied to wrist + glass (`applyForce`).
  final double lateralForce;

  /// Vertical bounce jolt applied to glass (`applyVerticalJolt`).
  final double verticalJolt;

  /// Sustained horizontal acceleration applied DIRECTLY to liquid (not via tray!).
  final double directGlassAccelX;

  /// Sustained vertical acceleration applied directly to liquid.
  final double directGlassAccelY;

  /// Animated gravity scale multiplier (`1.0` nominal, `0.35..1.4` during `low_g_pulse`).
  final double gravityMultiplier;

  /// Counter-tilt lookahead hint (rad) passed cleanly to `BotPlayer` for telegraphs.
  final double upcomingBotHintRad;

  /// Normalized hand fatigue tremor severity `[0, 1]` resettable via rest tables.
  final double fatigueLevel;
}

class _RuntimeHazardState {
  _RuntimeHazardState({required this.spec, required this.resolvedDir});

  final HazardEventSpec spec;
  final int resolvedDir;

  bool triggered = false;
  bool active = false;
  double activeElapsed = 0.0;
  int stairsSpikesFired = 0;

  void reset() {
    triggered = false;
    active = false;
    activeElapsed = 0.0;
    stairsSpikesFired = 0;
  }
}

/// Evaluates level [HazardEventSpec] schedules and ambient fatigue tremor over time,
/// outputting deterministic disturbances, telegraphs, direct-glass accelerations,
/// and animated gravity scales.
class HazardEngine {
  /// Builds an engine for authored [events] along a course of [lengthMeters].
  HazardEngine({
    required List<HazardEventSpec> events,
    required this.lengthMeters,
    this.ambientFatigueStrength = 0.0,
    int seed = 2026,
  }) : _perlin = Perlin1D(seed: seed),
       _events = _buildRuntimeStates(events, seed);

  /// Course length in meters (used to ramp fatigue tremor gradually).
  final double lengthMeters;

  /// Optional baseline course tremor fatigue factor (or driven by `tremor` events).
  final double ambientFatigueStrength;

  final Perlin1D _perlin;
  final List<_RuntimeHazardState> _events;
  final List<ActiveHazardTelegraph> _visibleTelegraphs = <ActiveHazardTelegraph>[];

  double _timeSeconds = 0.0;
  double _distanceSinceRestMeters = 0.0;

  static List<_RuntimeHazardState> _buildRuntimeStates(
    List<HazardEventSpec> specs,
    int seed,
  ) {
    final rng = math.Random(seed ^ 0x5A17);
    return List<_RuntimeHazardState>.generate(specs.length, (i) {
      final spec = specs[i];
      final dir = spec.direction != 0
          ? (spec.direction >= 0 ? 1 : -1)
          : (rng.nextBool() ? 1 : -1);
      return _RuntimeHazardState(spec: spec, resolvedDir: dir);
    }, growable: true);
  }

  /// Appends additional dynamically generated hazard events (Endless Marathon).
  void appendEvents(List<HazardEventSpec> extra, {int seed = 999}) {
    if (extra.isEmpty) {
      return;
    }
    _events.addAll(_buildRuntimeStates(extra, seed));
  }

  /// Replaces the event schedule cleanly on Marathon restart.
  void replaceEvents(List<HazardEventSpec> nextEvents, {int seed = 2026}) {
    _events
      ..clear()
      ..addAll(_buildRuntimeStates(nextEvents, seed));
  }

  /// Active & upcoming telegraphed hazards around current course meters.
  List<ActiveHazardTelegraph> get visibleTelegraphs => _visibleTelegraphs;

  /// Current normalized fatigue level `[0, 1]` since start or last rest stop.
  double get fatigueLevel =>
      (_distanceSinceRestMeters / math.max(12.0, lengthMeters)).clamp(0.0, 1.0);

  /// Resets all hazards, timers, and fatigue state cleanly for instant restart.
  void reset() {
    _timeSeconds = 0.0;
    _distanceSinceRestMeters = 0.0;
    _visibleTelegraphs.clear();
    for (var i = 0; i < _events.length; i++) {
      _events[i].reset();
    }
  }

  /// Resets hand-fatigue tremor cleanly (called when Baraka uses a rest table).
  void resetFatigue() {
    _distanceSinceRestMeters = 0.0;
  }

  /// Returns an aligned `rest_stop` telegraph if Baraka is within engage range.
  ActiveHazardTelegraph? alignedRestStop(double distanceMeters) {
    for (var i = 0; i < _events.length; i++) {
      final st = _events[i];
      if (st.spec.type != HazardType.restStop) {
        continue;
      }
      final delta = (st.spec.atMeters - distanceMeters).abs();
      if (delta <= LevelConfig.restStopAlignRadiusMeters) {
        return ActiveHazardTelegraph(
          eventIndex: i,
          spec: st.spec,
          distanceAheadMeters: st.spec.atMeters - distanceMeters,
          warningProgress: 1.0,
          isActive: true,
          activeProgress: 0.0,
          resolvedDirection: 1,
        );
      }
    }
    return null;
  }

  /// Advances hazard timelines & builds [HazardFrameOutput] + telegraphs over [dt].
  HazardFrameOutput step({
    required double dt,
    required double distanceMeters,
    required double deltaDistanceMeters,
  }) {
    if (!dt.isFinite || dt <= 0.0) {
      return HazardFrameOutput.zero;
    }

    _timeSeconds += dt;
    _distanceSinceRestMeters += math.max(0.0, deltaDistanceMeters);

    var impulseTorque = 0.0;
    var continuousTorque = 0.0;
    var lateralForce = 0.0;
    var verticalJolt = 0.0;
    var directGlassAccelX = 0.0;
    var directGlassAccelY = 0.0;
    var gravityMultiplier = 1.0;
    var upcomingBotHintRad = 0.0;
    var activeTremorEventBoost = 0.0;

    final currentFatigue = fatigueLevel;
    const worldG = LiquidSimConfig.earthGravity * LiquidSimConfig.defaultGScale;

    _visibleTelegraphs.clear();

    for (var i = 0; i < _events.length; i++) {
      final st = _events[i];
      final spec = st.spec;
      final mag = spec.magnitude.clamp(0.0, 2.0);
      final dir = st.resolvedDir.toDouble();
      final duration = spec.effectiveDuration;

      // Trigger instant transition as Baraka reaches `atMeters`.
      if (!st.triggered && distanceMeters >= spec.atMeters) {
        st.triggered = true;
        st.activeElapsed = 0.0;
        st.active = duration > 0.0;

        switch (spec.type) {
          case HazardType.pothole:
            // Pothole: sharp vertical Y-jolt spike + random-sign rotational kick.
            verticalJolt += 12.0 * mag;
            impulseTorque += dir * (3.6 * mag);
            break;

          case HazardType.shove:
            // Crowd shove: lateral bump pushing tray + wrist.
            lateralForce += dir * (12.5 * mag);
            impulseTorque += dir * (2.6 * mag);
            break;

          case HazardType.monkeyAmbush:
            // Monkey lands on the tray with a big knock, then tremors for 2 s.
            impulseTorque += dir * (4.2 * mag);
            verticalJolt += 10.0 * mag;
            break;

          case HazardType.stairs:
            // First staircase tread impact fires immediately.
            st.stairsSpikesFired = 1;
            verticalJolt += 8.0 * mag;
            directGlassAccelX += -0.18 * mag;
            break;

          case HazardType.speedBump:
          case HazardType.gust:
          case HazardType.brake:
          case HazardType.launch:
          case HazardType.waveRoll:
          case HazardType.lowGPulse:
          case HazardType.tremor:
          case HazardType.restStop:
            break;
        }
      }

      // Advance sustained active effects cleanly with smooth envelopes.
      var activeProg = 0.0;
      if (st.active) {
        st.activeElapsed += dt;
        if (st.activeElapsed >= duration) {
          st.active = false;
        } else {
          activeProg = (st.activeElapsed / math.max(1e-4, duration)).clamp(0.0, 1.0);
          final envelope = _smoothEnvelope(activeProg);

          switch (spec.type) {
            case HazardType.speedBump:
              // Half-sine smooth Y-bump + slight X-deceleration.
              final halfSine = math.sin(math.pi * activeProg);
              directGlassAccelY += halfSine * (4.8 * mag);
              directGlassAccelX += halfSine * (0.34 * mag);
              break;

            case HazardType.stairs:
              // Step cadence of Y-spikes roughly every 0.34 s across duration.
              const stepCadence = 0.34;
              final expectedSpikes = 1 + (st.activeElapsed / stepCadence).floor();
              if (expectedSpikes > st.stairsSpikesFired) {
                st.stairsSpikesFired = expectedSpikes;
                verticalJolt += 8.0 * mag;
                impulseTorque += ((expectedSpikes.isEven ? 1.0 : -1.0) * 0.25 * mag);
              }
              break;

            case HazardType.gust:
              // Lateral torque modulated by 1D Perlin noise over 1.5–3 s.
              final n = _perlin.sample(_timeSeconds * 2.1 + i * 7.3);
              final gustMod = 0.65 + 0.35 * n.abs();
              continuousTorque += dir * (11.5 * mag) * gustMod * envelope;
              break;

            case HazardType.brake:
              // Matatu brake: sustained +X direct inertial deceleration on glass (NOT via tray!).
              directGlassAccelX += (0.55 * mag) * envelope;
              break;

            case HazardType.launch:
              // Matatu launch: sustained -X backward inertial acceleration directly on glass!
              directGlassAccelX += -(0.55 * mag) * envelope;
              break;

            case HazardType.waveRoll:
              // Sinusoidal deck swell, period 3–5 s, amplitude ramps up cleanly.
              final period = spec.periodSeconds.clamp(3.0, 5.0);
              final ramp = (activeProg / 0.35).clamp(0.0, 1.0);
              final fadeOut = ((1.0 - activeProg) / 0.2).clamp(0.0, 1.0);
              final osc = math.sin(
                (st.activeElapsed / period) * math.pi * 2.0,
              );
              continuousTorque += dir * (11.0 * mag) * ramp * fadeOut * osc;
              break;

            case HazardType.monkeyAmbush:
              // Post-landing mischievous 2 s tray tremor modulated by Perlin noise.
              final mNoise = _perlin.sample(_timeSeconds * 7.5 + i * 11.0);
              continuousTorque += mNoise * (6.5 * mag) * (1.0 - activeProg * 0.5);
              break;

            case HazardType.lowGPulse:
              // Animate gScale smoothly between 0.35 and 1.4 over pulse duration.
              // Half cycle dips down to 0.35 (floaty zero-g pulse), second crests to 1.4.
              final wave = math.sin(activeProg * math.pi * 2.0);
              final mult = wave >= 0.0
                  ? (1.0 - 0.65 * wave) // down toward 0.35
                  : (1.0 + 0.40 * (-wave)); // up toward 1.40
              gravityMultiplier = mult.clamp(0.35, 1.4);
              break;

            case HazardType.tremor:
              activeTremorEventBoost = math.max(activeTremorEventBoost, mag);
              break;

            case HazardType.pothole:
            case HazardType.shove:
            case HazardType.restStop:
              break;
          }
        }
      }

      // Compute telegraph visibility & smart feedforward hints for approaching hazards.
      final distAhead = spec.atMeters - distanceMeters;
      final telegraphDist = spec.effectiveTelegraphDistance;
      if ((distAhead > 0.0 && distAhead <= telegraphDist) || st.active) {
        final warnProg = distAhead > 0.0
            ? (1.0 - (distAhead / telegraphDist)).clamp(0.0, 1.0)
            : 1.0;
        _visibleTelegraphs.add(
          ActiveHazardTelegraph(
            eventIndex: i,
            spec: spec,
            distanceAheadMeters: distAhead,
            warningProgress: warnProg,
            isActive: st.active,
            activeProgress: activeProg,
            resolvedDirection: st.resolvedDir,
          ),
        );

        // Short-horizon (~0.18–0.45 m ahead) anticipatory cue matched to smooth
        // muscle delay so Expert never pre-spills static liquid 0.8s too early.
        final leadMeters =
            (spec.type == HazardType.brake || spec.type == HazardType.launch)
            ? 0.18
            : 0.45;
        if ((distAhead > 0.0 && distAhead <= leadMeters) || st.active) {
          upcomingBotHintRad += _botHintForHazard(
            type: spec.type,
            mag: mag,
            dir: dir,
            worldG: worldG,
            activeProg: st.active ? activeProg : 0.05,
            elapsed: st.activeElapsed,
            period: spec.periodSeconds,
          );
        }
      }
    }

    // Apply gradual level-length hand-fatigue Perlin tremor if enabled or inside tremor zone.
    final totalTremorStrength = math.max(
      ambientFatigueStrength * currentFatigue,
      activeTremorEventBoost * (0.35 + 0.65 * currentFatigue),
    );
    if (totalTremorStrength > 0.01) {
      final tNoise = _perlin.sample(_timeSeconds * 4.8 + 91.0);
      continuousTorque += tNoise * (5.5 * totalTremorStrength);
    }

    return HazardFrameOutput(
      impulseTorque: impulseTorque,
      continuousTorque: continuousTorque,
      lateralForce: lateralForce,
      verticalJolt: verticalJolt,
      directGlassAccelX: directGlassAccelX,
      directGlassAccelY: directGlassAccelY,
      gravityMultiplier: gravityMultiplier,
      upcomingBotHintRad: upcomingBotHintRad.clamp(-0.45, 0.45),
      fatigueLevel: currentFatigue,
    );
  }

  static double _smoothEnvelope(double t) {
    // Quick 12% ramp in, smooth sustain, 18% ramp out.
    final rampIn = (t / 0.12).clamp(0.0, 1.0);
    final rampOut = ((1.0 - t) / 0.18).clamp(0.0, 1.0);
    return math.min(rampIn, rampOut);
  }

  static double _botHintForHazard({
    required HazardType type,
    required double mag,
    required double dir,
    required double worldG,
    required double activeProg,
    required double elapsed,
    required double period,
  }) {
    switch (type) {
      case HazardType.pothole:
        return dir * (0.28 * mag);
      case HazardType.shove:
        return dir * (0.26 * mag);
      case HazardType.monkeyAmbush:
        return dir * (0.32 * mag);
      case HazardType.gust:
        return dir * (0.24 * mag);
      case HazardType.waveRoll:
        final p = period.clamp(3.0, 5.0);
        return dir * (0.24 * mag) * math.sin((elapsed / p) * math.pi * 2.0);
      case HazardType.brake:
        // Positive directGlassAccelX needs +trayAngle matching envelope to cancel cleanly.
        final ax = 0.55 * mag * _smoothEnvelope(activeProg);
        return -math.asin((ax / math.max(0.5, worldG)).clamp(-0.6, 0.6));
      case HazardType.launch:
        // Negative directGlassAccelX needs -trayAngle matching envelope to cancel cleanly.
        final ax = -0.55 * mag * _smoothEnvelope(activeProg);
        return -math.asin((ax / math.max(0.5, worldG)).clamp(-0.6, 0.6));
      case HazardType.speedBump:
      case HazardType.stairs:
      case HazardType.lowGPulse:
      case HazardType.tremor:
      case HazardType.restStop:
        return 0.0;
    }
  }
}
