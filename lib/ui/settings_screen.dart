import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../core/frame_governor.dart';
import '../core/tilt_source.dart';
import '../game/player_progress.dart';
import '../game/player_settings.dart';
import 'calibration_screen.dart';
import 'strings.dart';
import 'theme.dart';

/// Assist, accessibility, and hold-calibration settings screen.
class SettingsScreen extends StatelessWidget {
  /// Creates the Settings screen.
  const SettingsScreen({
    super.key,
    this.calibrationTiltSourceFactory,
  });

  /// Optional tilt source factory forwarded to [CalibrationScreen] in tests.
  final TiltSource Function()? calibrationTiltSourceFactory;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<PlayerSettings>();
    final governor = context.watch<FrameGovernor?>();
    final progress = context.watch<PlayerProgress?>();
    final strings = settings.strings;
    final assist = settings.assist;
    final cal = settings.calibration;

    final neutralRollDeg = (cal.neutralRollRad * 180.0 / math.pi)
        .toStringAsFixed(1);
    final neutralPitchDeg = (cal.neutralPitchRad * 180.0 / math.pi)
        .toStringAsFixed(1);

    return Scaffold(
      key: const Key('settings_screen'),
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
                      PressableButton(
                        key: const Key('settings_back_button'),
                        label: strings.t('back'),
                        icon: Icons.arrow_back_rounded,
                        variant: PressableButtonVariant.neutral,
                        compact: true,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          strings.t('settings_title'),
                          key: const Key('settings_title'),
                          style: AppTypography.displayTitle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                        _SettingsCard(
                          title: strings.t('settings_language'),
                          subtitle: strings.t('settings_language_sub'),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: PressableButton(
                                  key: const Key('settings_lang_en'),
                                  label: 'English',
                                  variant: settings.language == AppLanguage.en
                                      ? PressableButtonVariant.secondary
                                      : PressableButtonVariant.neutral,
                                  compact: true,
                                  onPressed: () =>
                                      settings.setLanguage(AppLanguage.en),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              Expanded(
                                child: PressableButton(
                                  key: const Key('settings_lang_sw'),
                                  label: 'Kiswahili',
                                  variant: settings.language == AppLanguage.sw
                                      ? PressableButtonVariant.secondary
                                      : PressableButtonVariant.neutral,
                                  compact: true,
                                  onPressed: () =>
                                      settings.setLanguage(AppLanguage.sw),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _SettingsCard(
                          title: strings.t('settings_quality'),
                          subtitle: strings.t('settings_quality_sub'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  for (final tier in QualityTier.values) ...<Widget>[
                                    Expanded(
                                      child: PressableButton(
                                        key: Key('settings_quality_${tier.name}'),
                                        label:
                                            tier.name[0].toUpperCase() +
                                            tier.name.substring(1),
                                        variant: settings.qualityTier == tier
                                            ? PressableButtonVariant.secondary
                                            : PressableButtonVariant.neutral,
                                        compact: true,
                                        onPressed: () => settings.setQualityTier(
                                          tier,
                                          manualOverride: true,
                                        ),
                                      ),
                                    ),
                                    if (tier != QualityTier.low)
                                      const SizedBox(width: AppSpacing.xs),
                                  ],
                                ],
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              SwitchListTile.adaptive(
                                key: const Key('settings_quality_auto_toggle'),
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  strings.t('settings_quality_auto'),
                                  style: AppTypography.body,
                                ),
                                subtitle: governor != null && !settings.manualQualityOverride
                                    ? Text(
                                        'Active: ${governor.activeTier.name.toUpperCase()}',
                                        style: AppTypography.label,
                                      )
                                    : null,
                                value: !settings.manualQualityOverride,
                                onChanged: settings.setAutoQualityGovernor,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _SettingsCard(
                          title: strings.t('settings_assist', <String, String>{
                            'level': '${assist.steadyAssistLevel}',
                          }),
                          subtitle: _assistDescription(
                            assist.steadyAssistLevel,
                            settings.language,
                          ),
                          child: Row(
                            children: <Widget>[
                              for (var lvl = 0; lvl <= 3; lvl++) ...<Widget>[
                                Expanded(
                                  child: PressableButton(
                                    key: Key('assist_level_$lvl'),
                                    label: lvl == 0
                                        ? (settings.language == AppLanguage.sw
                                              ? 'Zima'
                                              : 'Off')
                                        : '$lvl',
                                    variant: assist.steadyAssistLevel == lvl
                                        ? PressableButtonVariant.secondary
                                        : PressableButtonVariant.neutral,
                                    compact: true,
                                    onPressed: () =>
                                        settings.setSteadyAssistLevel(lvl),
                                  ),
                                ),
                                if (lvl < 3) const SizedBox(width: AppSpacing.xs),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _SettingsCard(
                          title: strings.t(
                            'settings_sensitivity',
                            <String, String>{
                              'mult': assist.sensitivity.toStringAsFixed(2),
                            },
                          ),
                          subtitle: settings.language == AppLanguage.sw
                              ? 'Hupima jinsi kuinama simu kunavyoinamisha sinia.'
                              : 'Scales how strongly phone roll tilts Baraka\'s tray.',
                          child: Slider(
                            key: const Key('settings_sensitivity_slider'),
                            value: assist.sensitivity,
                            min: AssistConfig.minSensitivity,
                            max: AssistConfig.maxSensitivity,
                            onChanged: settings.setSensitivity,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _SettingsCard(
                          title: strings.t('settings_accessibility'),
                          child: Column(
                            children: <Widget>[
                              SwitchListTile(
                                key: const Key('settings_invert_switch'),
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  strings.t('settings_invert'),
                                  style: AppTypography.cardTitle,
                                ),
                                subtitle: Text(
                                  settings.language == AppLanguage.sw
                                      ? 'Geuza upande wa kushoto/kulia kwa sinia.'
                                      : 'Flip left/right tray balance direction.',
                                  style: AppTypography.label,
                                ),
                                value: assist.invertRoll,
                                activeThumbColor: AppColors.coastalTeal,
                                onChanged: settings.setInvertRoll,
                              ),
                              const Divider(color: AppColors.outlineMuted),
                              SwitchListTile(
                                key: const Key('settings_left_hand_switch'),
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  strings.t('settings_mirror'),
                                  style: AppTypography.cardTitle,
                                ),
                                subtitle: Text(
                                  settings.language == AppLanguage.sw
                                      ? 'Huleta kitufe cha Fyonza upande wa kushoto.'
                                      : 'Mirrors carry arm leverage and places Sip button on the left.',
                                  style: AppTypography.label,
                                ),
                                value: assist.leftHandMirror,
                                activeThumbColor: AppColors.coastalTeal,
                                onChanged: settings.setLeftHandMirror,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _SettingsCard(
                          title: strings.t('settings_haptics'),
                          subtitle: settings.language == AppLanguage.sw
                              ? 'Mtetemo unalingana na mtikisiko na hatari ya kumwaga.'
                              : 'Vibration rumble scales with sloshEnergy and pulses near the rim.',
                          child: Column(
                            children: <Widget>[
                              SwitchListTile(
                                key: const Key('settings_haptics_switch'),
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  strings.t('settings_haptics_all'),
                                  style: AppTypography.cardTitle,
                                ),
                                subtitle: Text(
                                  settings.language == AppLanguage.sw
                                      ? 'Washa au zima mitetemo yote.'
                                      : 'Master toggle for spill, slosh, danger, and delivery haptics.',
                                  style: AppTypography.label,
                                ),
                                value: settings.hapticsEnabled,
                                activeThumbColor: AppColors.coastalTeal,
                                onChanged: settings.setHapticsEnabled,
                              ),
                              const Divider(color: AppColors.outlineMuted),
                              SwitchListTile(
                                key: const Key('settings_slosh_haptics_switch'),
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  strings.t('settings_haptics_slosh'),
                                  style: AppTypography.cardTitle,
                                ),
                                subtitle: Text(
                                  settings.language == AppLanguage.sw
                                      ? 'Mtetemo mfululizo na onyo juu ya 90%.'
                                      : 'Continuous slosh vibration plus danger pulse above 90% rim.',
                                  style: AppTypography.label,
                                ),
                                value: settings.sloshHapticsEnabled,
                                activeThumbColor: AppColors.coastalTeal,
                                onChanged: settings.hapticsEnabled
                                    ? settings.setSloshHapticsEnabled
                                    : null,
                              ),
                              const Divider(color: AppColors.outlineMuted),
                              SwitchListTile(
                                key: const Key(
                                  'settings_footstep_haptics_switch',
                                ),
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  strings.t('settings_haptics_steps'),
                                  style: AppTypography.cardTitle,
                                ),
                                subtitle: Text(
                                  settings.language == AppLanguage.sw
                                      ? 'Mtetemo mdogo kila Baraka anapopiga hatua.'
                                      : 'Subtle tactile tick on every stride footfall.',
                                  style: AppTypography.label,
                                ),
                                value: settings.footstepHapticsEnabled,
                                activeThumbColor: AppColors.coastalTeal,
                                onChanged: settings.hapticsEnabled
                                    ? settings.setFootstepHapticsEnabled
                                    : null,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _SettingsCard(
                          title: strings.t('settings_audio'),
                          subtitle: settings.language == AppLanguage.sw
                              ? 'Dhibiti sauti za mchezo na muziki kando.'
                              : 'Separate procedural SFX, ambient stage beds, and pentatonic music.',
                          child: Column(
                            children: <Widget>[
                              SwitchListTile(
                                key: const Key('settings_sfx_mute_switch'),
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  strings.t('settings_sfx_mute'),
                                  style: AppTypography.cardTitle,
                                ),
                                subtitle: Text(
                                  '${(settings.sfxVolume * 100).round()}%',
                                  style: AppTypography.label,
                                ),
                                value: settings.sfxMuted,
                                activeThumbColor: AppColors.coralAlert,
                                onChanged: settings.setSfxMuted,
                              ),
                              Slider(
                                key: const Key('settings_sfx_volume_slider'),
                                value: settings.sfxVolume,
                                min: 0.0,
                                max: 1.0,
                                onChanged: settings.sfxMuted
                                    ? null
                                    : settings.setSfxVolume,
                              ),
                              const Divider(color: AppColors.outlineMuted),
                              SwitchListTile(
                                key: const Key('settings_music_mute_switch'),
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  strings.t('settings_music_mute'),
                                  style: AppTypography.cardTitle,
                                ),
                                subtitle: Text(
                                  '${(settings.musicVolume * 100).round()}%',
                                  style: AppTypography.label,
                                ),
                                value: settings.musicMuted,
                                activeThumbColor: AppColors.coralAlert,
                                onChanged: settings.setMusicMuted,
                              ),
                              Slider(
                                key: const Key('settings_music_volume_slider'),
                                value: settings.musicVolume,
                                min: 0.0,
                                max: 1.0,
                                onChanged: settings.musicMuted
                                    ? null
                                    : settings.setMusicVolume,
                              ),
                            ],
                          ),
                        ),
                        if (progress != null) ...<Widget>[
                          const SizedBox(height: AppSpacing.md),
                          _SettingsCard(
                            title: strings.t('settings_dev'),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                SwitchListTile(
                                  key: const Key('settings_dev_unlock_switch'),
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    strings.t('settings_dev_unlock'),
                                    style: AppTypography.cardTitle,
                                  ),
                                  subtitle: const Text(
                                    'Bypass tip/star gates for instant loadout testing.',
                                    style: AppTypography.label,
                                  ),
                                  value: progress.devUnlockAll,
                                  activeThumbColor: AppColors.chaiGold,
                                  onChanged: (v) => progress.devUnlockAll = v,
                                ),
                                const Divider(color: AppColors.outlineMuted),
                                PressableButton(
                                  key: const Key(
                                    'settings_reset_progress_button',
                                  ),
                                  label: strings.t('settings_reset_progress'),
                                  icon: Icons.delete_forever_rounded,
                                  variant: PressableButtonVariant.danger,
                                  compact: true,
                                  onPressed: () => _confirmResetProgress(
                                    context,
                                    progress,
                                    settings,
                                    strings,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        _SettingsCard(
                          title: strings.t('settings_calibration'),
                          subtitle: cal.isCalibrated
                              ? 'Neutral Roll: $neutralRollDeg°  •  Neutral Pitch: $neutralPitchDeg°'
                              : 'Using default flat neutral hold (0.0°, 0.0°).',
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: PressableButton(
                                  key: const Key('open_calibration_button'),
                                  label: strings.t('settings_calibrate_btn'),
                                  icon: Icons.screen_rotation_rounded,
                                  variant: PressableButtonVariant.primary,
                                  compact: true,
                                  onPressed: () {
                                    Navigator.of(context).push<void>(
                                      MaterialPageRoute<void>(
                                        builder: (_) => CalibrationScreen(
                                          tiltSourceFactory:
                                              calibrationTiltSourceFactory,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              PressableButton(
                                key: const Key('reset_calibration_button'),
                                label: strings.t('settings_reset_cal_btn'),
                                variant: PressableButtonVariant.neutral,
                                compact: true,
                                onPressed: cal.isCalibrated
                                    ? settings.resetCalibration
                                    : null,
                              ),
                            ],
                          ),
                        ),
                      ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmResetProgress(
    BuildContext context,
    PlayerProgress progress,
    PlayerSettings settings,
    AppStrings strings,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        key: const Key('reset_progress_dialog'),
        backgroundColor: AppColors.cardWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: const BorderSide(color: AppColors.ink, width: 2.5),
        ),
        title: Text(
          strings.t('settings_reset_dialog_title'),
          style: AppTypography.cardTitle,
        ),
        content: Text(
          strings.t('settings_reset_dialog_body'),
          style: AppTypography.body,
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('reset_cancel_button'),
            onPressed: () => Navigator.of(dlgCtx).pop(false),
            child: Text(strings.t('cancel')),
          ),
          PressableButton(
            key: const Key('reset_confirm_button'),
            label: strings.t('confirm'),
            variant: PressableButtonVariant.danger,
            compact: true,
            onPressed: () => Navigator.of(dlgCtx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      progress.resetProgress();
      settings.resetOnboardingAndCalibration();
    }
  }

  static String _assistDescription(int level, AppLanguage lang) {
    if (lang == AppLanguage.sw) {
      return switch (level) {
        0 => 'Uendeshaji halisi wa mkono — mitikisiko kamili.',
        1 => 'Msaada mwepesi (hupunguza mitikisiko kwa 22%).',
        2 => 'Msaada wa kati (hupunguza mitikisiko kwa 45%).',
        _ => 'Msaada mkubwa (hupunguza mitikisiko kwa 68%).',
      };
    }
    return switch (level) {
      0 => 'Pure manual balance — full bumps and full control.',
      1 => 'Gentle steadying (22% softer bumps, light auto-level).',
      2 => 'Helpful steadying (45% softer bumps, moderate auto-level).',
      _ => 'Maximum steadying (68% softer bumps, strong auto-level).',
    };
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.title,
    this.subtitle,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.cardWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: const BorderSide(color: AppColors.ink, width: 2.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(title, style: AppTypography.label),
            if (subtitle != null) ...<Widget>[
              const SizedBox(height: 4),
              Text(subtitle!, style: AppTypography.body),
            ],
            const SizedBox(height: AppSpacing.sm),
            child,
          ],
        ),
      ),
    );
  }
}
