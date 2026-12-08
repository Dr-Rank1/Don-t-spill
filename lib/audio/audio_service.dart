import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import '../data/world_spec.dart';
import '../sim/liquid_spec.dart';

/// All preloaded WAV sound cues in `assets/audio/`.
enum AudioCue {
  sloshThin('assets/audio/slosh_thin.wav', isMusic: false, isLoop: true),
  sloshMedium('assets/audio/slosh_medium.wav', isMusic: false, isLoop: true),
  sloshThick('assets/audio/slosh_thick.wav', isMusic: false, isLoop: true),
  dropletPlink1('assets/audio/droplet_plink_1.wav', isMusic: false, isLoop: false),
  dropletPlink2('assets/audio/droplet_plink_2.wav', isMusic: false, isLoop: false),
  dropletPlink3('assets/audio/droplet_plink_3.wav', isMusic: false, isLoop: false),
  spillSplash('assets/audio/spill_splash.wav', isMusic: false, isLoop: false),
  glassClink('assets/audio/glass_clink.wav', isMusic: false, isLoop: false),
  stepPavement('assets/audio/step_pavement.wav', isMusic: false, isLoop: false),
  stepTurfDeck('assets/audio/step_turf_deck.wav', isMusic: false, isLoop: false),
  stepMagboot('assets/audio/step_magboot.wav', isMusic: false, isLoop: false),
  uiPop('assets/audio/ui_pop.wav', isMusic: false, isLoop: false),
  uiWhoosh('assets/audio/ui_whoosh.wav', isMusic: false, isLoop: false),
  successArpeggio('assets/audio/success_arpeggio.wav', isMusic: false, isLoop: false),
  failSweep('assets/audio/fail_sweep.wav', isMusic: false, isLoop: false),
  ambMamaChaiStall('assets/audio/amb_mama_chai_stall.wav', isMusic: false, isLoop: true),
  ambMatatuRide('assets/audio/amb_matatu_ride.wav', isMusic: false, isLoop: true),
  ambHarambeeWedding('assets/audio/amb_harambee_wedding.wav', isMusic: false, isLoop: true),
  ambLamuDhow('assets/audio/amb_lamu_dhow.wav', isMusic: false, isLoop: true),
  ambMaraSundowner('assets/audio/amb_mara_sundowner.wav', isMusic: false, isLoop: true),
  ambOrbitCafe('assets/audio/amb_orbit_cafe.wav', isMusic: false, isLoop: true),
  musicNairobiStroll('assets/audio/music_nairobi_stroll.wav', isMusic: true, isLoop: true),
  musicMatatuBounce('assets/audio/music_matatu_bounce.wav', isMusic: true, isLoop: true),
  musicFestiveHarambee('assets/audio/music_festive_harambee.wav', isMusic: true, isLoop: true),
  musicOrbitFloat('assets/audio/music_orbit_float.wav', isMusic: true, isLoop: true);

  const AudioCue(
    this.assetPath, {
    required this.isMusic,
    required this.isLoop,
  });

  final String assetPath;
  final bool isMusic;
  final bool isLoop;
}

/// Abstract backend interface wrapping [SoLoud] so tests can run cleanly
/// without requiring native audio device hardware.
abstract class AudioEngineBackend {
  Future<bool> init({int maxVoices = 16});
  Future<Object?> loadAsset(String assetPath, {AssetBundle? bundle});
  int play(
    Object source, {
    double volume = 1.0,
    bool paused = false,
    bool looping = false,
    double pitch = 1.0,
    bool protectVoice = false,
  });
  void setVolume(int handle, double volume);
  void fadeVolume(int handle, double volume, Duration duration);
  void setRelativePlaySpeed(int handle, double speed);
  void setPause(int handle, bool paused);
  void stop(int handle);
  Future<void> disposeAll();
}

/// Production backend backed by [SoLoud.instance].
class SoLoudAudioEngineBackend implements AudioEngineBackend {
  bool _ready = false;

  @override
  Future<bool> init({int maxVoices = 16}) async {
    try {
      final sl = SoLoud.instance;
      if (!sl.isInitialized) {
        await sl.init(sampleRate: 44100, bufferSize: 2048);
      }
      sl.setMaxActiveVoiceCount(maxVoices);
      _ready = true;
      return true;
    } catch (_) {
      _ready = false;
      return false;
    }
  }

  @override
  Future<Object?> loadAsset(String assetPath, {AssetBundle? bundle}) async {
    if (!_ready) {
      return null;
    }
    try {
      return await SoLoud.instance.loadAsset(
        assetPath,
        mode: LoadMode.memory,
        assetBundle: bundle,
      );
    } catch (_) {
      return null;
    }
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
    if (!_ready || source is! AudioSource) {
      return 0;
    }
    try {
      final handle = SoLoud.instance.play(
        source,
        volume: volume,
        paused: paused,
        looping: looping,
        scale: pitch,
      );
      if (handle.isError) {
        return 0;
      }
      if (protectVoice) {
        SoLoud.instance.setProtectVoice(handle, true);
      }
      return handle.id;
    } catch (_) {
      return 0;
    }
  }

  @override
  void setVolume(int handle, double volume) {
    if (!_ready || handle == 0) return;
    try {
      SoLoud.instance.setVolume(SoundHandle(handle), volume);
    } catch (_) {}
  }

  @override
  void fadeVolume(int handle, double volume, Duration duration) {
    if (!_ready || handle == 0) return;
    try {
      SoLoud.instance.fadeVolume(SoundHandle(handle), volume, duration);
    } catch (_) {}
  }

  @override
  void setRelativePlaySpeed(int handle, double speed) {
    if (!_ready || handle == 0) return;
    try {
      SoLoud.instance.setRelativePlaySpeed(SoundHandle(handle), speed);
    } catch (_) {}
  }

  @override
  void setPause(int handle, bool paused) {
    if (!_ready || handle == 0) return;
    try {
      SoLoud.instance.setPause(SoundHandle(handle), paused);
    } catch (_) {}
  }

  @override
  void stop(int handle) {
    if (!_ready || handle == 0) return;
    try {
      unawaited(SoLoud.instance.stop(SoundHandle(handle)));
    } catch (_) {}
  }

  @override
  Future<void> disposeAll() async {
    if (!_ready) return;
    _ready = false;
    try {
      await SoLoud.instance.disposeAllSources();
    } catch (_) {}
  }
}

/// Low-allocation audio manager driving pooled SFX, continuous slosh loops,
/// world ambience, 4 pentatonic music loops, music ducking, mute controls,
/// and Flutter app lifecycle pause/resume.
class AudioService with WidgetsBindingObserver {
  /// Creates the audio service using SoLoud by default.
  AudioService({AudioEngineBackend? backend})
    : _backend = backend ?? SoLoudAudioEngineBackend(),
      _sources = List<Object?>.filled(
        AudioCue.values.length,
        null,
        growable: false,
      );

  static const int maxActiveVoices = 16;
  static const Duration _duckFadeDuration = Duration(milliseconds: 90);
  static const Duration _recoverFadeDuration = Duration(milliseconds: 360);

  final AudioEngineBackend _backend;
  final List<Object?> _sources;

  bool _initializing = false;
  bool _initialized = false;
  bool _observerRegistered = false;
  bool _lifecyclePaused = false;
  bool _gameplayPaused = false;

  bool _sfxMuted = false;
  bool _musicMuted = false;
  double _sfxVolume = 0.85;
  double _musicVolume = 0.65;

  // Protected persistent loop handles (0 = inactive).
  AudioCue? _activeSloshCue;
  int _sloshHandle = 0;
  double _sloshGain = 0.0;
  double _sloshPitch = 1.0;

  AudioCue? _activeAmbientCue;
  int _ambientHandle = 0;

  AudioCue? _activeMusicCue;
  int _musicHandle = 0;
  double _musicDuckTimer = 0.0;
  double _musicDuckFactor = 1.0;

  // Cooldown gates & droplet index for zero-allocation event playback.
  int _dropletRoundRobin = 0;
  double _dropletCooldown = 0.0;
  double _splashCooldown = 0.0;
  double _clinkCooldown = 0.0;
  double _stepCooldown = 0.0;

  /// Whether SoLoud + preloaded assets are ready.
  bool get isInitialized => _initialized;

  /// Current active slosh cue (`sloshThin` / `sloshMedium` / `sloshThick`).
  AudioCue? get activeSloshCue => _activeSloshCue;

  /// Current active slosh voice handle (0 = inactive).
  int get sloshHandle => _sloshHandle;

  /// Current active world ambient voice handle (0 = inactive).
  int get ambientHandle => _ambientHandle;

  /// Current active music voice handle (0 = inactive).
  int get musicHandle => _musicHandle;

  /// Current continuous slosh gain (`[0, 1]`).
  double get currentSloshGain => _sloshGain;

  /// Current continuous slosh pitch speed (`[0.5, 1.8]`).
  double get currentSloshPitch => _sloshPitch;

  /// Current music duck factor (`< 1.0` during ducked events).
  double get currentMusicDuckFactor => _musicDuckFactor;

  /// Whether lifecycle backgrounding paused audio playback.
  bool get isLifecyclePaused => _lifecyclePaused;

  /// Initializes engine and preloads all 25 WAV assets once into fixed pool.
  Future<bool> init({AssetBundle? bundle}) async {
    if (_initialized) {
      return true;
    }
    if (_initializing) {
      return false;
    }
    _initializing = true;
    try {
      if (!_observerRegistered) {
        WidgetsBinding.instance.addObserver(this);
        _observerRegistered = true;
      }
      final ok = await _backend.init(maxVoices: maxActiveVoices);
      if (!ok) {
        return false;
      }
      for (var i = 0; i < AudioCue.values.length; i++) {
        _sources[i] = await _backend.loadAsset(
          AudioCue.values[i].assetPath,
          bundle: bundle,
        );
      }
      _initialized = true;
      return true;
    } finally {
      _initializing = false;
    }
  }

  /// Syncs mute and volume settings cleanly without reallocating.
  void updateSettings({
    required bool sfxMuted,
    required bool musicMuted,
    required double sfxVolume,
    required double musicVolume,
  }) {
    final safeSfx = sfxVolume.clamp(0.0, 1.0);
    final safeMusic = musicVolume.clamp(0.0, 1.0);
    final changed =
        _sfxMuted != sfxMuted ||
        _musicMuted != musicMuted ||
        (_sfxVolume - safeSfx).abs() > 1e-4 ||
        (_musicVolume - safeMusic).abs() > 1e-4;

    _sfxMuted = sfxMuted;
    _musicMuted = musicMuted;
    _sfxVolume = safeSfx;
    _musicVolume = safeMusic;

    if (!changed || !_initialized) {
      return;
    }
    _syncLoopVolumesAndPause();
  }

  /// Starts or switches stage audio loops (slosh viscosity, world ambient, world music).
  void startStageLoops({
    required String worldId,
    required LiquidSpec drinkSpec,
  }) {
    if (!_initialized) {
      return;
    }

    final targetSlosh = sloshCueForDrink(drinkSpec);
    if (_activeSloshCue != targetSlosh || _sloshHandle == 0) {
      if (_sloshHandle != 0) {
        _backend.stop(_sloshHandle);
        _sloshHandle = 0;
      }
      final src = _sources[targetSlosh.index];
      if (src != null) {
        _activeSloshCue = targetSlosh;
        _sloshHandle = _backend.play(
          src,
          volume: 0.0,
          looping: true,
          paused: _lifecyclePaused || _sfxMuted,
          protectVoice: true,
        );
      }
    }

    final targetAmb = ambientCueForWorld(worldId);
    if (_activeAmbientCue != targetAmb || _ambientHandle == 0) {
      if (_ambientHandle != 0) {
        _backend.stop(_ambientHandle);
        _ambientHandle = 0;
      }
      final src = _sources[targetAmb.index];
      if (src != null) {
        _activeAmbientCue = targetAmb;
        _ambientHandle = _backend.play(
          src,
          volume: _sfxMuted ? 0.0 : _sfxVolume * 0.22,
          looping: true,
          paused: _lifecyclePaused || _sfxMuted,
          protectVoice: true,
        );
      }
    }

    final targetMusic = musicCueForWorld(worldId);
    if (_activeMusicCue != targetMusic || _musicHandle == 0) {
      if (_musicHandle != 0) {
        _backend.stop(_musicHandle);
        _musicHandle = 0;
      }
      final src = _sources[targetMusic.index];
      if (src != null) {
        _activeMusicCue = targetMusic;
        _musicHandle = _backend.play(
          src,
          volume: _musicMuted ? 0.0 : _musicVolume * _musicDuckFactor,
          looping: true,
          paused: _lifecyclePaused || _musicMuted,
          protectVoice: true,
        );
      }
    }
  }

  /// Stops active stage slosh & ambient loops when leaving gameplay (music may continue or stop).
  void stopStageLoops({bool stopMusic = true}) {
    if (_sloshHandle != 0) {
      _backend.stop(_sloshHandle);
      _sloshHandle = 0;
      _activeSloshCue = null;
    }
    if (_ambientHandle != 0) {
      _backend.stop(_ambientHandle);
      _ambientHandle = 0;
      _activeAmbientCue = null;
    }
    if (stopMusic && _musicHandle != 0) {
      _backend.stop(_musicHandle);
      _musicHandle = 0;
      _activeMusicCue = null;
    }
    _sloshGain = 0.0;
    _sloshPitch = 1.0;
    _musicDuckTimer = 0.0;
    _musicDuckFactor = 1.0;
  }

  /// Pauses/resumes stage & music playback during in-game pause.
  void setGameplayPaused(bool paused) {
    _gameplayPaused = paused;
    _syncLoopVolumesAndPause();
  }

  /// Per-frame zero-allocation update modulating slosh loop gain/pitch & restoring music duck.
  void updatePerFrame({
    required double dt,
    required double sloshEnergy,
    required double trayAngularVelRadPerSec,
    required double timeScale,
    required bool isActiveGameplay,
  }) {
    if (_dropletCooldown > 0.0) _dropletCooldown -= dt;
    if (_splashCooldown > 0.0) _splashCooldown -= dt;
    if (_clinkCooldown > 0.0) _clinkCooldown -= dt;
    if (_stepCooldown > 0.0) _stepCooldown -= dt;

    if (!_initialized) {
      return;
    }

    // Smooth recovery from event music ducking without timer allocations.
    if (_musicDuckTimer > 0.0) {
      _musicDuckTimer -= dt;
      if (_musicDuckTimer <= 0.0) {
        _musicDuckTimer = 0.0;
        _musicDuckFactor = 1.0;
        if (_musicHandle != 0 && !_musicMuted && !_lifecyclePaused) {
          _backend.fadeVolume(_musicHandle, _musicVolume, _recoverFadeDuration);
        }
      }
    }

    // Continuous slosh gain & pitch driven by sloshEnergy + tray angular speed.
    if (_sloshHandle != 0) {
      final active = isActiveGameplay && !_lifecyclePaused && !_gameplayPaused && !_sfxMuted;
      final targetGain = active
          ? (sloshEnergy <= 0.04
                ? 0.0
                : (sloshEnergy * 0.68 * _sfxVolume).clamp(0.0, 0.85))
          : 0.0;
      final speedRatio = (trayAngularVelRadPerSec.abs() * 0.08).clamp(0.0, 0.28);
      final slowMoScale = timeScale < 0.85 ? (0.65 + 0.35 * timeScale) : 1.0;
      final targetPitch = ((0.84 + sloshEnergy * 0.28 + speedRatio) * slowMoScale)
          .clamp(0.55, 1.55);

      final smooth = math.min(1.0, dt * 14.0);
      final nextGain = _sloshGain + (targetGain - _sloshGain) * smooth;
      final nextPitch = _sloshPitch + (targetPitch - _sloshPitch) * smooth;

      if ((nextGain - _sloshGain).abs() > 0.004 ||
          (targetGain == 0.0 && _sloshGain != 0.0)) {
        _sloshGain = nextGain < 0.002 && targetGain == 0.0 ? 0.0 : nextGain;
        _backend.setVolume(_sloshHandle, _sloshGain);
      }
      if ((nextPitch - _sloshPitch).abs() > 0.006) {
        _sloshPitch = nextPitch;
        _backend.setRelativePlaySpeed(_sloshHandle, _sloshPitch);
      }
    }
  }

  /// Plays pooled droplet plink cycling cleanly through the 3 deterministic pitch sweeps.
  void playDropletPlink({double intensity = 0.8}) {
    if (!_canPlaySfx() || _dropletCooldown > 0.0) {
      return;
    }
    _dropletCooldown = 0.055;
    final cue = switch (_dropletRoundRobin) {
      0 => AudioCue.dropletPlink1,
      1 => AudioCue.dropletPlink2,
      _ => AudioCue.dropletPlink3,
    };
    _dropletRoundRobin = (_dropletRoundRobin + 1) % 3;
    _playOneShot(cue, volume: (0.48 + 0.30 * intensity) * _sfxVolume);
  }

  /// Plays spill splash & ducks music cleanly for 0.45 s.
  void playSpillSplash({double intensity = 1.0}) {
    if (_canPlaySfx() && _splashCooldown <= 0.0) {
      _splashCooldown = 0.18;
      _playOneShot(
        AudioCue.spillSplash,
        volume: (0.68 + 0.24 * intensity).clamp(0.0, 1.0) * _sfxVolume,
      );
    }
    _duckMusic(factor: 0.48, seconds: 0.45);
  }

  /// Plays glass / floating ice cube clink.
  void playGlassClink({double intensity = 0.8}) {
    if (!_canPlaySfx() || _clinkCooldown > 0.0) {
      return;
    }
    _clinkCooldown = 0.075;
    _playOneShot(
      AudioCue.glassClink,
      volume: (0.45 + 0.35 * intensity) * _sfxVolume,
      pitch: 0.92 + intensity * 0.16,
    );
  }

  /// Plays surface-matched footstep thud (`pavement`, `turf_deck`, or `magboot`).
  void playFootstep(GroundType groundType, {double speedMultiplier = 1.0}) {
    if (!_canPlaySfx() || _stepCooldown > 0.0) {
      return;
    }
    _stepCooldown = 0.14;
    final cue = stepCueForGround(groundType);
    final vol = (0.32 + 0.14 * speedMultiplier).clamp(0.18, 0.65) * _sfxVolume;
    _playOneShot(cue, volume: vol, pitch: 0.95 + (speedMultiplier - 1.0) * 0.12);
  }

  void playUiPop() {
    if (!_canPlaySfx()) return;
    _playOneShot(AudioCue.uiPop, volume: 0.65 * _sfxVolume);
  }

  void playUiWhoosh() {
    if (!_canPlaySfx()) return;
    _playOneShot(AudioCue.uiWhoosh, volume: 0.68 * _sfxVolume);
  }

  void playSuccessArpeggio() {
    if (_canPlaySfx()) {
      _playOneShot(AudioCue.successArpeggio, volume: 0.88 * _sfxVolume);
    }
    _duckMusic(factor: 0.35, seconds: 1.0);
  }

  void playFailSweep() {
    if (_canPlaySfx()) {
      _playOneShot(AudioCue.failSweep, volume: 0.85 * _sfxVolume);
    }
    _duckMusic(factor: 0.30, seconds: 0.95);
  }

  /// Selects thin / medium / thick slosh loop based on drink viscosity/damping.
  static AudioCue sloshCueForDrink(LiquidSpec spec) {
    if (spec.damping <= 0.95) {
      return AudioCue.sloshThin;
    }
    if (spec.damping <= 1.80) {
      return AudioCue.sloshMedium;
    }
    return AudioCue.sloshThick;
  }

  /// Maps world ID to its ambient loop asset.
  static AudioCue ambientCueForWorld(String worldId) => switch (worldId) {
    'mama_chai_stall' => AudioCue.ambMamaChaiStall,
    'matatu_ride' => AudioCue.ambMatatuRide,
    'harambee_wedding' => AudioCue.ambHarambeeWedding,
    'lamu_dhow' => AudioCue.ambLamuDhow,
    'mara_sundowner' => AudioCue.ambMaraSundowner,
    'orbit_cafe' => AudioCue.ambOrbitCafe,
    _ => AudioCue.ambMamaChaiStall,
  };

  /// Maps 6 worlds across our 4 pentatonic music loops cleanly.
  static AudioCue musicCueForWorld(String worldId) => switch (worldId) {
    'mama_chai_stall' => AudioCue.musicNairobiStroll,
    'matatu_ride' => AudioCue.musicMatatuBounce,
    'harambee_wedding' || 'mara_sundowner' => AudioCue.musicFestiveHarambee,
    'lamu_dhow' || 'orbit_cafe' => AudioCue.musicOrbitFloat,
    _ => AudioCue.musicNairobiStroll,
  };

  /// Maps ground surface style to footstep thud SFX.
  static AudioCue stepCueForGround(GroundType groundType) => switch (groundType) {
    GroundType.sidewalk || GroundType.matatuAisle => AudioCue.stepPavement,
    GroundType.gardenTurf || GroundType.dhowDeck || GroundType.savannahTrail =>
      AudioCue.stepTurfDeck,
    GroundType.orbitStation => AudioCue.stepMagboot,
  };

  bool _canPlaySfx() => _initialized && !_sfxMuted && !_lifecyclePaused;

  void _playOneShot(AudioCue cue, {required double volume, double pitch = 1.0}) {
    final src = _sources[cue.index];
    if (src == null) return;
    _backend.play(
      src,
      volume: volume.clamp(0.0, 1.0),
      pitch: pitch.clamp(0.5, 2.0),
    );
  }

  void _duckMusic({required double factor, required double seconds}) {
    if (!_initialized || _musicHandle == 0 || _musicMuted || _lifecyclePaused) {
      return;
    }
    _musicDuckFactor = factor.clamp(0.1, 1.0);
    _musicDuckTimer = math.max(_musicDuckTimer, seconds);
    _backend.fadeVolume(
      _musicHandle,
      (_musicVolume * _musicDuckFactor).clamp(0.0, 1.0),
      _duckFadeDuration,
    );
  }

  void _syncLoopVolumesAndPause() {
    final pauseSfxLoops = _lifecyclePaused || _gameplayPaused || _sfxMuted;
    final pauseMusicLoop = _lifecyclePaused || _musicMuted;

    if (_sloshHandle != 0) {
      _backend.setPause(_sloshHandle, pauseSfxLoops);
      _backend.setVolume(_sloshHandle, pauseSfxLoops ? 0.0 : _sloshGain);
    }
    if (_ambientHandle != 0) {
      _backend.setPause(_ambientHandle, pauseSfxLoops);
      _backend.setVolume(
        _ambientHandle,
        pauseSfxLoops ? 0.0 : _sfxVolume * 0.22,
      );
    }
    if (_musicHandle != 0) {
      _backend.setPause(_musicHandle, pauseMusicLoop);
      _backend.setVolume(
        _musicHandle,
        pauseMusicLoop ? 0.0 : (_musicVolume * _musicDuckFactor).clamp(0.0, 1.0),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final shouldPause = state != AppLifecycleState.resumed;
    if (_lifecyclePaused == shouldPause) {
      return;
    }
    _lifecyclePaused = shouldPause;
    _syncLoopVolumesAndPause();
  }

  /// Explicitly pauses/resumes lifecycle audio (for deterministic unit tests).
  void setLifecyclePausedForTest(bool paused) {
    _lifecyclePaused = paused;
    _syncLoopVolumesAndPause();
  }

  /// Releases lifecycle observer and SoLoud sources cleanly.
  Future<void> dispose() async {
    if (_observerRegistered) {
      WidgetsBinding.instance.removeObserver(this);
      _observerRegistered = false;
    }
    stopStageLoops(stopMusic: true);
    await _backend.disposeAll();
    _initialized = false;
  }
}
