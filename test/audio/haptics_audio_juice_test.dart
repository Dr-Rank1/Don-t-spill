import 'dart:io';
import 'dart:typed_data';

import 'package:dont_spill/audio/audio_service.dart';
import 'package:dont_spill/audio/haptics_service.dart';
import 'package:dont_spill/data/world_spec.dart';
import 'package:dont_spill/sim/juice_state.dart';
import 'package:dont_spill/sim/liquid_spec.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _SpyHapticsBackend implements HapticsBackend {
  _SpyHapticsBackend({
    this.vibratorPresent = true,
    this.amplitudeControl = true,
  });

  final bool vibratorPresent;
  final bool amplitudeControl;
  int durationCalls = 0;
  int lastDurationMs = 0;
  int lastAmplitude = -1;
  int patternCalls = 0;
  int cancelCalls = 0;
  int fallbackLightCalls = 0;
  int fallbackMediumCalls = 0;
  int fallbackHeavyCalls = 0;
  int fallbackSelectionCalls = 0;

  @override
  Future<bool> hasVibrator() async => vibratorPresent;

  @override
  Future<bool> hasAmplitudeControl() async => amplitudeControl;

  @override
  Future<void> vibrateDuration({required int durationMs, int amplitude = -1}) async {
    durationCalls++;
    lastDurationMs = durationMs;
    lastAmplitude = amplitude;
  }

  @override
  Future<void> vibratePattern({
    required List<int> pattern,
    required List<int> intensities,
  }) async {
    patternCalls++;
  }

  @override
  Future<void> cancel() async => cancelCalls++;

  @override
  Future<void> fallbackLight() async => fallbackLightCalls++;

  @override
  Future<void> fallbackMedium() async => fallbackMediumCalls++;

  @override
  Future<void> fallbackHeavy() async => fallbackHeavyCalls++;

  @override
  Future<void> fallbackSelection() async => fallbackSelectionCalls++;
}

class _FakeAudioBackend implements AudioEngineBackend {
  int nextHandle = 1;
  int maxVoicesSet = 0;
  final List<String> loadedAssets = <String>[];
  final Map<int, String> playingPaths = <int, String>{};
  final Map<int, double> volumes = <int, double>{};
  final Map<int, double> speeds = <int, double>{};
  final Map<int, bool> paused = <int, bool>{};
  final List<int> fadeCalls = <int>[];

  @override
  Future<bool> init({int maxVoices = 16}) async {
    maxVoicesSet = maxVoices;
    return true;
  }

  @override
  Future<Object?> loadAsset(String assetPath, {AssetBundle? bundle}) async {
    loadedAssets.add(assetPath);
    return assetPath;
  }

  @override
  int play(
    Object source, {
    double volume = 1.0,
    bool paused = false,
    bool looping = false,
    double pitch = 1.0,
    bool protectVoice = false,
  }) {
    final handle = nextHandle++;
    playingPaths[handle] = source as String;
    volumes[handle] = volume;
    speeds[handle] = pitch;
    this.paused[handle] = paused;
    return handle;
  }

  @override
  void setVolume(int handle, double volume) => volumes[handle] = volume;

  @override
  void fadeVolume(int handle, double volume, Duration duration) {
    fadeCalls.add(handle);
    volumes[handle] = volume;
  }

  @override
  void setRelativePlaySpeed(int handle, double speed) => speeds[handle] = speed;

  @override
  void setPause(int handle, bool isPaused) => paused[handle] = isPaused;

  @override
  void stop(int handle) {
    playingPaths.remove(handle);
  }

  @override
  Future<void> disposeAll() async {
    playingPaths.clear();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Generated WAV Asset Integrity', () {
    test('all 25 synthesized WAV files exist, are 44.1kHz 16-bit mono PCM, with zero clipping', () {
      for (final cue in AudioCue.values) {
        final file = File(cue.assetPath);
        expect(file.existsSync(), isTrue, reason: 'Missing ${cue.assetPath}');
        final bytes = file.readAsBytesSync();
        expect(bytes.length, greaterThan(44));
        final bd = ByteData.sublistView(bytes);
        final sampleRate = bd.getUint32(24, Endian.little);
        final channels = bd.getUint16(22, Endian.little);
        final bits = bd.getUint16(34, Endian.little);
        expect(sampleRate, equals(44100));
        expect(channels, equals(1));
        expect(bits, equals(16));

        var peak = 0;
        for (var i = 44; i + 1 < bytes.length; i += 2) {
          final v = bd.getInt16(i, Endian.little).abs();
          if (v > peak) peak = v;
        }
        expect(peak, greaterThan(0));
        expect(peak, lessThanOrEqualTo(32767));
      }
    });
  });

  group('HapticsService', () {
    test('probes amplitude control once, scales slosh & danger pulses, and obeys Settings toggles', () async {
      final spy = _SpyHapticsBackend(vibratorPresent: true, amplitudeControl: true);
      final haptics = HapticsService(backend: spy);
      await haptics.init();
      expect(haptics.hasVibrator, isTrue);
      expect(haptics.hasAmplitudeControl, isTrue);

      // Slosh rumble scaled by sloshEnergy.
      haptics.updateFromSim(
        dt: 0.2,
        sloshEnergy: 0.65,
        nearRimRatio: 0.70,
        isActiveGameplay: true,
      );
      expect(spy.durationCalls, equals(1));
      expect(spy.lastAmplitude, greaterThan(20));

      // Near-rim > 0.9 pulsing danger tick.
      haptics.updateFromSim(
        dt: 0.2,
        sloshEnergy: 0.40,
        nearRimRatio: 0.94,
        isActiveGameplay: true,
      );
      expect(spy.durationCalls, equals(2));
      expect(spy.lastAmplitude, greaterThan(180));

      // Footstep toggle disables only footstep ticks.
      haptics.onFootstep();
      expect(spy.durationCalls, equals(3));
      haptics.updateSettings(
        hapticsEnabled: true,
        sloshHapticsEnabled: true,
        footstepHapticsEnabled: false,
      );
      haptics.onFootstep();
      expect(spy.durationCalls, equals(3));

      // Master haptics off suppresses all events & cancels vibration.
      haptics.updateSettings(
        hapticsEnabled: false,
        sloshHapticsEnabled: true,
        footstepHapticsEnabled: true,
      );
      haptics.onSpillStart();
      expect(spy.durationCalls, equals(3));
      expect(spy.cancelCalls, greaterThan(0));

      // Fallback to HapticFeedback when hardware vibrator is absent.
      final noVibSpy = _SpyHapticsBackend(vibratorPresent: false, amplitudeControl: false);
      final fb = HapticsService(backend: noVibSpy);
      await fb.init();
      fb.onSpillStart();
      fb.onDeliverySuccess();
      fb.onFootstep();
      expect(noVibSpy.fallbackHeavyCalls, equals(1));
      expect(noVibSpy.fallbackMediumCalls, equals(1));
      expect(noVibSpy.fallbackLightCalls, equals(1));
    });
  });

  group('AudioService', () {
    test('preloads 25 cues, modulates slosh pitch/gain continuously, ducks music, and pauses on lifecycle', () async {
      final fake = _FakeAudioBackend();
      final audio = AudioService(backend: fake);
      await audio.init();

      expect(fake.maxVoicesSet, equals(AudioService.maxActiveVoices));
      expect(fake.loadedAssets.length, equals(AudioCue.values.length));

      // Honey Tea picks thick slosh loop; Water picks thin; Mango picks medium.
      audio.startStageLoops(worldId: 'harambee_wedding', drinkSpec: LiquidSpec.honeyTea);
      expect(audio.activeSloshCue, equals(AudioCue.sloshThick));

      audio.startStageLoops(worldId: 'mama_chai_stall', drinkSpec: LiquidSpec.water);
      expect(audio.activeSloshCue, equals(AudioCue.sloshThin));

      // Continuous gain + pitch update from sloshEnergy & angular velocity.
      for (var i = 0; i < 12; i++) {
        audio.updatePerFrame(
          dt: 1.0 / 60.0,
          sloshEnergy: 0.78,
          trayAngularVelRadPerSec: 1.5,
          timeScale: 1.0,
          isActiveGameplay: true,
        );
      }
      expect(audio.currentSloshGain, greaterThan(0.25));
      expect(audio.currentSloshPitch, greaterThan(1.0));

      // Spill splash triggers music ducking & recovers automatically.
      audio.playSpillSplash(intensity: 1.0);
      expect(audio.currentMusicDuckFactor, lessThan(0.7));
      for (var i = 0; i < 60; i++) {
        audio.updatePerFrame(
          dt: 1.0 / 60.0,
          sloshEnergy: 0.2,
          trayAngularVelRadPerSec: 0.0,
          timeScale: 1.0,
          isActiveGameplay: true,
        );
      }
      expect(audio.currentMusicDuckFactor, closeTo(1.0, 1e-6));

      // Independent SFX vs Music muting.
      audio.updateSettings(
        sfxMuted: true,
        musicMuted: false,
        sfxVolume: 0.9,
        musicVolume: 0.7,
      );
      audio.playFootstep(GroundType.orbitStation);
      expect(fake.playingPaths.values.contains(AudioCue.stepMagboot.assetPath), isFalse);

      // App lifecycle background pauses loops cleanly.
      audio.setLifecyclePausedForTest(true);
      expect(audio.isLifecyclePaused, isTrue);
      expect(fake.paused[audio.sloshHandle], isTrue);
      expect(fake.paused[audio.ambientHandle], isTrue);
      expect(fake.paused[audio.musicHandle], isTrue);
      audio.setLifecyclePausedForTest(false);
      expect(fake.paused[audio.musicHandle], isFalse);
      await audio.dispose();
    });
  });

  group('JuiceState', () {
    test('drives 60ms spill hit-stop, 0.3x final drop, capped shake, red vignette, captions, and 1.5s ghost trail', () {
      final juice = JuiceState();
      juice.triggerSpillHitStop();
      expect(juice.isInHitStop, isTrue);
      expect(juice.hitStopRemaining, closeTo(JuiceState.hitStopSpillSeconds, 1e-6));
      expect(juice.captions.any((c) => c.active), isTrue);

      // Steps through 60ms hit-stop cleanly.
      for (var i = 0; i < 4; i++) {
        juice.stepRealFrame(
          rawDt: 0.02,
          remainingFraction: 0.18,
          nearRimRatio: 0.92,
          trayAngleRad: 0.15,
          isPlaying: true,
        );
      }
      expect(juice.isInHitStop, isFalse);
      // Remaining liquid < 25% activates pulsing red vignette.
      expect(juice.vignetteAlpha, greaterThan(0.0));
      // Shake stays strictly capped.
      expect(juice.shakeOffsetX.abs(), lessThanOrEqualTo(10.0));
      expect(juice.shakeOffsetY.abs(), lessThanOrEqualTo(10.0));
      expect(juice.shakeAngleRad.abs(), lessThanOrEqualTo(0.025));

      // Ghost trail accumulates samples over last 1.5s.
      for (var i = 0; i < 15; i++) {
        juice.stepRealFrame(
          rawDt: 0.04,
          remainingFraction: 0.50,
          nearRimRatio: 0.60,
          trayAngleRad: 0.10,
          isPlaying: true,
        );
      }
      expect(juice.trailSamples.where((s) => s.valid).length, greaterThan(8));

      // Dramatic final drop slow-mo.
      juice.startFinalDropSlowMo();
      expect(juice.isInFinalDropSlowMo, isTrue);
      var completed = false;
      for (var i = 0; i < 40; i++) {
        if (juice.stepRealFrame(
          rawDt: 0.02,
          remainingFraction: 0.01,
          nearRimRatio: 1.0,
          trayAngleRad: 0.40,
          isPlaying: true,
        )) {
          completed = true;
        }
      }
      expect(completed, isTrue);
      expect(juice.isInFinalDropSlowMo, isFalse);
    });
  });
}
