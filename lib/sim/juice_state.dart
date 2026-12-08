/// Pure-Dart gameplay juice state: hit-stop, final-drop 0.3x slow-mo, trauma
/// screen shake, red vignette pulse, floating captions, and 1.5s tray ghost trail.
///
/// Zero Flutter UI dependencies and zero heap allocations in step methods.
library;

import 'dart:math' as math;

/// Mood category choosing phrase pools and colors for floating captions.
enum CaptionMood {
  wobble,
  spill,
  praise,
  perk,
}

/// Pre-allocated mutable slot for an animated floating comic caption.
class FloatingCaptionSlot {
  FloatingCaptionSlot._empty();

  bool active = false;
  String text = '';
  CaptionMood mood = CaptionMood.wobble;
  double age = 0.0;
  double maxAge = 1.15;
  double xOffsetPx = 0.0;
  double yOffsetPx = 0.0;

  double get progress =>
      maxAge <= 0.0 ? 1.0 : (age / maxAge).clamp(0.0, 1.0);
}

/// Pre-allocated circular-buffer sample for the 1.5 s tray tilt ghost trail.
class TrayTrailSample {
  TrayTrailSample._empty();

  bool valid = false;
  double timestampSeconds = -10.0;
  double angleRad = 0.0;
}

/// Deterministic zero-allocation runtime juice manager for [LevelRunner].
class JuiceState {
  /// Creates pre-allocated buffers for captions, ghost trail, shake, and hit-stop.
  JuiceState({int seed = 909})
    : _rng = math.Random(seed),
      _captions = List<FloatingCaptionSlot>.generate(
        maxCaptions,
        (_) => FloatingCaptionSlot._empty(),
        growable: false,
      ),
      _trail = List<TrayTrailSample>.generate(
        trailCapacity,
        (_) => TrayTrailSample._empty(),
        growable: false,
      );

  static const int maxCaptions = 6;
  static const int trailCapacity = 48;
  static const double trailWindowSeconds = 1.5;
  static const double hitStopSpillSeconds = 0.060;
  static const double finalDropDurationSeconds = 0.55;
  static const double finalDropTimeScale = 0.30;

  static const List<String> _wobblePhrases = <String>[
    'Eish!',
    'Steady, steady...',
    'Keep it level!',
    'Easy on the wrist!',
  ];

  static const List<String> _spillPhrases = <String>[
    'Pole!',
    'Woi, splash!',
    'Mind the shoes!',
    'Drops away!',
  ];

  static const List<String> _praisePhrases = <String>[
    'Safi sana!',
    'Steadiest hands!',
    'Asante!',
  ];

  final math.Random _rng;
  final List<FloatingCaptionSlot> _captions;
  final List<TrayTrailSample> _trail;

  double _hitStopRemaining = 0.0;
  bool _inFinalDropSlowMo = false;
  double _finalDropElapsed = 0.0;
  bool _finalDropCompleted = false;

  double _trauma = 0.0;
  double _shakeOffsetX = 0.0;
  double _shakeOffsetY = 0.0;
  double _shakeAngleRad = 0.0;
  double _vignetteAlpha = 0.0;

  double _timeSeconds = 0.0;
  double _trailSampleAccum = 0.0;
  int _trailCursor = 0;

  double _captionCooldown = 0.0;
  double _wobbleCaptionCooldown = 0.0;

  /// Active pre-allocated floating caption slots.
  List<FloatingCaptionSlot> get captions => _captions;

  /// Active circular buffer of tray tilt trail samples.
  List<TrayTrailSample> get trailSamples => _trail;

  /// Remaining hit-stop freeze duration in seconds (`60 ms` on spill onset).
  double get hitStopRemaining => _hitStopRemaining;

  /// Whether simulation is currently frozen in a hit-stop impact frame.
  bool get isInHitStop => _hitStopRemaining > 0.0;

  /// Whether final dramatic drop `0.3x` slow-mo is active right now.
  bool get isInFinalDropSlowMo => _inFinalDropSlowMo;

  /// Normalized `[0, 1]` progress through final dramatic drop slow-mo.
  double get finalDropProgress => _inFinalDropSlowMo
      ? (_finalDropElapsed / finalDropDurationSeconds).clamp(0.0, 1.0)
      : (_finalDropCompleted ? 1.0 : 0.0);

  /// Extra camera zoom boost applied during final dramatic drop push-in.
  double get dramaticZoomBoost =>
      _inFinalDropSlowMo ? 0.24 * math.sin(finalDropProgress * math.pi * 0.65) : 0.0;

  /// Capped trauma energy in `[0, 1]`.
  double get trauma => _trauma;

  /// Capped horizontal screen shake displacement (px, `|dx| <= 10`).
  double get shakeOffsetX => _shakeOffsetX;

  /// Capped vertical screen shake displacement (px, `|dy| <= 10`).
  double get shakeOffsetY => _shakeOffsetY;

  /// Capped rotational screen shake (rad, `|dTheta| <= 0.025`).
  double get shakeAngleRad => _shakeAngleRad;

  /// Red danger border vignette alpha in `[0, 0.58]`, pulsing below 25% liquid.
  double get vignetteAlpha => _vignetteAlpha;

  /// Elapsed visual clock seconds.
  double get timeSeconds => _timeSeconds;

  /// Resets all juice state for clean `< 1 s` restarts.
  void reset() {
    _hitStopRemaining = 0.0;
    _inFinalDropSlowMo = false;
    _finalDropElapsed = 0.0;
    _finalDropCompleted = false;
    _trauma = 0.0;
    _shakeOffsetX = 0.0;
    _shakeOffsetY = 0.0;
    _shakeAngleRad = 0.0;
    _vignetteAlpha = 0.0;
    _timeSeconds = 0.0;
    _trailSampleAccum = 0.0;
    _trailCursor = 0;
    _captionCooldown = 0.0;
    _wobbleCaptionCooldown = 0.0;

    for (var i = 0; i < _captions.length; i++) {
      _captions[i].active = false;
    }
    for (var i = 0; i < _trail.length; i++) {
      _trail[i].valid = false;
      _trail[i].timestampSeconds = -10.0;
      _trail[i].angleRad = 0.0;
    }
  }

  /// Adds trauma in `[0, 1]`, capped strictly at `1.0`.
  void addTrauma(double delta) {
    if (!delta.isFinite || delta <= 0.0) {
      return;
    }
    _trauma = (_trauma + delta).clamp(0.0, 1.0);
  }

  /// Triggers 60 ms freeze hit-stop when a spill begins.
  void triggerSpillHitStop() {
    _hitStopRemaining = hitStopSpillSeconds;
    addTrauma(0.38);
    spawnMoodCaption(CaptionMood.spill);
  }

  /// Begins the 0.3x slow-mo + push-in dramatic sequence when the last drop falls.
  void startFinalDropSlowMo() {
    if (_inFinalDropSlowMo || _finalDropCompleted) {
      return;
    }
    _inFinalDropSlowMo = true;
    _finalDropElapsed = 0.0;
    _hitStopRemaining = hitStopSpillSeconds;
    addTrauma(0.65);
    spawnCaption('Pole!', mood: CaptionMood.spill, maxAge: 1.4);
  }

  /// Spawns a phrase from the randomized mood pool (rate-limited for readability).
  void spawnMoodCaption(CaptionMood mood) {
    if (mood == CaptionMood.wobble) {
      if (_wobbleCaptionCooldown > 0.0 || _captionCooldown > 0.0) {
        return;
      }
      _wobbleCaptionCooldown = 1.6;
    } else if (mood == CaptionMood.spill && _captionCooldown > 0.0) {
      return;
    }
    _captionCooldown = 0.45;

    final pool = switch (mood) {
      CaptionMood.wobble => _wobblePhrases,
      CaptionMood.spill => _spillPhrases,
      CaptionMood.praise || CaptionMood.perk => _praisePhrases,
    };
    final text = pool[_rng.nextInt(pool.length)];
    spawnCaption(text, mood: mood);
  }

  /// Spawns an explicit caption string (no allocations; recycles oldest if full).
  void spawnCaption(
    String text, {
    CaptionMood mood = CaptionMood.praise,
    double maxAge = 1.15,
  }) {
    var target = _captions[0];
    var foundFree = false;
    for (var i = 0; i < _captions.length; i++) {
      final slot = _captions[i];
      if (!slot.active) {
        target = slot;
        foundFree = true;
        break;
      }
      if (!foundFree && slot.age > target.age) {
        target = slot;
      }
    }

    target
      ..active = true
      ..text = text
      ..mood = mood
      ..age = 0.0
      ..maxAge = maxAge
      ..xOffsetPx = (_rng.nextDouble() - 0.5) * 42.0
      ..yOffsetPx = (_rng.nextDouble() - 0.5) * 14.0;
  }

  /// Advances real-time visual timers (hit-stop, final-drop countdown, shake,
  /// vignette, captions) and records ghost trail samples. Returns `true` when
  /// [finalDropDurationSeconds] just completed.
  bool stepRealFrame({
    required double rawDt,
    required double remainingFraction,
    required double nearRimRatio,
    required double trayAngleRad,
    required bool isPlaying,
  }) {
    if (!rawDt.isFinite || rawDt <= 0.0) {
      return false;
    }

    _timeSeconds += rawDt;

    if (_captionCooldown > 0.0) {
      _captionCooldown -= rawDt;
    }
    if (_wobbleCaptionCooldown > 0.0) {
      _wobbleCaptionCooldown -= rawDt;
    }

    if (_hitStopRemaining > 0.0) {
      _hitStopRemaining = math.max(0.0, _hitStopRemaining - rawDt);
    }

    var justFinishedFinalDrop = false;
    if (_inFinalDropSlowMo && _hitStopRemaining <= 0.0) {
      _finalDropElapsed += rawDt;
      if (_finalDropElapsed >= finalDropDurationSeconds) {
        _inFinalDropSlowMo = false;
        _finalDropCompleted = true;
        justFinishedFinalDrop = true;
      }
    }

    // Trauma decay + capped shake displacement (zero allocations).
    if (_trauma > 0.0) {
      _trauma = math.max(0.0, _trauma - 1.9 * rawDt);
      final shake = _trauma * _trauma;
      _shakeOffsetX =
          (shake * 9.5 * math.sin(_timeSeconds * 47.0 + 0.7)).clamp(-10.0, 10.0);
      _shakeOffsetY =
          (shake * 8.5 * math.cos(_timeSeconds * 53.0 + 1.9)).clamp(-10.0, 10.0);
      _shakeAngleRad =
          (shake * 0.024 * math.sin(_timeSeconds * 39.0 + 2.3)).clamp(-0.025, 0.025);
    } else {
      _shakeOffsetX = 0.0;
      _shakeOffsetY = 0.0;
      _shakeAngleRad = 0.0;
    }

    // Red danger vignette pulses smoothly when remaining liquid drops below 25%.
    if (remainingFraction < 0.25 && isPlaying) {
      final urgency = ((0.25 - remainingFraction) / 0.25).clamp(0.0, 1.0);
      final pulse = 0.55 + 0.45 * math.sin(_timeSeconds * 8.0);
      _vignetteAlpha = (0.14 + 0.42 * urgency) * pulse;
    } else {
      _vignetteAlpha = math.max(0.0, _vignetteAlpha - rawDt * 2.5);
    }

    // Wobble caption trigger on high near-rim close calls.
    if (isPlaying && nearRimRatio > 0.90) {
      spawnMoodCaption(CaptionMood.wobble);
    }

    // Age captions.
    for (var i = 0; i < _captions.length; i++) {
      final c = _captions[i];
      if (!c.active) {
        continue;
      }
      c.age += rawDt;
      if (c.age >= c.maxAge) {
        c.active = false;
      }
    }

    // Sample tray tilt ghost trail at ~30 Hz (zero allocation ring buffer).
    if (isPlaying) {
      _trailSampleAccum += rawDt;
      if (_trailSampleAccum >= 1.0 / 30.0) {
        _trailSampleAccum = 0.0;
        _trail[_trailCursor]
          ..valid = true
          ..timestampSeconds = _timeSeconds
          ..angleRad = trayAngleRad;
        _trailCursor = (_trailCursor + 1) % trailCapacity;
      }
    }

    return justFinishedFinalDrop;
  }
}
