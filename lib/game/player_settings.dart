import 'package:flutter/material.dart';

import '../core/config.dart';
import '../sim/hand_model.dart';

/// Shared player calibration, accessibility, haptics, and audio settings.
class PlayerSettings extends ChangeNotifier {
  /// Creates settings with optional overrides for tests.
  PlayerSettings({
    CalibrationData initialCalibration = CalibrationData.identity,
    AssistSettings initialAssist = const AssistSettings(),
    bool hapticsEnabled = true,
    bool sloshHapticsEnabled = true,
    bool footstepHapticsEnabled = true,
    bool sfxMuted = false,
    bool musicMuted = false,
    double sfxVolume = 0.85,
    double musicVolume = 0.65,
  }) : _calibration = initialCalibration,
       _assist = initialAssist,
       // ignore: prefer_initializing_formals
       _hapticsEnabled = hapticsEnabled,
       // ignore: prefer_initializing_formals
       _sloshHapticsEnabled = sloshHapticsEnabled,
       // ignore: prefer_initializing_formals
       _footstepHapticsEnabled = footstepHapticsEnabled,
       // ignore: prefer_initializing_formals
       _sfxMuted = sfxMuted,
       // ignore: prefer_initializing_formals
       _musicMuted = musicMuted,
       _sfxVolume = sfxVolume.clamp(0.0, 1.0),
       _musicVolume = musicVolume.clamp(0.0, 1.0);

  CalibrationData _calibration;
  AssistSettings _assist;
  bool _hapticsEnabled;
  bool _sloshHapticsEnabled;
  bool _footstepHapticsEnabled;
  bool _sfxMuted;
  bool _musicMuted;
  double _sfxVolume;
  double _musicVolume;

  /// Active hold-angle calibration offsets.
  CalibrationData get calibration => _calibration;

  /// Active assist & accessibility settings.
  AssistSettings get assist => _assist;

  /// Master haptics switch (scales slosh vibration, danger ticks, spill & delivery).
  bool get hapticsEnabled => _hapticsEnabled;

  /// Enables continuous slosh vibration & `nearRimRatio > 0.9` danger ticks.
  bool get sloshHapticsEnabled => _sloshHapticsEnabled;

  /// Enables subtle haptic ticks on Baraka's footsteps.
  bool get footstepHapticsEnabled => _footstepHapticsEnabled;

  /// Whether SFX & ambient audio layers are muted.
  bool get sfxMuted => _sfxMuted;

  /// Whether music layer is muted.
  bool get musicMuted => _musicMuted;

  /// Master SFX & ambience gain in `[0, 1]`.
  double get sfxVolume => _sfxVolume;

  /// Master music gain in `[0, 1]`.
  double get musicVolume => _musicVolume;

  /// Stores new neutral hold offsets from [CalibrationScreen].
  void setCalibration(CalibrationData data) {
    _calibration = data;
    notifyListeners();
  }

  /// Clears stored calibration back to `(0, 0)`.
  void resetCalibration() {
    _calibration = CalibrationData.identity;
    notifyListeners();
  }

  /// Sets Steady Assist level in `0..3`.
  void setSteadyAssistLevel(int level) {
    final clamped = level.clamp(0, AssistConfig.maxSteadyAssistLevel);
    if (clamped == _assist.steadyAssistLevel) {
      return;
    }
    _assist = _assist.copyWith(steadyAssistLevel: clamped);
    notifyListeners();
  }

  /// Sets roll input sensitivity in `0.5..2.0`.
  void setSensitivity(double sensitivity) {
    final clamped = sensitivity.clamp(
      AssistConfig.minSensitivity,
      AssistConfig.maxSensitivity,
    );
    _assist = _assist.copyWith(sensitivity: clamped);
    notifyListeners();
  }

  /// Sets whether roll direction is inverted.
  void setInvertRoll(bool invert) {
    if (invert == _assist.invertRoll) {
      return;
    }
    _assist = _assist.copyWith(invertRoll: invert);
    notifyListeners();
  }

  /// Sets whether tray carry/HUD controls mirror for left-handed play.
  void setLeftHandMirror(bool mirror) {
    if (mirror == _assist.leftHandMirror) {
      return;
    }
    _assist = _assist.copyWith(leftHandMirror: mirror);
    notifyListeners();
  }

  /// Enables or disables all haptics globally.
  void setHapticsEnabled(bool enabled) {
    if (_hapticsEnabled == enabled) {
      return;
    }
    _hapticsEnabled = enabled;
    notifyListeners();
  }

  /// Enables or disables continuous slosh vibration & danger ticks.
  void setSloshHapticsEnabled(bool enabled) {
    if (_sloshHapticsEnabled == enabled) {
      return;
    }
    _sloshHapticsEnabled = enabled;
    notifyListeners();
  }

  /// Enables or disables subtle footstep haptic ticks.
  void setFootstepHapticsEnabled(bool enabled) {
    if (_footstepHapticsEnabled == enabled) {
      return;
    }
    _footstepHapticsEnabled = enabled;
    notifyListeners();
  }

  /// Mutes or unmutes SFX & ambient loops independently of music.
  void setSfxMuted(bool muted) {
    if (_sfxMuted == muted) {
      return;
    }
    _sfxMuted = muted;
    notifyListeners();
  }

  /// Mutes or unmutes music loops independently of SFX.
  void setMusicMuted(bool muted) {
    if (_musicMuted == muted) {
      return;
    }
    _musicMuted = muted;
    notifyListeners();
  }

  /// Sets SFX gain in `[0, 1]`.
  void setSfxVolume(double value) {
    final clamped = value.clamp(0.0, 1.0);
    if ((_sfxVolume - clamped).abs() < 1e-4) {
      return;
    }
    _sfxVolume = clamped;
    notifyListeners();
  }

  /// Sets music gain in `[0, 1]`.
  void setMusicVolume(double value) {
    final clamped = value.clamp(0.0, 1.0);
    if ((_musicVolume - clamped).abs() < 1e-4) {
      return;
    }
    _musicVolume = clamped;
    notifyListeners();
  }
}
