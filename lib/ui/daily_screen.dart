import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_service.dart';
import '../core/config.dart';
import '../data/level_spec.dart';
import '../data/save_store.dart';
import '../data/world_spec.dart';
import '../game/level_generator.dart';
import '../game/player_progress.dart';
import '../game/player_settings.dart';
import '../game/replay_progress.dart';
import '../sim/glass_shape.dart';
import '../sim/liquid_spec.dart';
import 'daily_share_card.dart';
import 'game_screen.dart';
import 'theme.dart';

/// Daily Delivery hub: UTC-date seeded worldwide challenge, 1 official score per
/// UTC day, unlimited practice attempts, streak tracking & PNG share card.
class DailyScreen extends StatefulWidget {
  /// Creates the Daily Delivery hub screen.
  const DailyScreen({
    super.key,
    this.utcDateOverride,
    this.shareOverride,
  });

  /// Optional fixed UTC date for deterministic tests.
  final DateTime? utcDateOverride;

  /// Optional PNG share callback override for headless tests.
  final DailyPngShareCallback? shareOverride;

  @override
  State<DailyScreen> createState() => _DailyScreenState();
}

class _DailyScreenState extends State<DailyScreen> {
  final GlobalKey _shareBoundaryKey = GlobalKey(debugLabel: 'DailyShareCard');
  bool _isSharing = false;
  String? _shareFeedback;

  DateTime get _utcNow => (widget.utcDateOverride ?? DateTime.now()).toUtc();

  LevelSpec _buildDailySpec(DateTime utcDate) {
    final seed = LevelGenerator.dailySeedForDate(utcDate);
    return LevelGenerator(
      world: 'matatu_ride',
      difficulty: 0.58,
      seed: seed,
    ).generate(isDaily: true);
  }

  Future<void> _launchDailyShift(BuildContext context) async {
    final progress = context.read<PlayerProgress>();
    final replay = context.read<ReplayProgress>();
    context.read<AudioService?>()?.playUiPop();

    var worlds = progress.worlds;
    var levels = progress.levels;
    if (worlds.isEmpty) {
      worlds = await WorldCatalog.loadAll();
      levels = await LevelCatalog.loadAll();
      if (!context.mounted) {
        return;
      }
      progress.setWorldAndLevelData(worlds, levels);
    }

    final utcDate = _utcNow;
    final dailySpec = _buildDailySpec(utcDate);

    if (!context.mounted) {
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GameScreen(
          initialLevelId: dailySpec.id,
          initialLevelSpec: dailySpec,
          levelsOverride: levels,
          worldsOverride: worlds,
          isDailyMode: true,
          onDailyFinished: (
            score, {
            required int spillMarks,
            required String drinkId,
            required String cupId,
            required bool survivedMonkeyAt100,
          }) {
            final existingStreak = replay.dailyStreak;
            final summary = DailyShareService.buildEmojiSummary(
              remainingFraction: score.finalPercent,
              steadiness: score.steadiness,
              streak: existingStreak +
                  (replay.recordForUtcDate(utcDate)?.officialCompleted == true
                      ? 0
                      : 1),
              stars: score.stars,
              didSpillFail: score.didSpillFail,
              spillMarks: spillMarks,
            );
            replay.recordDailyRun(
              score: score,
              drinkId: drinkId,
              cupId: cupId,
              emojiSummary: summary,
              bestStarsByLevel: progress.bestStarsByLevel,
              utcDate: utcDate,
              survivedMonkeyAmbushAt100: survivedMonkeyAt100,
            );
          },
        ),
      ),
    );
  }

  Future<void> _shareOfficialCard(DailyRecord record, int streak) async {
    if (_isSharing) {
      return;
    }
    setState(() {
      _isSharing = true;
      _shareFeedback = null;
    });
    try {
      await DailyShareService.captureAndShare(
        boundaryKey: _shareBoundaryKey,
        utcDayKey: record.utcDayKey,
        summaryText: record.officialEmojiSummary,
        shareOverride: widget.shareOverride,
      );
      if (mounted) {
        setState(() {
          _shareFeedback = 'Share card ready!';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _shareFeedback = 'Could not capture card';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSharing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<PlayerSettings>();
    final replay = context.watch<ReplayProgress>();
    final strings = settings.strings;

    final utcDate = _utcNow;
    final dayKey = LevelGenerator.dailySeedForDate(utcDate);
    final record = replay.recordForUtcDate(utcDate);
    final hasOfficial = record?.officialCompleted ?? false;
    final dailySpec = _buildDailySpec(utcDate);

    return Scaffold(
      key: const Key('daily_screen'),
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
                  Row(
                    children: <Widget>[
                      PressableButton(
                        key: const Key('daily_back_button'),
                        label: strings.t('back'),
                        icon: Icons.arrow_back_rounded,
                        variant: PressableButtonVariant.neutral,
                        compact: true,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          strings.t('daily_title'),
                          style: AppTypography.displayTitle,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Container(
                        key: const Key('daily_streak_badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.chaiGold,
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          border: Border.all(color: AppColors.ink, width: 2.0),
                        ),
                        child: Text(
                          '${replay.dailyStreak}🔥 Streak',
                          style: AppTypography.label.copyWith(
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        children: <Widget>[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(AppSpacing.md),
                            decoration: BoxDecoration(
                              color: AppColors.cardWhite,
                              borderRadius: BorderRadius.circular(
                                AppRadii.card,
                              ),
                              border: Border.all(
                                color: AppColors.ink,
                                width: 2.2,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Text(
                                        dailySpec.displayTitle,
                                        style: AppTypography.cardTitle,
                                      ),
                                    ),
                                    Container(
                                      key: const Key('daily_mode_badge'),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: hasOfficial
                                            ? AppColors.warmSand
                                            : AppColors.tealMist,
                                        borderRadius: BorderRadius.circular(
                                          AppRadii.pill,
                                        ),
                                        border: Border.all(
                                          color: AppColors.ink,
                                          width: 1.5,
                                        ),
                                      ),
                                      child: Text(
                                        hasOfficial
                                            ? strings.t('daily_practice_badge')
                                            : strings.t('daily_official_badge'),
                                        style: AppTypography.label.copyWith(
                                          fontSize: 10,
                                          color: AppColors.ink,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '${dailySpec.drink.name}  •  ${GlassShapeSpec.forShape(dailySpec.cup).name}  •  ${dailySpec.lengthMeters.round()}m  •  Seed #$dayKey',
                                  style: AppTypography.body.copyWith(
                                    fontSize: 13,
                                    color: AppColors.inkMuted,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  strings.t('daily_rules'),
                                  style: AppTypography.label.copyWith(
                                    fontSize: 11.5,
                                    letterSpacing: 0.1,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          if (hasOfficial && record != null) ...<Widget>[
                            RepaintBoundary(
                              key: _shareBoundaryKey,
                              child: DailyShareCard(
                                key: const Key('daily_share_card_widget'),
                                utcDayKey: record.utcDayKey,
                                remainingFraction: record.officialPercent ?? 0.0,
                                steadiness: record.officialSteadiness ?? 0.0,
                                streak: replay.dailyStreak,
                                stars: record.officialStars ?? 0,
                                emojiSummary: record.officialEmojiSummary,
                                drink: LiquidSpec.byId(record.officialDrinkId),
                                cup: GlassShapeSpec.shapeFromId(
                                  record.officialCupId,
                                ),
                                isPractice: false,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            if (_shareFeedback != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  _shareFeedback!,
                                  style: AppTypography.label.copyWith(
                                    color: AppColors.coastalTealDark,
                                  ),
                                ),
                              ),
                            PressableButton(
                              key: const Key('daily_share_button'),
                              label: strings.t('daily_share_card'),
                              icon: Icons.ios_share_rounded,
                              variant: PressableButtonVariant.secondary,
                              onPressed: () => unawaited(
                                _shareOfficialCard(record, replay.dailyStreak),
                              ),
                            ),
                            if (record.practiceRunsCount > 0)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  'Practice runs today: ${record.practiceRunsCount}',
                                  style: AppTypography.label,
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  PressableButton(
                    key: const Key('daily_start_button'),
                    label: hasOfficial
                        ? strings.t('daily_play_practice')
                        : strings.t('daily_play_official'),
                    icon: Icons.play_arrow_rounded,
                    variant: PressableButtonVariant.primary,
                    expand: true,
                    onPressed: () => unawaited(_launchDailyShift(context)),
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
