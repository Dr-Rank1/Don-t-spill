import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_service.dart';
import '../core/config.dart';
import '../core/save_service.dart';
import '../game/hello_glass_controller.dart';
import '../game/player_progress.dart';
import '../game/player_settings.dart';
import '../render/glass_painter.dart';
import '../render/liquid_title_painter.dart';
import 'achievements_screen.dart';
import 'daily_screen.dart';
import 'dev/heatmap_screen.dart';
import 'dev/render_gallery_screen.dart';
import 'dev/sim_lab_screen.dart';
import 'dev/stage_gallery_screen.dart';
import 'marathon_screen.dart';
import 'relay_screen.dart';
import 'settings_screen.dart';
import 'shop_screen.dart';
import 'theme.dart';
import 'world_map_screen.dart';

/// Home hub showcasing the liquid-filled sloshing "Don't Spill" title glyphs,
/// live balance glass preview in the upper viewport, and Play / Daily / Shop /
/// Settings docked cleanly inside the bottom 40% for one-handed play.
class HelloGlassScreen extends StatefulWidget {
  /// Creates the Home screen.
  const HelloGlassScreen({super.key});

  @override
  State<HelloGlassScreen> createState() => _HelloGlassScreenState();
}

class _HelloGlassScreenState extends State<HelloGlassScreen> {
  final FocusNode _keyboardFocusNode = FocusNode(debugLabel: 'HelloGlassKeys');

  @override
  void dispose() {
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  Future<void> _pushSuspended(
    BuildContext context,
    HelloGlassController controller,
    Widget screen,
  ) async {
    context.read<AudioService?>()?.playUiPop();
    await controller.suspendForNavigation();
    if (!context.mounted) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    await controller.resumeFromNavigation();
  }

  Future<void> _openDailyShift(
    BuildContext context,
    HelloGlassController controller,
  ) async {
    await _pushSuspended(context, controller, const DailyScreen());
  }

  void _openDevLabsSheet(
    BuildContext context,
    HelloGlassController controller,
    String title,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(AppSpacing.md),
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.cardWhite,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: AppColors.ink, width: 2.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(title, style: AppTypography.cardTitle),
              const SizedBox(height: AppSpacing.sm),
              PressableButton(
                key: const Key('open_sim_lab_button'),
                label: 'Sim Lab (Physics & Floaters)',
                icon: Icons.science_rounded,
                variant: PressableButtonVariant.secondary,
                onPressed: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(
                    _pushSuspended(context, controller, const SimLabScreen()),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.xs),
              PressableButton(
                key: const Key('open_render_lab_button'),
                label: 'Render Lab (Shaders & Cups)',
                icon: Icons.water_drop_rounded,
                variant: PressableButtonVariant.primary,
                onPressed: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(
                    _pushSuspended(
                      context,
                      controller,
                      const RenderGalleryScreen(),
                    ),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.xs),
              PressableButton(
                key: const Key('open_stage_lab_button'),
                label: 'Stage Lab (6 Worlds & Baraka)',
                icon: Icons.landscape_rounded,
                variant: PressableButtonVariant.neutral,
                onPressed: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(
                    _pushSuspended(
                      context,
                      controller,
                      const StageGalleryScreen(),
                    ),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.xs),
              PressableButton(
                key: const Key('open_heatmap_button'),
                label: 'Spill Heatmap (Local Analytics)',
                icon: Icons.bar_chart_rounded,
                variant: PressableButtonVariant.secondary,
                onPressed: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(
                    _pushSuspended(
                      context,
                      controller,
                      const HeatmapScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.read<HelloGlassController>();
    final settings = context.watch<PlayerSettings>();
    final progress = context.watch<PlayerProgress?>();
    final saveService = context.read<SaveService?>();
    if (saveService != null && saveService.consumeRestoreBackupToast()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(settings.strings.t('save_restored_backup')),
              backgroundColor: AppColors.coastalTealDark,
            ),
          );
        }
      });
    }
    final strings = settings.strings;
    final showLabs = kDebugMode || controller.isDebugSource;

    return KeyboardListener(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: controller.handleKeyEvent,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          if (!_keyboardFocusNode.hasFocus) {
            _keyboardFocusNode.requestFocus();
          }
        },
        child: Scaffold(
          key: const Key('home_screen'),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: UiConfig.maxPortraitStageWidth,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      // Top utility bar: wallet badge + compact Labs sheet button.
                      Row(
                        children: <Widget>[
                          if (progress != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.warmSand,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.pill,
                                ),
                                border: Border.all(
                                  color: AppColors.ink,
                                  width: 2.0,
                                ),
                              ),
                              child: Text(
                                '${progress.tipsBalance}¢ • ${progress.totalStars}★',
                                key: const Key('home_wallet_badge'),
                                style: AppTypography.label.copyWith(
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                          const Spacer(),
                          if (showLabs)
                            PressableButton(
                              key: const Key('home_dev_labs_button'),
                              label: strings.t('home_dev_labs'),
                              icon: Icons.build_rounded,
                              variant: PressableButtonVariant.neutral,
                              compact: true,
                              onPressed: () => _openDevLabsSheet(
                                context,
                                controller,
                                strings.t('home_dev_labs'),
                              ),
                            ),
                        ],
                      ),
                      // Upper ~60% showcase: sloshing glyph title + live balance glass.
                      Expanded(
                        flex: 60,
                        child: AnimatedBuilder(
                          animation: controller,
                          builder: (context, _) {
                            final caution =
                                controller.renderRollRad.abs() >=
                                TiltConfig.tiltCautionRad;
                            return Column(
                              children: <Widget>[
                                const SizedBox(height: 4),
                                SizedBox(
                                  key: const Key('home_title_glyphs'),
                                  height: 92,
                                  width: double.infinity,
                                  child: Semantics(
                                    header: true,
                                    label: strings.t('app_title'),
                                    child: CustomPaint(
                                      painter: LiquidTitlePainter(
                                        rollRad: controller.renderRollRad,
                                        phaseSeconds: controller.phaseSeconds,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: caution
                                        ? AppColors.coralAlert.withValues(
                                            alpha: 0.16,
                                          )
                                        : AppColors.tealMist,
                                    borderRadius: BorderRadius.circular(
                                      AppRadii.pill,
                                    ),
                                    border: Border.all(
                                      color: caution
                                          ? AppColors.coralAlert
                                          : AppColors.coastalTealDark,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Icon(
                                        caution
                                            ? Icons.warning_amber_rounded
                                            : Icons.check_circle_outline_rounded,
                                        size: 14,
                                        color: caution
                                            ? AppColors.coralAlertDark
                                            : AppColors.coastalTealDark,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          caution
                                              ? strings.t('home_tilt_hint_caution')
                                              : strings.t('home_tilt_hint_calm'),
                                          overflow: TextOverflow.ellipsis,
                                          maxLines: 1,
                                          style: AppTypography.label.copyWith(
                                            color: AppColors.ink,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (controller.fallbackMessage != null) ...<Widget>[
                                  const SizedBox(height: 4),
                                  Container(
                                    key: const Key('sensor_fallback_banner'),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.warmSand,
                                      borderRadius: BorderRadius.circular(
                                        AppRadii.chip,
                                      ),
                                      border: Border.all(
                                        color: AppColors.ink,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: Text(
                                      controller.fallbackMessage!,
                                      style: AppTypography.label.copyWith(
                                        fontSize: 10,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                                Expanded(
                                  child: CustomPaint(
                                    key: const Key('hello_glass_canvas'),
                                    size: Size.infinite,
                                    painter: GlassOutlinePainter(
                                      controller: controller,
                                    ),
                                  ),
                                ),
                                if (controller.isDebugSource)
                                  Row(
                                    children: <Widget>[
                                      Text(
                                        'TILT',
                                        style: AppTypography.label.copyWith(
                                          fontSize: 11,
                                        ),
                                      ),
                                      Expanded(
                                        child: Slider(
                                          key: const Key('debug_roll_slider'),
                                          value: controller.rawSample.rollRad
                                              .clamp(
                                                -TiltConfig.maxDebugRollRad,
                                                TiltConfig.maxDebugRollRad,
                                              ),
                                          min: -TiltConfig.maxDebugRollRad,
                                          max: TiltConfig.maxDebugRollRad,
                                          onChanged: controller.setDebugRoll,
                                        ),
                                      ),
                                      PressableButton(
                                        label: '0°',
                                        variant: PressableButtonVariant.neutral,
                                        compact: true,
                                        semanticLabel: 'Center tilt',
                                        onPressed: controller.resetDebugTilt,
                                      ),
                                    ],
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      // Bottom thumb deck inside bottom 40% for effortless one-handed play.
                      Container(
                        key: const Key('home_bottom_deck'),
                        padding: const EdgeInsets.all(AppSpacing.md),
                        decoration: BoxDecoration(
                          color: AppColors.cardWhite,
                          borderRadius: BorderRadius.circular(AppRadii.card),
                          border: Border.all(color: AppColors.ink, width: 2.5),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Text(
                              strings.t('home_subtitle'),
                              style: AppTypography.label.copyWith(
                                color: AppColors.inkMuted,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: AppSpacing.xs + 2),
                            PressableButton(
                              key: const Key('open_play_button'),
                              label: strings.t('home_play'),
                              icon: Icons.play_arrow_rounded,
                              variant: PressableButtonVariant.primary,
                              expand: true,
                              onPressed: () => _pushSuspended(
                                context,
                                controller,
                                const WorldMapScreen(),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: PressableButton(
                                    key: const Key('home_daily_button'),
                                    label: strings.t('home_daily'),
                                    icon: Icons.today_rounded,
                                    variant: PressableButtonVariant.secondary,
                                    compact: true,
                                    onPressed: () => unawaited(
                                      _openDailyShift(context, controller),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Expanded(
                                  child: PressableButton(
                                    key: const Key('home_shop_button'),
                                    label: strings.t('home_shop'),
                                    icon: Icons.storefront_rounded,
                                    variant: PressableButtonVariant.neutral,
                                    compact: true,
                                    onPressed: () => _pushSuspended(
                                      context,
                                      controller,
                                      const ShopScreen(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Expanded(
                                  child: PressableButton(
                                    key: const Key('open_settings_button'),
                                    label: strings.t('home_settings'),
                                    icon: Icons.settings_rounded,
                                    variant: PressableButtonVariant.neutral,
                                    compact: true,
                                    onPressed: () => _pushSuspended(
                                      context,
                                      controller,
                                      const SettingsScreen(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: PressableButton(
                                    key: const Key('home_marathon_button'),
                                    label: strings.t('home_marathon'),
                                    icon: Icons.directions_run_rounded,
                                    variant: PressableButtonVariant.neutral,
                                    compact: true,
                                    onPressed: () => _pushSuspended(
                                      context,
                                      controller,
                                      const MarathonScreen(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Expanded(
                                  child: PressableButton(
                                    key: const Key('home_relay_button'),
                                    label: strings.t('home_relay'),
                                    icon: Icons.people_alt_rounded,
                                    variant: PressableButtonVariant.neutral,
                                    compact: true,
                                    onPressed: () => _pushSuspended(
                                      context,
                                      controller,
                                      const RelayScreen(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Expanded(
                                  child: PressableButton(
                                    key: const Key('home_badges_button'),
                                    label: strings.t('home_badges'),
                                    icon: Icons.workspace_premium_rounded,
                                    variant: PressableButtonVariant.neutral,
                                    compact: true,
                                    onPressed: () => _pushSuspended(
                                      context,
                                      controller,
                                      const AchievementsScreen(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
