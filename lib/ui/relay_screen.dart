import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_service.dart';
import '../core/config.dart';
import '../data/level_spec.dart';
import '../data/world_spec.dart';
import '../game/level_generator.dart';
import '../game/player_progress.dart';
import '../game/player_settings.dart';
import '../game/replay_progress.dart';
import '../game/scoring.dart';
import 'game_screen.dart';
import 'strings.dart';
import 'theme.dart';

/// Phases of the 2-player local Pass-and-Play Relay match.
enum RelayPhase {
  lobby,
  handoffToP2,
  podium,
}

/// Funny Swahili-flavored podium commentary generated from match scores.
abstract final class RelayPodiumCaptions {
  /// Returns a crisp, playful podium caption comparing P1 vs P2 outcomes.
  static String captionFor({
    required String p1Name,
    required String p2Name,
    required LevelScore p1,
    required LevelScore p2,
  }) {
    if (p1.didSpillFail && p2.didSpillFail) {
      return 'Both waiters drenched the tablecloth! Mop duty awaits!';
    }
    final diffPct = ((p1.finalPercent - p2.finalPercent) * 100).abs();
    final winner = p1.finalPercent >= p2.finalPercent ? p1Name : p2Name;
    if (diffPct < 0.8) {
      return 'Dead heat! Check both shoes for secret chai drops!';
    }
    if (diffPct < 6.0) {
      return '$winner edges it by a fingernail — photo finish at the counter!';
    }
    if (diffPct > 25.0) {
      return '$winner balanced like a sculptor while the runner-up watered the pavement!';
    }
    return 'Safi sana $winner — clear winner on the shared tray course!';
  }
}

/// 2-player single-device Pass-and-Play Relay mode:
/// Player 1 & Player 2 take turns on the identical seeded course with fresh glasses,
/// then compare Remaining %, Steadiness, and Tips on a side-by-side Podium.
class RelayScreen extends StatefulWidget {
  /// Creates the Pass-and-Play Relay screen.
  const RelayScreen({
    super.key,
    this.initialPhase = RelayPhase.lobby,
    this.initialP1Score,
    this.initialP2Score,
    this.initialSeed = 4040,
  });

  final RelayPhase initialPhase;
  final LevelScore? initialP1Score;
  final LevelScore? initialP2Score;
  final int initialSeed;

  @override
  State<RelayScreen> createState() => _RelayScreenState();
}

class _RelayScreenState extends State<RelayScreen> {
  final TextEditingController _p1Controller = TextEditingController(
    text: 'Baraka P1',
  );
  final TextEditingController _p2Controller = TextEditingController(
    text: 'Amina P2',
  );

  late RelayPhase _phase;
  late int _courseSeed;
  String _worldId = 'harambee_wedding';
  LevelScore? _p1Score;
  LevelScore? _p2Score;

  @override
  void initState() {
    super.initState();
    _phase = widget.initialPhase;
    _courseSeed = widget.initialSeed;
    _p1Score = widget.initialP1Score;
    _p2Score = widget.initialP2Score;
  }

  @override
  void dispose() {
    _p1Controller.dispose();
    _p2Controller.dispose();
    super.dispose();
  }

  LevelSpec _buildRelayCourse() {
    return LevelGenerator(
      world: _worldId,
      difficulty: 0.56,
      seed: _courseSeed,
    ).generate(customId: 'relay_$_courseSeed');
  }

  Future<void> _playTurn({required int playerIndex}) async {
    final progress = context.read<PlayerProgress>();
    final replay = context.read<ReplayProgress>();
    final navigator = Navigator.of(context);
    context.read<AudioService?>()?.playUiPop();

    var worlds = progress.worlds;
    var levels = progress.levels;
    if (worlds.isEmpty) {
      worlds = await WorldCatalog.loadAll();
      levels = await LevelCatalog.loadAll();
      if (!mounted) {
        return;
      }
      progress.setWorldAndLevelData(worlds, levels);
    }

    final course = _buildRelayCourse();
    final playerName = playerIndex == 1
        ? (_p1Controller.text.trim().isEmpty
              ? 'Player 1'
              : _p1Controller.text.trim())
        : (_p2Controller.text.trim().isEmpty
              ? 'Player 2'
              : _p2Controller.text.trim());

    if (!mounted) {
      return;
    }

    final recordedScore = await navigator.push<LevelScore>(
      MaterialPageRoute<LevelScore>(
        builder: (routeCtx) => GameScreen(
          initialLevelId: course.id,
          initialLevelSpec: course,
          levelsOverride: levels,
          worldsOverride: worlds,
          relayPlayerLabel: playerName,
          onRelayTurnComplete: (score) {
            Navigator.of(routeCtx).pop(score);
          },
        ),
      ),
    );

    if (!mounted || recordedScore == null) {
      return;
    }

    setState(() {
      if (playerIndex == 1) {
        _p1Score = recordedScore;
        _p2Score = null;
        _phase = RelayPhase.handoffToP2;
      } else {
        _p2Score = recordedScore;
        _phase = RelayPhase.podium;
        replay.recordRelayCompleted(
          bestStarsByLevel: progress.bestStarsByLevel,
        );
      }
    });
  }

  void _rematch({required bool sameSeed}) {
    setState(() {
      if (!sameSeed) {
        _courseSeed = (_courseSeed + 7919) & 0xFFFFF;
      }
      _p1Score = null;
      _p2Score = null;
      _phase = RelayPhase.lobby;
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<PlayerSettings>();
    final progress = context.watch<PlayerProgress>();
    final strings = settings.strings;

    final p1Name = _p1Controller.text.trim().isEmpty
        ? 'Player 1'
        : _p1Controller.text.trim();
    final p2Name = _p2Controller.text.trim().isEmpty
        ? 'Player 2'
        : _p2Controller.text.trim();

    return Scaffold(
      key: const Key('relay_screen'),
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
                        key: const Key('relay_back_button'),
                        label: strings.t('back'),
                        icon: Icons.arrow_back_rounded,
                        variant: PressableButtonVariant.neutral,
                        compact: true,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          strings.t('relay_title'),
                          style: AppTypography.displayTitle,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.warmSand,
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          border: Border.all(color: AppColors.ink, width: 1.6),
                        ),
                        child: Text(
                          'Seed #$_courseSeed',
                          style: AppTypography.label.copyWith(
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Expanded(
                    child: switch (_phase) {
                      RelayPhase.lobby => _buildLobby(
                        strings: strings,
                        progress: progress,
                      ),
                      RelayPhase.handoffToP2 => _buildHandoff(
                        strings: strings,
                        p1Name: p1Name,
                        p2Name: p2Name,
                      ),
                      RelayPhase.podium => _buildPodium(
                        strings: strings,
                        p1Name: p1Name,
                        p2Name: p2Name,
                      ),
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLobby({
    required AppStrings strings,
    required PlayerProgress progress,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.cardWhite,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: AppColors.ink, width: 2.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                strings.t('relay_rules'),
                style: AppTypography.body.copyWith(fontSize: 13),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: const Key('relay_p1_name_field'),
                controller: _p1Controller,
                decoration: InputDecoration(
                  labelText: 'Player 1',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadii.chip),
                  ),
                  isDense: true,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: const Key('relay_p2_name_field'),
                controller: _p2Controller,
                decoration: InputDecoration(
                  labelText: 'Player 2',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadii.chip),
                  ),
                  isDense: true,
                ),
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
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        selected: _worldId == id,
                        label: Text(
                          world?.name ?? id,
                          style: AppTypography.label.copyWith(
                            fontSize: 11,
                            color: AppColors.ink,
                          ),
                        ),
                        selectedColor: AppColors.chaiGold,
                        backgroundColor: AppColors.warmSand,
                        side: const BorderSide(
                          color: AppColors.ink,
                          width: 1.5,
                        ),
                        onSelected: (_) => setState(() => _worldId = id),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
        const Spacer(),
        PressableButton(
          key: const Key('relay_start_p1_button'),
          label: strings.t('relay_start_p1'),
          icon: Icons.play_arrow_rounded,
          variant: PressableButtonVariant.primary,
          expand: true,
          onPressed: () => unawaited(_playTurn(playerIndex: 1)),
        ),
      ],
    );
  }

  Widget _buildHandoff({
    required AppStrings strings,
    required String p1Name,
    required String p2Name,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Spacer(),
        Container(
          key: const Key('relay_handoff_card'),
          padding: const EdgeInsets.all(AppSpacing.xl),
          decoration: BoxDecoration(
            color: AppColors.cardWhite,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: AppColors.ink, width: 3.0),
          ),
          child: Column(
            children: <Widget>[
              const Icon(
                Icons.swap_horiz_rounded,
                size: 52,
                color: AppColors.coastalTeal,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                strings.t('relay_handoff_title', <String, String>{
                  'player': p2Name,
                }),
                style: AppTypography.displayTitle,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '$p1Name locked in! Same Seed #$_courseSeed — fresh glass for $p2Name.',
                style: AppTypography.body,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        const Spacer(),
        PressableButton(
          key: const Key('relay_start_p2_button'),
          label: strings.t('relay_start_p2', <String, String>{'player': p2Name}),
          icon: Icons.play_arrow_rounded,
          variant: PressableButtonVariant.primary,
          expand: true,
          onPressed: () => unawaited(_playTurn(playerIndex: 2)),
        ),
      ],
    );
  }

  Widget _buildPodium({
    required AppStrings strings,
    required String p1Name,
    required String p2Name,
  }) {
    final s1 = _p1Score!;
    final s2 = _p2Score!;
    final p1Leads = s1.finalPercent > s2.finalPercent ||
        (s1.finalPercent == s2.finalPercent && s1.steadiness >= s2.steadiness);
    final caption = RelayPodiumCaptions.captionFor(
      p1Name: p1Name,
      p2Name: p2Name,
      p1: s1,
      p2: s2,
    );

    return Column(
      key: const Key('relay_podium_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.chaiGold.withValues(alpha: 0.25),
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: AppColors.ink, width: 2.2),
          ),
          child: Text(
            caption,
            key: const Key('relay_podium_caption'),
            style: AppTypography.cardTitle,
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: <Widget>[
            Expanded(
              child: _PodiumPlayerCard(
                key: const Key('relay_podium_p1'),
                name: p1Name,
                score: s1,
                isWinner: p1Leads,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _PodiumPlayerCard(
                key: const Key('relay_podium_p2'),
                name: p2Name,
                score: s2,
                isWinner: !p1Leads,
              ),
            ),
          ],
        ),
        const Spacer(),
        PressableButton(
          key: const Key('relay_rematch_button'),
          label: strings.t('relay_rematch'),
          icon: Icons.casino_rounded,
          variant: PressableButtonVariant.primary,
          expand: true,
          onPressed: () => _rematch(sameSeed: false),
        ),
        const SizedBox(height: AppSpacing.xs),
        PressableButton(
          key: const Key('relay_replay_same_button'),
          label: strings.t('relay_replay_same'),
          icon: Icons.replay_rounded,
          variant: PressableButtonVariant.secondary,
          expand: true,
          onPressed: () => _rematch(sameSeed: true),
        ),
      ],
    );
  }
}

class _PodiumPlayerCard extends StatelessWidget {
  const _PodiumPlayerCard({
    super.key,
    required this.name,
    required this.score,
    required this.isWinner,
  });

  final String name;
  final LevelScore score;
  final bool isWinner;

  @override
  Widget build(BuildContext context) {
    final pct = (score.finalPercent * 100).toStringAsFixed(0);
    final steady = (score.steadiness * 100).toStringAsFixed(0);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(
          color: isWinner ? AppColors.chaiGoldDark : AppColors.ink,
          width: isWinner ? 3.2 : 2.0,
        ),
      ),
      child: Column(
        children: <Widget>[
          CircleAvatar(
            radius: 18,
            backgroundColor: isWinner ? AppColors.chaiGold : AppColors.warmSand,
            child: Icon(
              isWinner ? Icons.emoji_events_rounded : Icons.looks_two_rounded,
              color: AppColors.ink,
              size: 22,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            name,
            style: AppTypography.cardTitle.copyWith(fontSize: 15),
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            isWinner ? '1st Place' : '2nd Place',
            style: AppTypography.label.copyWith(
              color: isWinner ? AppColors.coastalTealDark : AppColors.inkMuted,
            ),
          ),
          const Divider(height: 16),
          Text(
            '$pct%',
            style: AppTypography.displayTitle.copyWith(fontSize: 28),
          ),
          const Text('Remaining', style: AppTypography.label),
          const SizedBox(height: 6),
          Text('Steadiness: $steady%', style: AppTypography.body.copyWith(fontSize: 12.5)),
          Text('Tips: +${score.tips}¢', style: AppTypography.body.copyWith(fontSize: 12.5)),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              for (var s = 1; s <= 3; s++)
                Icon(
                  s <= score.stars
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                  color: s <= score.stars
                      ? AppColors.chaiGold
                      : AppColors.outlineMuted,
                  size: 18,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
