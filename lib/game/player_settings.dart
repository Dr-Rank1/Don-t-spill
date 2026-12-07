import 'package:flutter/material.dart';

import '../core/config.dart';
import '../sim/hand_model.dart';

/// Shared player calibration and accessibility preferences.
class PlayerSettings extends ChangeNotifier {
  /// Creates settings with optional initial calibration and assist overrides.
  PlayerSettings({
    CalibrationData initialCalibration = CalibrationData.identity,
    AssistSettings initialAssist = const AssistSettings(),
  }) : _calibration = initialCalibration,
       _assist = initialAssist;

  CalibrationData _calibration;
  AssistSettings _assist;

  /// Active hold-angle calibration offsets.
  CalibrationData get calibration => _calibration;

  /// Active assist & accessibility settings.
  AssistSettings get assist => _assist;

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
}
