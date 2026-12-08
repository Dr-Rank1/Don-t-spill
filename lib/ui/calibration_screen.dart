import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../core/tilt_source.dart';
import '../game/player_settings.dart';
import '../sim/hand_model.dart';
import 'theme.dart';

/// 3-second hold-angle calibration screen storing neutral roll/pitch offsets.
class CalibrationScreen extends StatefulWidget {
  /// Creates the calibration screen.
  const CalibrationScreen({
    super.key,
    this.tiltSourceFactory,
    this.duration = const Duration(milliseconds: 3000),
    this.isFirstLaunch = false,
    this.onFinished,
  });

  /// Optional tilt source factory for deterministic widget tests.
  final TiltSource Function()? tiltSourceFactory;

  /// Sampling duration (defaults to 3 seconds).
  final Duration duration;

  /// True during first-launch onboarding (Calibration -> Level 1 directly).
  final bool isFirstLaunch;

  /// Optional callback invoked when user finishes or skips onboarding calibration.
  final VoidCallback? onFinished;

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends State<CalibrationScreen>
    with SingleTickerProviderStateMixin {
  late final TiltSource _tiltSource;
  late final Ticker _ticker;
  StreamSubscription<TiltSample>? _sampleSub;

  bool _isSampling = false;
  bool _isComplete = false;
  double _progress = 0.0;
  double _sumRoll = 0.0;
  double _sumPitch = 0.0;
  int _sampleCount = 0;
  double _liveRollRad = 0.0;
  double _livePitchRad = 0.0;
  CalibrationData? _savedResult;

  @override
  void initState() {
    super.initState();
    _tiltSource = widget.tiltSourceFactory?.call() ?? createTiltSource();
    _ticker = createTicker(_onTick);
    _sampleSub = _tiltSource.samples.listen((sample) {
      if (!mounted) {
        return;
      }
      _liveRollRad = sample.rollRad;
      _livePitchRad = sample.pitchRad;
      if (_isSampling) {
        _sumRoll += sample.rollRad;
        _sumPitch += sample.pitchRad;
        _sampleCount++;
      }
      setState(() {});
    });
    unawaited(_startCalibration());
  }

  Future<void> _startCalibration() async {
    await _tiltSource.start();
    if (!mounted) {
      return;
    }
    _restartSampling();
  }

  void _restartSampling() {
    _ticker.stop();
    setState(() {
      _isSampling = true;
      _isComplete = false;
      _progress = 0.0;
      _sumRoll = 0.0;
      _sumPitch = 0.0;
      _sampleCount = 0;
      _savedResult = null;
    });
    _ticker.start();
  }

  void _onTick(Duration elapsed) {
    if (!mounted || !_isSampling) {
      return;
    }
    final current = _tiltSource.currentSample;
    _liveRollRad = current.rollRad;
    _livePitchRad = current.pitchRad;
    _sumRoll += current.rollRad;
    _sumPitch += current.pitchRad;
    _sampleCount++;

    final targetMs = math.max(1, widget.duration.inMilliseconds);
    final ratio = (elapsed.inMilliseconds / targetMs).clamp(0.0, 1.0);

    if (elapsed >= widget.duration) {
      _ticker.stop();
      final count = math.max(1, _sampleCount);
      final result = CalibrationData(
        neutralRollRad: _sumRoll / count,
        neutralPitchRad: _sumPitch / count,
        isCalibrated: true,
      );
      context.read<PlayerSettings>().setCalibration(result);
      setState(() {
        _isSampling = false;
        _isComplete = true;
        _progress = 1.0;
        _savedResult = result;
      });
      if (widget.isFirstLaunch) {
        context.read<PlayerSettings>().completeFirstLaunch();
        if (widget.onFinished != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              widget.onFinished!();
            }
          });
        }
      }
    } else {
      setState(() {
        _progress = ratio;
      });
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    unawaited(_sampleSub?.cancel());
    _tiltSource.dispose();
    super.dispose();
  }

  void _finishOrPop() {
    if (widget.onFinished != null) {
      context.read<PlayerSettings>().completeFirstLaunch();
      widget.onFinished!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<PlayerSettings>();
    final strings = settings.strings;
    final fallbackMsg = _tiltSource.fallbackMessage;
    final remainingSec = math.max(
      0.0,
      (widget.duration.inMilliseconds / 1000.0) * (1.0 - _progress),
    );
    final rollDeg = _liveRollRad * 180.0 / math.pi;
    final pitchDeg = _livePitchRad * 180.0 / math.pi;

    return Scaffold(
      key: const Key('calibration_screen'),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: UiConfig.maxPortraitStageWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      if (!widget.isFirstLaunch) ...<Widget>[
                        PressableButton(
                          label: strings.t('back'),
                          icon: Icons.arrow_back_rounded,
                          variant: PressableButtonVariant.neutral,
                          compact: true,
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                      ],
                      Expanded(
                        child: Text(
                          strings.t('calibration_title'),
                          style: AppTypography.displayTitle,
                        ),
                      ),
                      if (widget.isFirstLaunch)
                        PressableButton(
                          key: const Key('calibration_skip_button'),
                          label: strings.t('skip'),
                          variant: PressableButtonVariant.neutral,
                          compact: true,
                          onPressed: _finishOrPop,
                        ),
                    ],
                  ),
                  if (fallbackMsg != null) ...<Widget>[
                    const SizedBox(height: AppSpacing.sm),
                    _FallbackInfoBanner(message: fallbackMsg),
                  ],
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    decoration: BoxDecoration(
                      color: AppColors.cardWhite,
                      borderRadius: BorderRadius.circular(AppRadii.card),
                      border: Border.all(color: AppColors.ink, width: 2.5),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          _isComplete
                              ? Icons.check_circle_rounded
                              : Icons.screen_rotation_rounded,
                          size: 56,
                          color: _isComplete
                              ? AppColors.coastalTeal
                              : AppColors.chaiGold,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          strings.t('calibration_prompt'),
                          style: AppTypography.displayTitle,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          _isComplete
                              ? strings.t('calibration_done')
                              : strings.t('calibration_sampling', <String, String>{
                                  'sec': remainingSec.toStringAsFixed(1),
                                }),
                          style: AppTypography.body,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          child: LinearProgressIndicator(
                            key: const Key('calibration_progress'),
                            value: _progress,
                            minHeight: 14,
                            backgroundColor: AppColors.warmSand,
                            color: _isComplete
                                ? AppColors.coastalTeal
                                : AppColors.chaiGold,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          _savedResult != null
                              ? 'Saved Roll: ${(_savedResult!.neutralRollRad * 180 / math.pi).toStringAsFixed(1)}°  •  '
                                    'Pitch: ${(_savedResult!.neutralPitchRad * 180 / math.pi).toStringAsFixed(1)}°'
                              : 'Live Roll: ${rollDeg.toStringAsFixed(1)}°  •  '
                                    'Pitch: ${pitchDeg.toStringAsFixed(1)}°',
                          style: AppTypography.telemetrySub,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  if (_isComplete)
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: PressableButton(
                            key: const Key('calibration_retry_button'),
                            label: strings.t('calibration_recalibrate'),
                            variant: PressableButtonVariant.neutral,
                            onPressed: _restartSampling,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: PressableButton(
                            key: const Key('calibration_done_button'),
                            label: widget.isFirstLaunch
                                ? strings.t('calibration_continue')
                                : 'Asante! Done',
                            variant: PressableButtonVariant.primary,
                            onPressed: _finishOrPop,
                          ),
                        ),
                      ],
                    )
                  else
                    PressableButton(
                      key: const Key('calibration_restart_button'),
                      label: 'Restart 3s Timer',
                      variant: PressableButtonVariant.neutral,
                      onPressed: _restartSampling,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FallbackInfoBanner extends StatelessWidget {
  const _FallbackInfoBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.amberGlow.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(AppRadii.chip),
        border: Border.all(color: AppColors.ink, width: 2.0),
      ),
      child: Text(message, style: AppTypography.body),
    );
  }
}
