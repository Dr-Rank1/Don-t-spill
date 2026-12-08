import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_service.dart';
import '../core/config.dart';
import '../data/level_spec.dart';
import '../data/world_spec.dart';
import '../game/level_generator.dart';
import '../game/player_progress.dart';
import '../game/player_settings.dart';
import 'game_screen.dart';
import 'pre_level_card.dart';
import 'theme.dart';

/// Per-world grid of levels displaying earned stars (shape + fill) and best
/// remaining liquid percentages, plus quick thumb launch into [PreLevelCardSheet].
class LevelSelectScreen extends StatelessWidget {
  /// Creates a level selection grid for [world].
  const LevelSelectScreen({
    super.key,
    required this.world,
    required this.worlds,
    required this.levels,
  });

  final WorldSpec world;
  final List<WorldSpec> worlds;
  final List<LevelSpec> levels;

  List<LevelSpec> _levelsForWorld() {
    final authored = levels.where((l) => l.worldId == world.id).toList();
    if (authored.length >= 3) {
      return authored;
    }
    // Worlds 4-6 pair 3 deterministic warm-up shifts with their authored boss.
    return <LevelSpec>[
      for (var w = 1; w <= 3; w++)
        LevelGenerator(
          world: world.id,
          difficulty: 0.25 + w * 0.2,
          seed: world.id.hashCode ^ (w * 31),
        ).generate(waveIndex: w),
      ...authored,
    ];
  }

  Future<void> _openPreLevel(BuildContext context, LevelSpec spec) async {
    final progress = context.read<PlayerProgress>();
    context.read<AudioService?>()?.playUiPop();
    final start = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChangeNotifierProvider<PlayerProgress>.value(
        value: progress,
        child: PreLevelCardSheet(level: spec, world: world),
      ),
    );
    if (start == true && context.mounted) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => GameScreen(
            initialLevelId: spec.id,
            initialLevelSpec: spec,
            levelsOverride: levels.isEmpty ? null : levels,
            worldsOverride: worlds.isEmpty ? null : worlds,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<PlayerSettings>();
    final progress = context.watch<PlayerProgress>();
    final strings = settings.strings;
    final worldLevels = _levelsForWorld();

    return Scaffold(
      key: const Key('level_select_screen'),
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
                        key: const Key('level_select_back_button'),
                        label: strings.t('back'),
                        icon: Icons.arrow_back_rounded,
                        variant: PressableButtonVariant.neutral,
                        compact: true,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          world.name,
                          key: const Key('level_select_title'),
                          style: AppTypography.displayTitle,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Expanded(
                    flex: 65,
                    child: GridView.builder(
                      itemCount: worldLevels.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: AppSpacing.sm,
                            crossAxisSpacing: AppSpacing.sm,
                            childAspectRatio: 1.05,
                          ),
                      itemBuilder: (context, idx) {
                        final spec = worldLevels[idx];
                        final stars = progress.bestStarsForLevel(spec.id);
                        final bestFrac = progress.bestPercentForLevel(spec.id);
                        final bestText = bestFrac == null
                            ? strings.t('level_best_none')
                            : strings.t('level_best_pct', <String, String>{
                                'pct': '${(bestFrac * 100).round()}',
                              });

                        return Semantics(
                          button: true,
                          label: '${spec.displayTitle}, $stars stars, $bestText',
                          child: InkWell(
                            key: Key('level_tile_${spec.id}'),
                            borderRadius: BorderRadius.circular(AppRadii.card),
                            onTap: () => _openPreLevel(context, spec),
                            child: Container(
                              padding: const EdgeInsets.all(AppSpacing.sm),
                              decoration: BoxDecoration(
                                color: AppColors.cardWhite,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.card,
                                ),
                                border: Border.all(
                                  color: spec.isBoss
                                      ? AppColors.chaiGoldDark
                                      : AppColors.ink,
                                  width: spec.isBoss ? 3.0 : 2.2,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: <Widget>[
                                      CircleAvatar(
                                        radius: 14,
                                        backgroundColor: spec.isBoss
                                            ? AppColors.chaiGold
                                            : AppColors.warmSand,
                                        child: Text(
                                          '${idx + 1}',
                                          style: AppTypography.button,
                                        ),
                                      ),
                                      if (spec.isBoss)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.chaiGold,
                                            borderRadius: BorderRadius.circular(
                                              AppRadii.pill,
                                            ),
                                          ),
                                          child: Text(
                                            strings.t('level_boss'),
                                            style: AppTypography.label.copyWith(
                                              fontSize: 10,
                                              color: AppColors.ink,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  Text(
                                    spec.displayTitle,
                                    style: AppTypography.cardTitle.copyWith(
                                      fontSize: 14,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: <Widget>[
                                      for (var s = 1; s <= 3; s++)
                                        Icon(
                                          s <= stars
                                              ? Icons.star_rounded
                                              : Icons.star_border_rounded,
                                          size: 20,
                                          color: s <= stars
                                              ? AppColors.chaiGold
                                              : AppColors.inkMuted,
                                        ),
                                    ],
                                  ),
                                  Text(
                                    bestText,
                                    style: AppTypography.label.copyWith(
                                      fontSize: 11,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: AppColors.cardWhite,
                      borderRadius: BorderRadius.circular(AppRadii.card),
                      border: Border.all(color: AppColors.ink, width: 2.5),
                    ),
                    child: PressableButton(
                      key: const Key('level_select_quick_play'),
                      label:
                          '${strings.t('home_play')}: ${worldLevels.first.displayTitle}',
                      icon: Icons.play_arrow_rounded,
                      variant: PressableButtonVariant.primary,
                      onPressed: () => _openPreLevel(context, worldLevels.first),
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
