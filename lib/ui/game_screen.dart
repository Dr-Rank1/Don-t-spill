import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../data/level_spec.dart';
import '../data/world_spec.dart';
import '../render/customer_painter.dart';
import '../render/hazard_painter.dart';
import '../render/stage_painter.dart';
import '../sim/character_state.dart';
import '../game/level_generator.dart';
import '../game/level_runner.dart';
import '../game/player_settings.dart';
import '../game/scoring.dart';
import '../ui/theme.dart';

/// Playable campaign (Levels 1–12), Endless, and Daily challenge screen wired
/// to keyboard & tilt controls, hazard telegraphs, instant restarts, and scoring.
class GameScreen extends StatefulWidget {
  /// Creates the playable game screen.
  const GameScreen({
    super.key,
    this.levelsOverride,
    this.worldsOverride,
    this.runnerFactory,
  });

  final List<LevelSpec>? levelsOverride;
  final List<WorldSpec>? worldsOverride;
  final LevelRunner Function(LevelSpec level, WorldSpec world)? runnerFactory;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'PlayGameKeys');

  List<LevelSpec> _levels = const <LevelSpec>[];
  Map<String, WorldSpec> _worldsById = const <String, WorldSpec>{};
  int _selectedIndex = 0;
  int _winStreak = 0;
  bool _isLoading = true;
  String? _loadError;
  LevelRunner? _runner;

  @override
  void initState() {
    super.initState();
    unawaited(_loadGameData());
  }

  Future<void> _loadGameData() async {
    try {
      final worlds = widget.worldsOverride ?? await WorldCatalog.loadAll();
      final levels = widget.levelsOverride ?? await LevelCatalog.loadAll();
      if (!mounted) {
        return;
      }
      final worldMap = <String, WorldSpec>{
        for (final w in worlds) w.id: w,
      };
      setState(() {
        _worldsById = worldMap;
        _levels = levels;
        _isLoading = false;
      });
      _startLevelSpec(levels.first);
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loadError = e.toString();
        _isLoading = false;
      });
    }
  }

  void _startLevelSpec(LevelSpec spec) {
    final settings = context.read<PlayerSettings>();
    final world = _worldsById[spec.worldId] ?? _worldsById.values.first;
    final runner = _runner;

    if (runner == null) {
      final created =
          widget.runnerFactory?.call(spec, world) ??
          LevelRunner(
            level: spec,
            world: world,
            initialCalibration: settings.calibration,
            initialAssist: settings.assist,
            winStreak: _winStreak,
          );
      setState(() {
        _runner = created;
      });
      unawaited(created.start());
    } else {
      runner.loadLevel(spec, world, winStreak: _winStreak);
    }
  }

  void _selectCampaignLevel(int index) {
    if (index < 0 || index >= _levels.length) {
      return;
    }
    setState(() {
      _selectedIndex = index;
    });
    _startLevelSpec(_levels[index]);
  }

  void _startEndless() {
    final worldId = _levels.isEmpty ? 'mama_chai_stall' : _levels[_selectedIndex].worldId;
    final gen = LevelGenerator(
      world: worldId,
      difficulty: (0.25 + _winStreak * 0.12).clamp(0.25, 1.0),
      seed: DateTime.now().millisecondsSinceEpoch & 0xFFFF,
    );
    _startLevelSpec(gen.generate(waveIndex: _winStreak + 1));
  }

  void _startDaily() {
    final today = DateTime.now();
    final gen = LevelGenerator(
      world: 'matatu_ride',
      difficulty: 0.55,
      seed: LevelGenerator.dailySeedForDate(today),
    );
    _startLevelSpec(gen.generate(isDaily: true));
  }

  void _advanceNextLevel(LevelScore score) {
    if (score.isCleared) {
      _winStreak++;
    } else {
      _winStreak = 0;
    }
    if (_selectedIndex + 1 < _levels.length) {
      _selectCampaignLevel(_selectedIndex + 1);
    } else {
      _startEndless();
    }
  }

  @override
  void dispose() {
    _runner?.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<PlayerSettings>();
    final runner = _runner;
    if (runner != null) {
      runner.updatePlayerSettings(
        calibration: settings.calibration,
        assist: settings.assist,
      );
    }

    if (_isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError != null || runner == null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Text(
              'Failed to load levels: $_loadError',
              style: AppTypography.body,
            ),
          ),
        ),
      );
    }

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: runner.handleKeyEvent,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          if (!_focusNode.hasFocus) {
            _focusNode.requestFocus();
          }
        },
        child: Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: UiConfig.maxPortraitStageWidth,
                ),
                child: AnimatedBuilder(
                  animation: runner,
                  builder: (context, _) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xs + 2,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          _TopGameHeader(runner: runner),
                          const SizedBox(height: AppSpacing.xs),
                          _LevelSelectorStrip(
                            levels: _levels,
                            activeId: runner.level.id,
                            onSelect: _selectCampaignLevel,
                            onEndless: _startEndless,
                            onDaily: _startDaily,
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Expanded(
                            child: _PlayStageArea(
                              runner: runner,
                              onNextLevel: _advanceNextLevel,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          _BottomPlayHud(runner: runner),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopGameHeader extends StatelessWidget {
  const _TopGameHeader({required this.runner});

  final LevelRunner runner;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            PressableButton(
              label: 'Back',
              icon: Icons.arrow_back_rounded,
              variant: PressableButtonVariant.neutral,
              compact: true,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    runner.level.displayTitle,
                    key: const Key('game_level_title'),
                    style: AppTypography.cardTitle,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${runner.world.name} • ${runner.level.drink.name}',
                    style: AppTypography.label,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: AppSpacing.xs,
          runSpacing: 4,
          children: <Widget>[
            PressableButton(
              key: const Key('game_bot_button'),
              label: runner.isBotEnabled ? 'Bot' : 'Manual',
              variant: runner.isBotEnabled
                  ? PressableButtonVariant.secondary
                  : PressableButtonVariant.neutral,
              compact: true,
              onPressed: runner.toggleBotPlay,
            ),
            PressableButton(
              key: const Key('game_pause_button'),
              label: runner.isPaused ? 'Play' : 'Pause',
              variant: runner.isPaused
                  ? PressableButtonVariant.primary
                  : PressableButtonVariant.neutral,
              compact: true,
              onPressed: runner.togglePause,
            ),
            PressableButton(
              key: const Key('game_restart_button'),
              label: 'Retry',
              icon: Icons.refresh_rounded,
              variant: PressableButtonVariant.danger,
              compact: true,
              onPressed: runner.restart,
            ),
          ],
        ),
      ],
    );
  }
}

class _LevelSelectorStrip extends StatelessWidget {
  const _LevelSelectorStrip({
    required this.levels,
    required this.activeId,
    required this.onSelect,
    required this.onEndless,
    required this.onDaily,
  });

  final List<LevelSpec> levels;
  final String activeId;
  final ValueChanged<int> onSelect;
  final VoidCallback onEndless;
  final VoidCallback onDaily;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (var i = 0; i < levels.length; i++) ...<Widget>[
            PressableButton(
              key: Key('level_pill_${levels[i].id}'),
              label: '${i + 1}${levels[i].isBoss ? '★' : ''}',
              variant: activeId == levels[i].id
                  ? PressableButtonVariant.primary
                  : PressableButtonVariant.neutral,
              compact: true,
              onPressed: () => onSelect(i),
            ),
            const SizedBox(width: 4),
          ],
          PressableButton(
            key: const Key('level_endless_button'),
            label: 'Endless',
            variant: activeId.startsWith('endless_')
                ? PressableButtonVariant.secondary
                : PressableButtonVariant.neutral,
            compact: true,
            onPressed: onEndless,
          ),
          const SizedBox(width: 4),
          PressableButton(
            key: const Key('level_daily_button'),
            label: 'Daily',
            variant: activeId.startsWith('daily_')
                ? PressableButtonVariant.secondary
                : PressableButtonVariant.neutral,
            compact: true,
            onPressed: onDaily,
          ),
        ],
      ),
    );
  }
}

class _PlayStageArea extends StatelessWidget {
  const _PlayStageArea({
    required this.runner,
    required this.onNextLevel,
  });

  final LevelRunner runner;
  final ValueChanged<LevelScore> onNextLevel;

  @override
  Widget build(BuildContext context) {
    final world = runner.world;
    final foregroundPainter = StageForegroundPainter(
      walk: runner.walkState,
      trayAngleRad: runner.renderTrayAngleRad,
      expression: runner.waiterExpression,
      skin: WaiterOutfitSkin.classicChai,
      glassShape: runner.level.cup,
      liquidSpec: runner.level.drink,
      heights: runner.renderHeights,
      foam: runner.renderFoam,
      sloshEnergy: runner.sim.sloshEnergy,
      nearRimRatio: runner.sim.nearRimRatio,
      totalSpilled: runner.sim.totalSpilled,
      rimVolume: runner.sim.rimVolume,
      timeSeconds: runner.timeSeconds,
      qualityTier: runner.qualityTier,
      liquidPainter: runner.liquidPainter,
      shaderCache: runner.shaderCache,
      particles: runner.particles,
      customerArchetype: runner.level.customer,
      customerReaction: runner.customerReaction,
      characterScreenOffsetX: 0.0,
      customerDistancePx: runner.customerDistancePx,
    );

    final score = runner.finalScore;

    return Container(
      decoration: BoxDecoration(
        color: Color(world.palette.skyTopArgb),
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.ink, width: 3.0),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          StageViewport(
            world: world,
            cameraWorldX: runner.cameraState.worldX,
            cameraZoom: runner.cameraState.zoom,
            qualityTier: runner.qualityTier,
            ambientSystem: runner.ambientSystem,
            timeSeconds: runner.timeSeconds,
            foregroundPainter: foregroundPainter,
          ),
          CustomPaint(
            painter: HazardTelegraphPainter(
              telegraphs: runner.visibleTelegraphs,
              timeSeconds: runner.timeSeconds,
            ),
          ),
          // Top course progress & liquid remaining strip.
          Positioned(
            top: AppSpacing.xs + 2,
            left: AppSpacing.sm,
            right: AppSpacing.sm,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.cardWhite.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        border: Border.all(color: AppColors.ink, width: 1.8),
                      ),
                      child: Text(
                        '${(runner.sim.remainingFraction * 100).round()}% Left',
                        key: const Key('game_fill_pct'),
                        style: AppTypography.label.copyWith(color: AppColors.ink),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.tealMist.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        border: Border.all(color: AppColors.ink, width: 1.8),
                      ),
                      child: Text(
                        '${runner.distanceMeters.toStringAsFixed(0)}/${runner.level.lengthMeters.toStringAsFixed(0)} m',
                        key: const Key('game_distance_readout'),
                        style: AppTypography.label.copyWith(color: AppColors.ink),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  child: LinearProgressIndicator(
                    value: runner.courseProgress,
                    minHeight: 6.0,
                    backgroundColor: AppColors.cardWhite.withValues(alpha: 0.65),
                    color: AppColors.chaiGold,
                  ),
                ),
              ],
            ),
          ),

          if (runner.alignedRestStop != null)
            Positioned(
              left: AppSpacing.lg,
              right: AppSpacing.lg,
              bottom: AppSpacing.sm,
              child: PressableButton(
                key: const Key('game_rest_button'),
                label: 'Rest Table Aligned! Tap / Space (1s)',
                icon: Icons.table_restaurant_rounded,
                variant: PressableButtonVariant.secondary,
                onPressed: runner.activateRestStop,
              ),
            ),

          if (score != null)
            _ScoringResultOverlay(
              score: score,
              customer: runner.level.customer,
              hasCheckpoint: runner.hasCheckpoint,
              onRetryCheckpoint: runner.retryFromCheckpoint,
              onRestart: runner.restart,
              onNext: () => onNextLevel(score),
            ),
        ],
      ),
    );
  }
}

class _ScoringResultOverlay extends StatelessWidget {
  const _ScoringResultOverlay({
    required this.score,
    required this.customer,
    required this.hasCheckpoint,
    required this.onRetryCheckpoint,
    required this.onRestart,
    required this.onNext,
  });

  final LevelScore score;
  final CustomerArchetype customer;
  final bool hasCheckpoint;
  final VoidCallback onRetryCheckpoint;
  final VoidCallback onRestart;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final pct = (score.finalPercent * 100).round();
    final steadyPct = (score.steadiness * 100).round();

    return ColoredBox(
      color: AppColors.ink.withValues(alpha: 0.55),
      child: Center(
        child: Container(
          key: const Key('game_result_card'),
          margin: const EdgeInsets.all(AppSpacing.lg),
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.cardWhite,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: AppColors.ink, width: 3.0),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                score.didSpillFail
                    ? 'Pole! Glass Spilled!'
                    : customer.reactionLine(score.reaction),
                style: AppTypography.cardTitle,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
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
                      size: 32,
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Fill: $pct%  •  Steadiness: $steadyPct%  •  Tips: +${score.tips}',
                style: AppTypography.body,
                textAlign: TextAlign.center,
              ),
              if (score.isZeroSpill || score.sneakySipCount > 0) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  [
                    if (score.isZeroSpill) 'ZERO SPILL BONUS!',
                    if (score.sneakySipCount > 0)
                      'Sneaky Sips: ${score.sneakySipCount} (suspicious customer!)',
                  ].join('  •  '),
                  style: AppTypography.label.copyWith(
                    color: score.isZeroSpill
                        ? AppColors.coastalTeal
                        : AppColors.coralAlert,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: <Widget>[
                  if (hasCheckpoint && score.didSpillFail)
                    PressableButton(
                      key: const Key('game_checkpoint_button'),
                      label: 'Checkpoint',
                      variant: PressableButtonVariant.neutral,
                      compact: true,
                      onPressed: onRetryCheckpoint,
                    ),
                  PressableButton(
                    key: const Key('game_retry_button'),
                    label: 'Replay (<1s)',
                    variant: PressableButtonVariant.danger,
                    compact: true,
                    onPressed: onRestart,
                  ),
                  if (score.isCleared)
                    PressableButton(
                      key: const Key('game_next_button'),
                      label: 'Next Level',
                      variant: PressableButtonVariant.primary,
                      compact: true,
                      onPressed: onNext,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomPlayHud extends StatelessWidget {
  const _BottomPlayHud({required this.runner});

  final LevelRunner runner;

  @override
  Widget build(BuildContext context) {
    final trayDeg = (runner.renderTrayAngleRad * 180.0 / math.pi).toStringAsFixed(1);
    final gText = '${runner.activeGravityMultiplier.toStringAsFixed(2)}G';

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs + 2,
      ),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(AppRadii.chip),
        border: Border.all(color: AppColors.ink, width: 2.2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Pace ${runner.trayState.paceMultiplier.toStringAsFixed(2)}x • Tray $trayDeg° • $gText',
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.label,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Listener(
                onPointerDown: (_) => runner.setEmergencySipHeld(true),
                onPointerUp: (_) => runner.setEmergencySipHeld(false),
                onPointerCancel: (_) => runner.setEmergencySipHeld(false),
                child: PressableButton(
                  key: const Key('game_sip_button'),
                  label: 'Hold Sip',
                  variant: PressableButtonVariant.secondary,
                  compact: true,
                  onPressed: () {},
                ),
              ),
            ],
          ),
          if (runner.isDebugSource && !runner.isBotEnabled) ...<Widget>[
            Row(
              children: <Widget>[
                const Text('ROLL', style: AppTypography.label),
                Expanded(
                  child: Slider(
                    key: const Key('game_roll_slider'),
                    value: runner.tiltSource.currentSample.rollRad.clamp(
                      -TiltConfig.maxDebugRollRad,
                      TiltConfig.maxDebugRollRad,
                    ),
                    min: -TiltConfig.maxDebugRollRad,
                    max: TiltConfig.maxDebugRollRad,
                    onChanged: runner.setDebugRoll,
                  ),
                ),
                Text(
                  'A/D Roll • W/S Pace',
                  style: AppTypography.label.copyWith(fontSize: 10),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
