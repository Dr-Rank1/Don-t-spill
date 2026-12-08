/// Deterministic procedural 44.1 kHz 16-bit mono WAV synthesizer for Don't Spill.
///
/// Generates all gameplay SFX, viscosity-tuned slosh loops, 3-surface footstep
/// thuds, UI pops/whooshes, 6 world ambient loops, and 4 pentatonic music loops
/// into `assets/audio/` using deterministic integer seeds.
///
/// Usage: `dart run tool/generate_sfx.dart`
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

const int _sampleRate = 44100;
const double _targetMaxPeak = 0.90; // -0.92 dBFS safety ceiling (zero clipping).

class _AudioStats {
  const _AudioStats({
    required this.name,
    required this.samples,
    required this.durationSec,
    required this.peakLinear,
    required this.peakDb,
    required this.clipped,
    required this.bytes,
  });

  final String name;
  final int samples;
  final double durationSec;
  final double peakLinear;
  final double peakDb;
  final bool clipped;
  final int bytes;
}

void main() {
  final outDir = Directory('assets/audio');
  if (!outDir.existsSync()) {
    outDir.createSync(recursive: true);
  }
  final keep = File('assets/audio/.gitkeep');
  if (keep.existsSync()) {
    keep.deleteSync();
  }

  final report = <_AudioStats>[];

  // 1. Three slosh loops (bandpassed noise + slow LFO; thin/medium/thick).
  report.add(
    _writeWav(
      outDir,
      'slosh_thin.wav',
      _synthSloshLoop(
        seed: 101,
        durationSec: 2.0,
        centerHz: 680.0,
        q: 1.9,
        lfoHz: 2.0,
        secondaryLfoHz: 3.5,
      ),
      targetPeak: 0.72,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'slosh_medium.wav',
      _synthSloshLoop(
        seed: 102,
        durationSec: 2.0,
        centerHz: 390.0,
        q: 1.7,
        lfoHz: 1.5,
        secondaryLfoHz: 2.5,
      ),
      targetPeak: 0.74,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'slosh_thick.wav',
      _synthSloshLoop(
        seed: 103,
        durationSec: 2.0,
        centerHz: 195.0,
        q: 1.5,
        lfoHz: 1.0,
        secondaryLfoHz: 1.5,
      ),
      targetPeak: 0.76,
    ),
  );

  // 2. Droplet plinks (exponential-decay sine sweeps).
  report.add(
    _writeWav(
      outDir,
      'droplet_plink_1.wav',
      _synthDropletPlink(seed: 201, startHz: 520.0, endHz: 1380.0, durationSec: 0.14),
      targetPeak: 0.76,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'droplet_plink_2.wav',
      _synthDropletPlink(seed: 202, startHz: 620.0, endHz: 1640.0, durationSec: 0.13),
      targetPeak: 0.76,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'droplet_plink_3.wav',
      _synthDropletPlink(seed: 203, startHz: 460.0, endHz: 1180.0, durationSec: 0.16),
      targetPeak: 0.76,
    ),
  );

  // 3. Spill splash (noise burst + lowpass sweep + bubble pops).
  report.add(
    _writeWav(
      outDir,
      'spill_splash.wav',
      _synthSpillSplash(seed: 210, durationSec: 0.48),
      targetPeak: 0.85,
    ),
  );

  // 4. Glass / ice clink.
  report.add(
    _writeWav(
      outDir,
      'glass_clink.wav',
      _synthGlassClink(seed: 220, durationSec: 0.24),
      targetPeak: 0.80,
    ),
  );

  // 5. Footstep thuds across 3 surfaces.
  report.add(
    _writeWav(
      outDir,
      'step_pavement.wav',
      _synthFootstep(
        seed: 301,
        durationSec: 0.11,
        bodyHz: 125.0,
        endHz: 58.0,
        gritAmount: 0.42,
        gritCutoffHz: 1850.0,
      ),
      targetPeak: 0.70,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'step_turf_deck.wav',
      _synthFootstep(
        seed: 302,
        durationSec: 0.13,
        bodyHz: 96.0,
        endHz: 44.0,
        gritAmount: 0.24,
        gritCutoffHz: 950.0,
      ),
      targetPeak: 0.72,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'step_magboot.wav',
      _synthFootstep(
        seed: 303,
        durationSec: 0.14,
        bodyHz: 155.0,
        endHz: 72.0,
        gritAmount: 0.30,
        gritCutoffHz: 2600.0,
        metallicRingHz: 920.0,
      ),
      targetPeak: 0.72,
    ),
  );

  // 6. UI pops / whooshes, success arpeggio, comedic fail sweep.
  report.add(
    _writeWav(
      outDir,
      'ui_pop.wav',
      _synthUiPop(durationSec: 0.085),
      targetPeak: 0.72,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'ui_whoosh.wav',
      _synthUiWhoosh(seed: 402, durationSec: 0.24),
      targetPeak: 0.72,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'success_arpeggio.wav',
      _synthSuccessArpeggio(durationSec: 0.92),
      targetPeak: 0.85,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'fail_sweep.wav',
      _synthFailSweep(seed: 404, durationSec: 0.82),
      targetPeak: 0.84,
    ),
  );

  // 7. One ambient loop per world (3.0 s seamless).
  report.add(
    _writeWav(
      outDir,
      'amb_mama_chai_stall.wav',
      _synthAmbientLoop(
        seed: 501,
        durationSec: 3.0,
        bandHz: 520.0,
        droneHz: 110.0,
        chimeHz: 880.0,
        crackleRate: 0.35,
      ),
      targetPeak: 0.56,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'amb_matatu_ride.wav',
      _synthAmbientLoop(
        seed: 502,
        durationSec: 3.0,
        bandHz: 240.0,
        droneHz: 68.0,
        chimeHz: 136.0,
        crackleRate: 0.55,
      ),
      targetPeak: 0.62,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'amb_harambee_wedding.wav',
      _synthAmbientLoop(
        seed: 503,
        durationSec: 3.0,
        bandHz: 780.0,
        droneHz: 146.8,
        chimeHz: 587.3,
        crackleRate: 0.30,
      ),
      targetPeak: 0.58,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'amb_lamu_dhow.wav',
      _synthAmbientLoop(
        seed: 504,
        durationSec: 3.0,
        bandHz: 410.0,
        droneHz: 92.5,
        chimeHz: 220.0,
        crackleRate: 0.15,
      ),
      targetPeak: 0.60,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'amb_mara_sundowner.wav',
      _synthAmbientLoop(
        seed: 505,
        durationSec: 3.0,
        bandHz: 1150.0,
        droneHz: 130.8,
        chimeHz: 2640.0,
        crackleRate: 0.25,
      ),
      targetPeak: 0.55,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'amb_orbit_cafe.wav',
      _synthAmbientLoop(
        seed: 506,
        durationSec: 3.0,
        bandHz: 320.0,
        droneHz: 82.4,
        chimeHz: 1046.5,
        crackleRate: 0.10,
      ),
      targetPeak: 0.56,
    ),
  );

  // 8. Four short pentatonic music loops (4.0 s @ 120 BPM seamless).
  report.add(
    _writeWav(
      outDir,
      'music_nairobi_stroll.wav',
      _synthMusicLoop(
        seed: 601,
        notesHz: const <double>[261.63, 293.66, 329.63, 392.00, 440.00, 523.25],
        pattern: const <int>[0, 2, 4, 2, 3, 5, 4, 1],
        bassHz: 130.81,
        bpm: 120,
        clapEnabled: false,
        brightTone: true,
      ),
      targetPeak: 0.72,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'music_matatu_bounce.wav',
      _synthMusicLoop(
        seed: 602,
        notesHz: const <double>[293.66, 329.63, 392.00, 440.00, 523.25, 587.33],
        pattern: const <int>[0, 3, 2, 4, 1, 4, 5, 2],
        bassHz: 110.0,
        bpm: 132,
        clapEnabled: true,
        brightTone: true,
      ),
      targetPeak: 0.74,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'music_festive_harambee.wav',
      _synthMusicLoop(
        seed: 603,
        notesHz: const <double>[329.63, 392.00, 440.00, 523.25, 587.33, 659.25],
        pattern: const <int>[0, 2, 4, 5, 3, 4, 2, 1],
        bassHz: 146.83,
        bpm: 126,
        clapEnabled: true,
        brightTone: true,
      ),
      targetPeak: 0.74,
    ),
  );
  report.add(
    _writeWav(
      outDir,
      'music_orbit_float.wav',
      _synthMusicLoop(
        seed: 604,
        notesHz: const <double>[261.63, 329.63, 392.00, 523.25, 659.25, 783.99],
        pattern: const <int>[0, 3, 1, 4, 2, 5, 3, 1],
        bassHz: 98.0,
        bpm: 108,
        clapEnabled: false,
        brightTone: false,
      ),
      targetPeak: 0.70,
    ),
  );

  // Verification table printout.
  stdout.writeln('');
  stdout.writeln(
    '${'File'.padRight(28)} | ${'Dur (s)'.padLeft(8)} | ${'Samples'.padLeft(8)} | '
    '${'Peak'.padLeft(7)} | ${'Peak dBFS'.padLeft(10)} | ${'Bytes'.padLeft(9)} | Clip',
  );
  stdout.writeln('-' * 92);
  var totalBytes = 0;
  var anyClipped = false;
  for (final row in report) {
    totalBytes += row.bytes;
    anyClipped |= row.clipped;
    stdout.writeln(
      '${row.name.padRight(28)} | '
      '${row.durationSec.toStringAsFixed(3).padLeft(8)} | '
      '${row.samples.toString().padLeft(8)} | '
      '${row.peakLinear.toStringAsFixed(3).padLeft(7)} | '
      '${row.peakDb.toStringAsFixed(2).padLeft(10)} | '
      '${row.bytes.toString().padLeft(9)} | '
      '${row.clipped ? 'YES!' : 'OK'}',
    );
  }
  stdout.writeln('-' * 92);
  stdout.writeln(
    'Generated ${report.length} WAV files in assets/audio/ '
    '(${(totalBytes / (1024.0 * 1024.0)).toStringAsFixed(2)} MB total). '
    'Clipping detected: ${anyClipped ? 'YES' : 'NONE'}.',
  );
  if (anyClipped) {
    exitCode = 1;
  }
}

Float64List _synthSloshLoop({
  required int seed,
  required double durationSec,
  required double centerHz,
  required double q,
  required double lfoHz,
  required double secondaryLfoHz,
}) {
  final n = (durationSec * _sampleRate).round();
  final extra = (_sampleRate * 0.25).round();
  final raw = Float64List(n + extra);
  final rng = math.Random(seed);

  // Two-pole resonant biquad bandpass coefficients at sample rate.
  final w0 = 2.0 * math.pi * centerHz / _sampleRate;
  final alpha = math.sin(w0) / (2.0 * q);
  final a0 = 1.0 + alpha;
  final b0 = alpha / a0;
  final b2 = -alpha / a0;
  final a1 = (-2.0 * math.cos(w0)) / a0;
  final a2 = (1.0 - alpha) / a0;

  var x1 = 0.0;
  var x2 = 0.0;
  var y1 = 0.0;
  var y2 = 0.0;

  for (var i = 0; i < raw.length; i++) {
    final t = i / _sampleRate;
    final white = rng.nextDouble() * 2.0 - 1.0;
    final bp = b0 * white + b2 * x2 - a1 * y1 - a2 * y2;
    x2 = x1;
    x1 = white;
    y2 = y1;
    y1 = bp;

    // Integer-periodic LFOs align phases identically across durationSec.
    final lfo =
        0.58 +
        0.30 * math.sin(2.0 * math.pi * lfoHz * t) +
        0.12 * math.cos(2.0 * math.pi * secondaryLfoHz * t);
    raw[i] = bp * lfo;
  }

  return _makeSeamlessLoop(raw, n);
}

Float64List _synthDropletPlink({
  required int seed,
  required double startHz,
  required double endHz,
  required double durationSec,
}) {
  final n = (durationSec * _sampleRate).round();
  final out = Float64List(n);
  final rng = math.Random(seed);
  var phase = 0.0;

  for (var i = 0; i < n; i++) {
    final t = i / _sampleRate;
    final prog = t / durationSec;
    final freq = startHz + (endHz - startHz) * (1.0 - math.exp(-t * 28.0));
    phase += 2.0 * math.pi * freq / _sampleRate;

    final env =
        math.min(1.0, t / 0.004) * math.exp(-prog * 7.2) * (1.0 - math.pow(prog, 8));
    final micro = (rng.nextDouble() * 2.0 - 1.0) * 0.05 * math.exp(-t * 60.0);
    out[i] = (math.sin(phase) + 0.18 * math.sin(phase * 2.02) + micro) * env;
  }
  return out;
}

Float64List _synthSpillSplash({
  required int seed,
  required double durationSec,
}) {
  final n = (durationSec * _sampleRate).round();
  final out = Float64List(n);
  final rng = math.Random(seed);
  var lpState = 0.0;
  var bubblePhase = 0.0;

  for (var i = 0; i < n; i++) {
    final t = i / _sampleRate;
    final prog = t / durationSec;
    // Sweep lowpass cutoff downward 3200 Hz -> 280 Hz for authentic splash body.
    final cutoffHz = 280.0 + 2920.0 * math.exp(-t * 8.5);
    final alpha = 1.0 - math.exp(-2.0 * math.pi * cutoffHz / _sampleRate);
    final noise = rng.nextDouble() * 2.0 - 1.0;
    lpState += alpha * (noise - lpState);

    final bubbleFreq = 340.0 + 240.0 * math.sin(t * 26.0);
    bubblePhase += 2.0 * math.pi * bubbleFreq / _sampleRate;
    final bubbleEnv = math.exp(-math.pow((t - 0.09) / 0.14, 2));

    final env =
        math.min(1.0, t / 0.006) * math.exp(-prog * 4.5) * (1.0 - math.pow(prog, 10));
    out[i] = (lpState * 1.6 + 0.28 * math.sin(bubblePhase) * bubbleEnv) * env;
  }
  return out;
}

Float64List _synthGlassClink({
  required int seed,
  required double durationSec,
}) {
  final n = (durationSec * _sampleRate).round();
  final out = Float64List(n);
  final rng = math.Random(seed);

  for (var i = 0; i < n; i++) {
    final t = i / _sampleRate;
    final prog = t / durationSec;
    final env1 = math.exp(-t * 26.0);
    final env2 = math.exp(-t * 36.0);
    final env3 = math.exp(-t * 48.0);
    final attack = math.min(1.0, t / 0.0015);
    final tail = 1.0 - math.pow(prog, 8);
    final click = (rng.nextDouble() * 2.0 - 1.0) * math.exp(-t * 220.0) * 0.35;

    out[i] =
        (0.55 * math.sin(2.0 * math.pi * 2180.0 * t) * env1 +
            0.35 * math.sin(2.0 * math.pi * 3490.0 * t) * env2 +
            0.22 * math.sin(2.0 * math.pi * 5120.0 * t) * env3 +
            click) *
        attack *
        tail;
  }
  return out;
}

Float64List _synthFootstep({
  required int seed,
  required double durationSec,
  required double bodyHz,
  required double endHz,
  required double gritAmount,
  required double gritCutoffHz,
  double metallicRingHz = 0.0,
}) {
  final n = (durationSec * _sampleRate).round();
  final out = Float64List(n);
  final rng = math.Random(seed);
  var phase = 0.0;
  var gritLp = 0.0;
  final alpha = 1.0 - math.exp(-2.0 * math.pi * gritCutoffHz / _sampleRate);

  for (var i = 0; i < n; i++) {
    final t = i / _sampleRate;
    final prog = t / durationSec;
    final freq = endHz + (bodyHz - endHz) * math.exp(-t * 45.0);
    phase += 2.0 * math.pi * freq / _sampleRate;

    final thud = math.sin(phase) * math.exp(-t * 36.0);
    final noise = rng.nextDouble() * 2.0 - 1.0;
    gritLp += alpha * (noise - gritLp);
    final grit = gritLp * gritAmount * math.exp(-t * 48.0);
    final ring = metallicRingHz > 0.0
        ? math.sin(2.0 * math.pi * metallicRingHz * t) *
              0.20 *
              math.exp(-t * 58.0)
        : 0.0;
    final gate = math.min(1.0, t / 0.0025) * (1.0 - math.pow(prog, 6));
    out[i] = (thud + grit + ring) * gate;
  }
  return out;
}

Float64List _synthUiPop({required double durationSec}) {
  final n = (durationSec * _sampleRate).round();
  final out = Float64List(n);
  var phase = 0.0;
  for (var i = 0; i < n; i++) {
    final t = i / _sampleRate;
    final prog = t / durationSec;
    final freq = 420.0 + 520.0 * math.min(1.0, t / 0.03);
    phase += 2.0 * math.pi * freq / _sampleRate;
    final env = math.min(1.0, t / 0.003) * math.exp(-t * 42.0) * (1.0 - math.pow(prog, 6));
    out[i] = math.sin(phase) * env;
  }
  return out;
}

Float64List _synthUiWhoosh({required int seed, required double durationSec}) {
  final n = (durationSec * _sampleRate).round();
  final out = Float64List(n);
  final rng = math.Random(seed);
  var x1 = 0.0;
  var x2 = 0.0;
  var y1 = 0.0;
  var y2 = 0.0;

  for (var i = 0; i < n; i++) {
    final prog = i / n;
    final centerHz = 300.0 + 1800.0 * math.sin(prog * math.pi);
    final w0 = 2.0 * math.pi * centerHz / _sampleRate;
    final alpha = math.sin(w0) / 3.0;
    final a0 = 1.0 + alpha;
    final x = rng.nextDouble() * 2.0 - 1.0;
    final bp = (alpha * (x - x2) - (-2.0 * math.cos(w0)) * y1 - (1.0 - alpha) * y2) / a0;
    x2 = x1;
    x1 = x;
    y2 = y1;
    y1 = bp;
    final env = math.sin(prog * math.pi);
    out[i] = bp * env;
  }
  return out;
}

Float64List _synthSuccessArpeggio({required double durationSec}) {
  const notes = <double>[523.25, 659.25, 783.99, 880.00, 1046.50];
  final n = (durationSec * _sampleRate).round();
  final out = Float64List(n);

  for (var k = 0; k < notes.length; k++) {
    final startIdx = (k * 0.095 * _sampleRate).round();
    final f = notes[k];
    for (var i = startIdx; i < n; i++) {
      final t = (i - startIdx) / _sampleRate;
      final noteEnv = math.min(1.0, t / 0.005) * math.exp(-t * 6.5);
      final tone =
          0.70 * math.sin(2.0 * math.pi * f * t) +
          0.22 * math.sin(2.0 * math.pi * f * 2.0 * t);
      out[i] += tone * noteEnv * 0.55;
    }
  }
  for (var i = 0; i < n; i++) {
    final tail = 1.0 - math.pow(i / n, 12);
    out[i] *= tail;
  }
  return out;
}

Float64List _synthFailSweep({required int seed, required double durationSec}) {
  final n = (durationSec * _sampleRate).round();
  final out = Float64List(n);
  final rng = math.Random(seed);
  var phase = 0.0;
  var lpNoise = 0.0;

  for (var i = 0; i < n; i++) {
    final t = i / _sampleRate;
    final prog = t / durationSec;
    // Descending trombone / comical pitch wobble (`330 Hz -> 85 Hz`).
    final wobble = 1.0 + 0.035 * math.sin(2.0 * math.pi * 11.0 * t);
    final freq = (330.0 * math.pow(0.25, prog) * wobble).clamp(65.0, 400.0);
    phase += 2.0 * math.pi * freq / _sampleRate;

    final brass =
        0.65 * math.sin(phase) +
        0.25 * math.sin(phase * 2.0) +
        0.10 * math.sin(phase * 3.0);
    final squelch = rng.nextDouble() * 2.0 - 1.0;
    lpNoise += 0.06 * (squelch - lpNoise);
    final env =
        math.min(1.0, t / 0.015) *
        (1.0 - 0.35 * prog) *
        (1.0 - math.pow(prog, 10));
    out[i] = (brass + lpNoise * 0.35) * env;
  }
  return out;
}

Float64List _synthAmbientLoop({
  required int seed,
  required double durationSec,
  required double bandHz,
  required double droneHz,
  required double chimeHz,
  required double crackleRate,
}) {
  final n = (durationSec * _sampleRate).round();
  final extra = (_sampleRate * 0.35).round();
  final raw = Float64List(n + extra);
  final rng = math.Random(seed);

  final w0 = 2.0 * math.pi * bandHz / _sampleRate;
  final alpha = math.sin(w0) / 2.2;
  final a0 = 1.0 + alpha;
  var x1 = 0.0;
  var x2 = 0.0;
  var y1 = 0.0;
  var y2 = 0.0;

  // Snap drone/chime to integer cycles inside durationSec for click-free wrapping!
  final droneHarmonic = (droneHz * durationSec).round() / durationSec;
  final chimeHarmonic = (chimeHz * durationSec).round() / durationSec;

  for (var i = 0; i < raw.length; i++) {
    final t = i / _sampleRate;
    final x = rng.nextDouble() * 2.0 - 1.0;
    final bp = (alpha * (x - x2) - (-2.0 * math.cos(w0)) * y1 - (1.0 - alpha) * y2) / a0;
    x2 = x1;
    x1 = x;
    y2 = y1;
    y1 = bp;

    final breeze = 0.65 + 0.35 * math.sin(2.0 * math.pi * (1.0 / durationSec) * t);
    final drone = 0.16 * math.sin(2.0 * math.pi * droneHarmonic * t);
    final chimeGate = math.pow(
      0.5 + 0.5 * math.sin(2.0 * math.pi * (2.0 / durationSec) * t),
      8,
    );
    final chime = 0.07 * math.sin(2.0 * math.pi * chimeHarmonic * t) * chimeGate;
    final grain = (rng.nextDouble() > 0.996 ? (rng.nextDouble() * 2.0 - 1.0) * crackleRate : 0.0);

    raw[i] = bp * breeze * 0.95 + drone + chime + grain;
  }

  return _makeSeamlessLoop(raw, n);
}

Float64List _synthMusicLoop({
  required int seed,
  required List<double> notesHz,
  required List<int> pattern,
  required double bassHz,
  required int bpm,
  required bool clapEnabled,
  required bool brightTone,
}) {
  final beatSec = 60.0 / bpm;
  final totalSec = beatSec * pattern.length;
  final n = (totalSec * _sampleRate).round();
  final out = Float64List(n);
  final rng = math.Random(seed);

  final samplesPerBeat = (beatSec * _sampleRate).round();
  for (var step = 0; step < pattern.length; step++) {
    final startIdx = step * samplesPerBeat;
    final noteHz = notesHz[pattern[step] % notesHz.length];
    final stepLen = (samplesPerBeat * 1.4).round();

    for (var offset = 0; offset < stepLen; offset++) {
      final idx = (startIdx + offset) % n;
      final t = offset / _sampleRate;

      // Marimba / kalimba pentatonic voice.
      final env = math.min(1.0, t / 0.004) * math.exp(-t * 7.5);
      final melody =
          math.sin(2.0 * math.pi * noteHz * t) +
          (brightTone ? 0.25 : 0.10) * math.sin(2.0 * math.pi * noteHz * 2.0 * t);

      // Warm bass on even beats.
      var bass = 0.0;
      if (step % 2 == 0) {
        final bEnv = math.min(1.0, t / 0.005) * math.exp(-t * 5.2);
        bass = 0.48 * math.sin(2.0 * math.pi * bassHz * t) * bEnv;
      }

      // Kick drum on steps 0, 4 (and beat 2 bounce).
      var drum = 0.0;
      if (step % 4 == 0 && t < 0.14) {
        final kFreq = 45.0 + 115.0 * math.exp(-t * 38.0);
        drum += 0.60 * math.sin(2.0 * math.pi * kFreq * t) * math.exp(-t * 24.0);
      }
      // Crisp shaker on every step + optional clap on 2 & 6.
      if (t < 0.045) {
        final shaker = (rng.nextDouble() * 2.0 - 1.0) * math.exp(-t * 85.0);
        drum += shaker * 0.18;
      }
      if (clapEnabled && step % 4 == 2 && t < 0.08) {
        final clap = (rng.nextDouble() * 2.0 - 1.0) * math.exp(-t * 42.0);
        drum += clap * 0.34;
      }

      out[idx] += melody * env * 0.46 + bass + drum;
    }
  }

  return out;
}

/// Crossfades the overflow tail `[n..n+tail]` back into `[0..tail]` for click-free loops.
Float64List _makeSeamlessLoop(Float64List extended, int loopLen) {
  final out = Float64List(loopLen);
  final fadeLen = math.min(loopLen ~/ 4, extended.length - loopLen);
  for (var i = 0; i < loopLen; i++) {
    out[i] = extended[i];
  }
  for (var i = 0; i < fadeLen; i++) {
    final w = i / fadeLen; // 0 -> 1 fade in of new start, blend out tail.
    out[i] = out[i] * w + extended[loopLen + i] * (1.0 - w);
  }
  return out;
}

_AudioStats _writeWav(
  Directory dir,
  String filename,
  Float64List samples, {
  required double targetPeak,
}) {
  var maxAbs = 0.0;
  for (var i = 0; i < samples.length; i++) {
    final a = samples[i].abs();
    if (a > maxAbs) {
      maxAbs = a;
    }
  }

  final safeTarget = math.min(targetPeak, _targetMaxPeak);
  final gain = maxAbs > 1e-9 ? safeTarget / maxAbs : 1.0;

  final pcmByteCount = samples.length * 2;
  final wavBytes = ByteData(44 + pcmByteCount);

  // RIFF/WAVE canonical header.
  _writeAscii(wavBytes, 0, 'RIFF');
  wavBytes.setUint32(4, 36 + pcmByteCount, Endian.little);
  _writeAscii(wavBytes, 8, 'WAVE');
  _writeAscii(wavBytes, 12, 'fmt ');
  wavBytes.setUint32(16, 16, Endian.little); // PCM fmt chunk length
  wavBytes.setUint16(20, 1, Endian.little); // PCM format = 1
  wavBytes.setUint16(22, 1, Endian.little); // Mono
  wavBytes.setUint32(24, _sampleRate, Endian.little);
  wavBytes.setUint32(28, _sampleRate * 2, Endian.little); // Byte rate
  wavBytes.setUint16(32, 2, Endian.little); // Block align
  wavBytes.setUint16(34, 16, Endian.little); // Bits per sample
  _writeAscii(wavBytes, 36, 'data');
  wavBytes.setUint32(40, pcmByteCount, Endian.little);

  var actualPeak = 0.0;
  var clipped = false;
  for (var i = 0; i < samples.length; i++) {
    final scaled = samples[i] * gain;
    if (scaled.abs() > 1.0) {
      clipped = true;
    }
    final q = (scaled * 32767.0).round().clamp(-32767, 32767);
    final lin = q.abs() / 32767.0;
    if (lin > actualPeak) {
      actualPeak = lin;
    }
    wavBytes.setInt16(44 + i * 2, q, Endian.little);
  }

  final file = File('${dir.path}/$filename');
  final rawBytes = wavBytes.buffer.asUint8List();
  file.writeAsBytesSync(rawBytes, flush: true);

  final peakDb = actualPeak > 1e-6
      ? 20.0 * math.log(actualPeak) / math.ln10
      : -120.0;
  return _AudioStats(
    name: filename,
    samples: samples.length,
    durationSec: samples.length / _sampleRate,
    peakLinear: actualPeak,
    peakDb: peakDb,
    clipped: clipped,
    bytes: rawBytes.length,
  );
}

void _writeAscii(ByteData bd, int offset, String ascii) {
  for (var i = 0; i < ascii.length; i++) {
    bd.setUint8(offset + i, ascii.codeUnitAt(i));
  }
}
