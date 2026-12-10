import 'package:flutter/material.dart';

import '../core/config.dart';
import '../sim/hand_model.dart';
import '../ui/strings.dart';

/// Shared player calibration, accessibility, haptics, audio, quality,
/// language, and first-launch tutorial state.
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
    QualityTier? qualityTier,
    bool manualQualityOverride = false,
    AppLanguage language = AppLanguage.en,
    bool hasCompletedFirstLaunch = false,
    bool tutorialSkipped = false,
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
       _musicVolume = musicVolume.clamp(0.0, 1.0),
       _qualityTier = qualityTier ?? RenderQualityConfig.defaultQualityTier,
       // ignore: prefer_initializing_formals
       _manualQualityOverride = manualQualityOverride,
       // ignore: prefer_initializing_formals
       _language = language,
       // ignore: prefer_initializing_formals
       _hasCompletedFirstLaunch = hasCompletedFirstLaunch,
       // ignore: prefer_initializing_formals
       _tutorialSkipped = tutorialSkipped;

  CalibrationData _calibration;
  AssistSettings _assist;
  bool _hapticsEnabled;
  bool _sloshHapticsEnabled;
  bool _footstepHapticsEnabled;
  bool _sfxMuted;
  bool _musicMuted;
  double _sfxVolume;
  double _musicVolume;
  QualityTier _qualityTier;
  bool _manualQualityOverride;
  AppLanguage _language;
  bool _hasCompletedFirstLaunch;
  bool _tutorialSkipped;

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

  /// Rendering quality preset (`high`, `medium`, `low`).
  QualityTier get qualityTier => _qualityTier;

  /// Whether user explicitly overrode [FrameGovernor] auto quality scaling.
  bool get manualQualityOverride => _manualQualityOverride;

  /// Selected UI display language (`en` or `sw`).
  AppLanguage get language => _language;

  /// Convenience localized strings helper for current [language].
  AppStrings get strings => AppStrings.of(_language);

  /// True once initial first-launch calibration -> tutorial Level 1 flow ran.
  bool get hasCompletedFirstLaunch => _hasCompletedFirstLaunch;

  /// True when player dismissed/skipped coach marks on Tutorial Levels 1-3.
  bool get tutorialSkipped => _tutorialSkipped;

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

  /// Sets graphics quality tier (`high`, `medium`, `low`) and optionally pins
  /// manual override so [FrameGovernor] honors Settings directly.
  void setQualityTier(QualityTier tier, {bool manualOverride = true}) {
    if (_qualityTier == tier && _manualQualityOverride == manualOverride) {
      return;
    }
    _qualityTier = tier;
    _manualQualityOverride = manualOverride;
    notifyListeners();
  }

  /// Toggles automatic [FrameGovernor] p95 quality adaptation.
  void setAutoQualityGovernor(bool autoEnabled) {
    final nextManual = !autoEnabled;
    if (_manualQualityOverride == nextManual) {
      return;
    }
    _manualQualityOverride = nextManual;
    notifyListeners();
  }

  /// Switches UI display language (`en` or `sw`).
  void setLanguage(AppLanguage lang) {
    if (_language == lang) {
      return;
    }
    _language = lang;
    notifyListeners();
  }

  /// Marks the first-launch Calibration -> Level 1 onboarding complete.
  void completeFirstLaunch() {
    if (_hasCompletedFirstLaunch) {
      return;
    }
    _hasCompletedFirstLaunch = true;
    notifyListeners();
  }

  /// Enables or skips interactive tutorial coach marks on Levels 1-3.
  void setTutorialSkipped(bool skipped) {
    if (_tutorialSkipped == skipped) {
      return;
    }
    _tutorialSkipped = skipped;
    notifyListeners();
  }

  /// Resets calibration & tutorial onboarding cleanly on full progress wipe.
  void resetOnboardingAndCalibration() {
    _calibration = CalibrationData.identity;
    _hasCompletedFirstLaunch = false;
    _tutorialSkipped = false;
    notifyListeners();
  }

  /// Serializes all player settings into a JSON map.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'neutralRollRad': _calibration.neutralRollRad,
    'neutralPitchRad': _calibration.neutralPitchRad,
    'isCalibrated': _calibration.isCalibrated,
    'steadyAssistLevel': _assist.steadyAssistLevel,
    'sensitivity': _assist.sensitivity,
    'invertRoll': _assist.invertRoll,
    'leftHandMirror': _assist.leftHandMirror,
    'hapticsEnabled': _hapticsEnabled,
    'sloshHapticsEnabled': _sloshHapticsEnabled,
    'footstepHapticsEnabled': _footstepHapticsEnabled,
    'sfxMuted': _sfxMuted,
    'musicMuted': _musicMuted,
    'sfxVolume': _sfxVolume,
    'musicVolume': _musicVolume,
    'qualityTier': _qualityTier.name,
    'manualQualityOverride': _manualQualityOverride,
    'language': _language.name,
    'hasCompletedFirstLaunch': _hasCompletedFirstLaunch,
    'tutorialSkipped': _tutorialSkipped,
  };

  /// Restores player settings cleanly from validated [json].
  void applyJson(Map<String, dynamic> json) {
    _calibration = CalibrationData(
      neutralRollRad: (json['neutralRollRad'] as num?)?.toDouble() ?? 0.0,
      neutralPitchRad: (json['neutralPitchRad'] as num?)?.toDouble() ?? 0.0,
      isCalibrated: json['isCalibrated'] as bool? ?? false,
    );
    _assist = AssistSettings(
      steadyAssistLevel: (json['steadyAssistLevel'] as num?)?.toInt() ?? 0,
      sensitivity: (json['sensitivity'] as num?)?.toDouble() ?? 1.0,
      invertRoll: json['invertRoll'] as bool? ?? false,
      leftHandMirror: json['leftHandMirror'] as bool? ?? false,
    );
    _hapticsEnabled = json['hapticsEnabled'] as bool? ?? true;
    _sloshHapticsEnabled = json['sloshHapticsEnabled'] as bool? ?? true;
    _footstepHapticsEnabled = json['footstepHapticsEnabled'] as bool? ?? true;
    _sfxMuted = json['sfxMuted'] as bool? ?? false;
    _musicMuted = json['musicMuted'] as bool? ?? false;
    _sfxVolume = ((json['sfxVolume'] as num?)?.toDouble() ?? 0.85).clamp(0.0, 1.0);
    _musicVolume =
        ((json['musicVolume'] as num?)?.toDouble() ?? 0.65).clamp(0.0, 1.0);
    final tierName = json['qualityTier'] as String? ?? QualityTier.high.name;
    _qualityTier = QualityTier.values.firstWhere(
      (e) => e.name == tierName,
      orElse: () => QualityTier.high,
    );
    _manualQualityOverride = json['manualQualityOverride'] as bool? ?? false;
    final langName = json['language'] as String? ?? AppLanguage.en.name;
    _language = AppLanguage.values.firstWhere(
      (e) => e.name == langName,
      orElse: () => AppLanguage.en,
    );
    _hasCompletedFirstLaunch =
        json['hasCompletedFirstLaunch'] as bool? ?? false;
    _tutorialSkipped = json['tutorialSkipped'] as bool? ?? false;
    notifyListeners();
  }
}
