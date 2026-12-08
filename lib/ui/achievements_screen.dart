import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../game/achievements.dart';
import '../game/player_progress.dart';
import '../game/player_settings.dart';
import '../game/replay_progress.dart';
import '../render/achievement_icon_painter.dart';
import 'strings.dart';
import 'theme.dart';

/// Displays all 20 procedural Achievements with shape-drawn emblems, unlock
/// state, and lifetime milestone progress counters.
class AchievementsScreen extends StatelessWidget {
  /// Creates the Achievements gallery screen.
  const AchievementsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<PlayerSettings>();
    final progress = context.watch<PlayerProgress>();
    final replay = context.watch<ReplayProgress>();
    final isSw = settings.language == AppLanguage.sw;
    final strings = settings.strings;

    const specs = AchievementCatalog.all;
    final unlockedCount = replay.unlockedCount;

    return Scaffold(
      key: const Key('achievements_screen'),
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
                        key: const Key('achievements_back_button'),
                        label: strings.t('back'),
                        icon: Icons.arrow_back_rounded,
                        variant: PressableButtonVariant.neutral,
                        compact: true,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          strings.t('ach_title'),
                          style: AppTypography.displayTitle,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Container(
                        key: const Key('achievements_count_badge'),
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
                          '$unlockedCount / ${specs.length}',
                          style: AppTypography.button,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Expanded(
                    child: ListView.separated(
                      key: const Key('achievements_list'),
                      itemCount: specs.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.sm),
                      itemBuilder: (context, idx) {
                        final spec = specs[idx];
                        final unlocked = replay.unlockedAchievements
                            .containsKey(spec.storageKey);
                        final prog = AchievementCatalog.progressFor(
                          spec,
                          snapshot: replay.snapshot,
                          bestStarsByLevel: progress.bestStarsByLevel,
                        );
                        return Container(
                          key: Key('achievement_card_${spec.storageKey}'),
                          padding: const EdgeInsets.all(AppSpacing.sm + 2),
                          decoration: BoxDecoration(
                            color: unlocked
                                ? AppColors.cardWhite
                                : AppColors.warmSand.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(AppRadii.button),
                            border: Border.all(
                              color: AppColors.ink,
                              width: unlocked ? 2.4 : 1.6,
                            ),
                          ),
                          child: Row(
                            children: <Widget>[
                              SizedBox(
                                width: 48,
                                height: 48,
                                child: CustomPaint(
                                  painter: AchievementIconPainter(
                                    emblem: spec.emblem,
                                    accentColor: Color(spec.accentHex),
                                    unlocked: unlocked,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        Expanded(
                                          child: Text(
                                            isSw ? spec.titleSw : spec.title,
                                            style: AppTypography.cardTitle
                                                .copyWith(fontSize: 14.5),
                                          ),
                                        ),
                                        if (unlocked)
                                          const Icon(
                                            Icons.verified_rounded,
                                            color: AppColors.coastalTeal,
                                            size: 20,
                                          ),
                                      ],
                                    ),
                                    Text(
                                      isSw ? spec.subtitleSw : spec.subtitle,
                                      style: AppTypography.label.copyWith(
                                        fontSize: 11.5,
                                        letterSpacing: 0.1,
                                      ),
                                    ),
                                    if (spec.targetCount > 1 && !unlocked)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(
                                          '$prog / ${spec.targetCount}',
                                          style: AppTypography.label.copyWith(
                                            fontSize: 10.5,
                                            color: AppColors.coastalTealDark,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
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
}
