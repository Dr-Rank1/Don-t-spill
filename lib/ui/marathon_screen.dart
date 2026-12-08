import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_service.dart';
import '../core/config.dart';
import '../data/level_spec.dart';
import '../data/world_spec.dart';
import '../game/marathon_generator.dart';
import '../game/player_progress.dart';
import '../game/player_settings.dart';
import '../game/replay_progress.dart';
import '../render/glass_painter.dart';
import 'game_screen.dart';
import 'theme.dart';

/// Hub screen for Endless Marathon mode: world theme picker, live Top 10 local
/// leaderboard (`Score = distance x remaining%`), and one-tap thumb launch.
class MarathonScreen extends StatefulWidget {
  /// Creates the Endless Marathon screen.
  const MarathonScreen({super.key});

  @override
  State<MarathonScreen> createState() => _MarathonScreenState();
}

class _MarathonScreenState extends State<MarathonScreen> {
  String _selectedWorldId = 'mama_chai_stall';
  int _runCounter = 0;

  Future<void> _launchMarathon(BuildContext context) async {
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

    final chosenDrink = progress.selectedDrinkOverrideId != null
        ? progress.catalog.drinkById(progress.selectedDrinkOverrideId!)
        : null;
    final seed = 2026 + _runCounter++;
    final spec = MarathonGenerator(
      worldId: _selectedWorldId,
      seed: seed,
    ).buildInitialSpec(
      drink: chosenDrink,
      cup: progress.selectedCupOverride ?? GlassShape.tumbler,
    );

    if (!context.mounted) {
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GameScreen(
          initialLevelId: spec.id,
          initialLevelSpec: spec,
          levelsOverride: levels,
          worldsOverride: worlds,
          isMarathonMode: true,
          marathonSeed: seed,
          onMarathonFinished: (distanceMeters, remainingFrac, drinkId, cupId) {
            replay.recordMarathonRun(
              distanceMeters: distanceMeters,
              remainingFraction: remainingFrac,
              drinkId: drinkId,
              cupId: cupId,
              bestStarsByLevel: progress.bestStarsByLevel,
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<PlayerSettings>();
    final replay = context.watch<ReplayProgress>();
    final progress = context.watch<PlayerProgress>();
    final strings = settings.strings;
    final top10 = replay.marathonTop10;

    return Scaffold(
      key: const Key('marathon_screen'),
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
                        key: const Key('marathon_back_button'),
                        label: strings.t('back'),
                        icon: Icons.arrow_back_rounded,
                        variant: PressableButtonVariant.neutral,
                        compact: true,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          strings.t('marathon_title'),
                          style: AppTypography.displayTitle,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: AppColors.cardWhite,
                      borderRadius: BorderRadius.circular(AppRadii.card),
                      border: Border.all(color: AppColors.ink, width: 2.2),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          strings.t('marathon_rules'),
                          style: AppTypography.body.copyWith(fontSize: 13),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        SizedBox(
                          height: 36,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: WorldCatalog.worldIds.map((id) {
                              final world = progress.worlds.cast<WorldSpec?>().firstWhere(
                                    (w) => w?.id == id,
                                    orElse: () => null,
                                  );
                              final selected = _selectedWorldId == id;
                              return Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ChoiceChip(
                                  selected: selected,
                                  label: Text(
                                    world?.name ?? id,
                                    style: AppTypography.label.copyWith(
                                      fontSize: 11.5,
                                      color: AppColors.ink,
                                    ),
                                  ),
                                  selectedColor: AppColors.chaiGold,
                                  backgroundColor: AppColors.warmSand,
                                  side: const BorderSide(
                                    color: AppColors.ink,
                                    width: 1.5,
                                  ),
                                  onSelected: (_) {
                                    setState(() {
                                      _selectedWorldId = id;
                                    });
                                  },
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    strings.t('marathon_top10'),
                    style: AppTypography.label,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Expanded(
                    child: Container(
                      key: const Key('marathon_leaderboard_card'),
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.cardWhite,
                        borderRadius: BorderRadius.circular(AppRadii.card),
                        border: Border.all(color: AppColors.ink, width: 2.0),
                      ),
                      child: top10.isEmpty
                          ? Center(
                              child: Text(
                                strings.t('marathon_empty'),
                                style: AppTypography.body.copyWith(
                                  color: AppColors.inkMuted,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            )
                          : ListView.separated(
                              itemCount: top10.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 8),
                              itemBuilder: (context, idx) {
                                final e = top10[idx];
                                return Row(
                                  key: Key('marathon_entry_$idx'),
                                  children: <Widget>[
                                    CircleAvatar(
                                      radius: 13,
                                      backgroundColor: idx == 0
                                          ? AppColors.chaiGold
                                          : AppColors.warmSand,
                                      child: Text(
                                        '${idx + 1}',
                                        style: AppTypography.label.copyWith(
                                          color: AppColors.ink,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Expanded(
                                      child: Text(
                                        '${e.distanceMeters.toStringAsFixed(0)}m  •  ${e.remainingPercent.toStringAsFixed(0)}% left',
                                        style: AppTypography.body.copyWith(
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '${e.score}',
                                      style: AppTypography.cardTitle.copyWith(
                                        color: AppColors.coastalTealDark,
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  // Bottom-zone primary action for one-handed play.
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: PressableButton(
                          key: const Key('marathon_start_button'),
                          label: strings.t('marathon_start'),
                          icon: Icons.directions_run_rounded,
                          variant: PressableButtonVariant.primary,
                          expand: true,
                          onPressed: () => unawaited(_launchMarathon(context)),
                        ),
                      ),
                    ],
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
