import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_service.dart';
import '../audio/haptics_service.dart';
import '../core/config.dart';
import '../data/game_catalog.dart';
import '../data/level_spec.dart';
import '../data/world_spec.dart';
import '../game/level_generator.dart';
import '../game/level_runner.dart';
import '../game/player_progress.dart';
import '../game/player_settings.dart';
import '../game/scoring.dart';
import '../render/customer_painter.dart';
import '../render/hazard_painter.dart';
import '../render/juice_overlay_painter.dart';
import '../render/stage_painter.dart';
import '../sim/character_state.dart';
import '../sim/perk_spec.dart';
import '../sim/tray_spec.dart';
import '../ui/theme.dart';

/// Playable campaign (Levels 1–18 across Worlds 1–3), Endless, and Daily challenge
/// screen featuring the Pre-Level Order/Loadout & Shop card, Special Orders (+20% tips),
/// one-use Perks, Audio/Haptics feedback, Juice (hit-stop, 0.3x final drop slow-mo,
/// trauma shake, red vignette, floating captions, confetti, 1.5s ghost trail),
/// and springy scoring animations.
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
  bool _showLoadoutCard = false;
  String? _loadError;
  LevelRunner? _runner;
  String? _lastCreditedRunKey;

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
    final progress = context.read<PlayerProgress?>();
    final audio = context.read<AudioService?>();
    final haptics = context.read<HapticsService?>();

    final world = _worldsById[spec.worldId] ?? _worldsById.values.first;
    final runner = _runner;

    final drinkOverride =
        (spec.allowDrinkChoice && progress?.selectedDrinkOverrideId != null)
        ? progress!.catalog.drinkById(progress.selectedDrinkOverrideId!)
        : null;
    final cupOverride = progress?.selectedCupOverride;
    final tray = progress?.selectedTray ?? TraySpec.standard;
    final perk = progress?.selectedPerk ?? PerkType.none;

    _lastCreditedRunKey = null;

    if (runner == null) {
      final created =
          widget.runnerFactory?.call(spec, world) ??
          LevelRunner(
            level: spec,
            world: world,
            initialCalibration: settings.calibration,
            initialAssist: settings.assist,
            drinkOverride: drinkOverride,
            cupOverride: cupOverride,
            tray: tray,
            perk: perk,
            audioService: audio,
            hapticsService: haptics,
            winStreak: _winStreak,
          );
      setState(() {
        _runner = created;
      });
      unawaited(created.start());
    } else {
      runner.loadLevel(
        spec,
        world,
        drinkOverride: drinkOverride,
        cupOverride: cupOverride,
        tray: tray,
        perk: perk,
        winStreak: _winStreak,
      );
    }
  }

  void _applyLoadoutFromProgress() {
    final runner = _runner;
    final progress = context.read<PlayerProgress?>();
    if (runner == null || progress == null) {
      setState(() {
        _showLoadoutCard = false;
      });
      return;
    }
    final drinkOverride =
        (runner.level.allowDrinkChoice &&
            progress.selectedDrinkOverrideId != null)
        ? progress.catalog.drinkById(progress.selectedDrinkOverrideId!)
        : null;
    runner.configureLoadout(
      drinkOverride: drinkOverride,
      cupOverride: progress.selectedCupOverride,
      tray: progress.selectedTray,
      perk: progress.selectedPerk,
    );
    _lastCreditedRunKey = null;
    context.read<AudioService?>()?.playUiWhoosh();
    setState(() {
      _showLoadoutCard = false;
    });
  }

  void _selectCampaignLevel(int index) {
    if (index < 0 || index >= _levels.length) {
      return;
    }
    context.read<AudioService?>()?.playUiPop();
    setState(() {
      _selectedIndex = index;
      _showLoadoutCard = false;
    });
    _startLevelSpec(_levels[index]);
  }

  void _startEndless() {
    context.read<AudioService?>()?.playUiPop();
    final worldId = _levels.isEmpty
        ? 'mama_chai_stall'
        : _levels[_selectedIndex].worldId;
    final gen = LevelGenerator(
      world: worldId,
      difficulty: (0.25 + _winStreak * 0.12).clamp(0.25, 1.0),
      seed: DateTime.now().millisecondsSinceEpoch & 0xFFFF,
    );
    _startLevelSpec(gen.generate(waveIndex: _winStreak + 1));
  }

  void _startDaily() {
    context.read<AudioService?>()?.playUiPop();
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

  void _creditScoreIfNeeded(LevelScore? score) {
    if (score == null) {
      return;
    }
    final progress = context.read<PlayerProgress?>();
    if (progress == null) {
      return;
    }
    final runKey = '${score.levelId}_${score.elapsedSeconds.toStringAsFixed(3)}';
    if (_lastCreditedRunKey == runKey) {
      return;
    }
    _lastCreditedRunKey = runKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        progress.recordRunResult(score);
      }
    });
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
    final progress = context.watch<PlayerProgress?>();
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
                    _creditScoreIfNeeded(runner.finalScore);
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xs + 2,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          _TopGameHeader(
                            runner: runner,
                            progress: progress,
                            showLoadoutCard: _showLoadoutCard,
                            onToggleLoadout: () {
                              context.read<AudioService?>()?.playUiPop();
                              setState(() {
                                _showLoadoutCard = !_showLoadoutCard;
                              });
                            },
                          ),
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
                            child: Stack(
                              fit: StackFit.expand,
                              children: <Widget>[
                                _PlayStageArea(
                                  runner: runner,
                                  onNextLevel: _advanceNextLevel,
                                ),
                                if (_showLoadoutCard && progress != null)
                                  _PreLevelLoadoutCard(
                                    level: runner.level,
                                    progress: progress,
                                    onClose: () => setState(() {
                                      _showLoadoutCard = false;
                                    }),
                                    onApplyStart: _applyLoadoutFromProgress,
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          _BottomPlayHud(
                            runner: runner,
                            leftHandMirror: settings.assist.leftHandMirror,
                          ),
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
  const _TopGameHeader({
    required this.runner,
    required this.progress,
    required this.showLoadoutCard,
    required this.onToggleLoadout,
  });

  final LevelRunner runner;
  final PlayerProgress? progress;
  final bool showLoadoutCard;
  final VoidCallback onToggleLoadout;

  @override
  Widget build(BuildContext context) {
    final specialId = runner.level.specialOrderDrinkId;
    final specialLabel = specialId != null
        ? ' • ★ ${runner.specialOrderMatched ? '+20%' : 'Order: ${runner.level.specialOrderDrink!.name}'}'
        : '';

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
                    '${runner.world.name} • ${runner.activeDrink.name} • ${runner.activeCupSpec.name}$specialLabel',
                    style: AppTypography.label,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (progress != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.warmSand,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  border: Border.all(color: AppColors.ink, width: 1.8),
                ),
                child: Text(
                  '${progress!.tipsBalance}¢ • ${progress!.totalStars}★',
                  key: const Key('game_wallet_badge'),
                  style: AppTypography.label.copyWith(fontSize: 11),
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
              key: const Key('game_loadout_button'),
              label: showLoadoutCard ? 'Hide Gear' : 'Order & Gear',
              icon: Icons.local_cafe_rounded,
              variant: showLoadoutCard
                  ? PressableButtonVariant.primary
                  : PressableButtonVariant.secondary,
              compact: true,
              onPressed: onToggleLoadout,
            ),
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
      glassShape: runner.activeCup,
      liquidSpec: runner.activeDrink,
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
      tray: runner.activeTray,
      iceSim: runner.sim.iceSim,
      cherryAttached: runner.sim.cherryAttached,
      cherryXNorm: runner.sim.cherryXNorm,
      cherryYFrac: runner.sim.cherryYFrac,
      cherryAngleRad: runner.sim.cherryAngleRad,
      trailSamples: runner.juice.trailSamples,
      trailNowSeconds: runner.juice.timeSeconds,
      customerArchetype: runner.level.customer,
      customerReaction: runner.customerReaction,
      characterScreenOffsetX: 0.0,
      customerDistancePx: runner.customerDistancePx,
    );

    final score = runner.finalScore;
    final juice = runner.juice;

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
          Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..translateByDouble(juice.shakeOffsetX, juice.shakeOffsetY, 0.0, 1.0)
              ..rotateZ(juice.shakeAngleRad),
            child: StageViewport(
              world: world,
              cameraWorldX: runner.cameraState.worldX,
              cameraZoom: runner.effectiveCameraZoom,
              qualityTier: runner.qualityTier,
              ambientSystem: runner.ambientSystem,
              timeSeconds: runner.timeSeconds,
              foregroundPainter: foregroundPainter,
            ),
          ),
          CustomPaint(
            painter: HazardTelegraphPainter(
              telegraphs: runner.visibleTelegraphs,
              timeSeconds: runner.timeSeconds,
            ),
          ),
          IgnorePointer(
            child: CustomPaint(
              painter: JuiceOverlayPainter(
                vignetteAlpha: juice.vignetteAlpha,
                captions: juice.captions,
              ),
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
                        '${(runner.sim.effectiveRemainingFraction * 100).round()}% Left'
                        '${runner.activeDrink.hasCherry && !runner.sim.cherryAttached ? ' (No Cherry!)' : ''}',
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

class _PreLevelLoadoutCard extends StatelessWidget {
  const _PreLevelLoadoutCard({
    required this.level,
    required this.progress,
    required this.onClose,
    required this.onApplyStart,
  });

  final LevelSpec level;
  final PlayerProgress progress;
  final VoidCallback onClose;
  final VoidCallback onApplyStart;

  @override
  Widget build(BuildContext context) {
    final special = level.specialOrderDrink;
    return ColoredBox(
      color: AppColors.ink.withValues(alpha: 0.65),
      child: Center(
        child: Container(
          key: const Key('prelevel_loadout_card'),
          margin: const EdgeInsets.all(AppSpacing.md),
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.cardWhite,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: AppColors.ink, width: 3.0),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Expanded(
                      child: Text(
                        'Order & Loadout',
                        style: AppTypography.cardTitle,
                      ),
                    ),
                    PressableButton(
                      key: const Key('prelevel_dev_unlock_button'),
                      label: progress.devUnlockAll ? 'Dev: All ON' : 'Dev Unlock All',
                      variant: progress.devUnlockAll
                          ? PressableButtonVariant.primary
                          : PressableButtonVariant.neutral,
                      compact: true,
                      onPressed: () => progress.devUnlockAll = !progress.devUnlockAll,
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: onClose,
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                if (special != null) ...<Widget>[
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.xs + 2),
                    decoration: BoxDecoration(
                      color: AppColors.warmSand,
                      borderRadius: BorderRadius.circular(AppRadii.chip),
                      border: Border.all(color: AppColors.ink, width: 1.6),
                    ),
                    child: Text(
                      'Special Order: Customer requests ${special.name} for +20% tips!',
                      style: AppTypography.label.copyWith(color: AppColors.ink),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                ],
                Text(
                  level.allowDrinkChoice
                      ? 'DRINK (Unlocked: ${progress.unlockedDrinks.length}/${progress.catalog.drinks.length})'
                      : 'DRINK (Locked to ${level.drink.name})',
                  style: AppTypography.label,
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: <Widget>[
                    for (final d in progress.catalog.drinks)
                      _ShopChoiceChip(
                        key: Key('loadout_drink_${d.id}'),
                        label: d.name,
                        selected:
                            (progress.selectedDrinkOverrideId ?? level.drink.id) ==
                            d.id,
                        unlocked:
                            level.allowDrinkChoice &&
                            progress.isUnlocked(ShopCategory.drink, d.id),
                        shopItem: progress.catalog.shopItemFor(
                          ShopCategory.drink,
                          d.id,
                        ),
                        progress: progress,
                        onSelect: () => progress.selectDrinkOverride(d.id),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                const Text('CUP', style: AppTypography.label),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: <Widget>[
                    for (final c in progress.catalog.cups)
                      _ShopChoiceChip(
                        key: Key('loadout_cup_${c.id}'),
                        label: c.name,
                        selected: (progress.selectedCupOverride ?? level.cup) == c.shape,
                        unlocked: progress.isUnlocked(ShopCategory.cup, c.id),
                        shopItem: progress.catalog.shopItemFor(
                          ShopCategory.cup,
                          c.id,
                        ),
                        progress: progress,
                        onSelect: () => progress.selectCupOverride(c.shape),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                const Text('TRAY', style: AppTypography.label),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: <Widget>[
                    for (final t in progress.catalog.trays)
                      _ShopChoiceChip(
                        key: Key('loadout_tray_${t.id}'),
                        label: t.name.replaceFirst(' Tray', ''),
                        selected: progress.selectedTray.id == t.id,
                        unlocked: progress.isUnlocked(ShopCategory.tray, t.id),
                        shopItem: progress.catalog.shopItemFor(
                          ShopCategory.tray,
                          t.id,
                        ),
                        progress: progress,
                        onSelect: () => progress.selectTray(t.id),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                const Text('ONE-USE PERK', style: AppTypography.label),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: <Widget>[
                    for (final p in PerkSpec.all)
                      _ShopChoiceChip(
                        key: Key('loadout_perk_${p.id}'),
                        label: p.name,
                        selected: progress.selectedPerk == p.type,
                        unlocked:
                            p.type == PerkType.none ||
                            progress.isUnlocked(ShopCategory.perk, p.id),
                        shopItem: p.type == PerkType.none
                            ? null
                            : progress.catalog.shopItemFor(
                                ShopCategory.perk,
                                p.id,
                              ),
                        progress: progress,
                        onSelect: () => progress.selectPerk(p.type),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                PressableButton(
                  key: const Key('prelevel_start_button'),
                  label: 'Twende! Apply & Start',
                  icon: Icons.play_arrow_rounded,
                  variant: PressableButtonVariant.primary,
                  onPressed: onApplyStart,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShopChoiceChip extends StatelessWidget {
  const _ShopChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.unlocked,
    required this.shopItem,
    required this.progress,
    required this.onSelect,
  });

  final String label;
  final bool selected;
  final bool unlocked;
  final ShopItemSpec? shopItem;
  final PlayerProgress progress;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final canBuy = !unlocked && shopItem != null && progress.canPurchase(shopItem!);
    final display = unlocked
        ? label
        : (shopItem == null
              ? '$label (Locked)'
              : '$label (${shopItem!.costTips}¢/${shopItem!.requiredStars}★)');
    return PressableButton(
      label: display,
      variant: selected
          ? PressableButtonVariant.primary
          : (canBuy
                ? PressableButtonVariant.secondary
                : PressableButtonVariant.neutral),
      compact: true,
      onPressed: unlocked
          ? onSelect
          : (canBuy
                ? () {
                    progress.purchase(shopItem!);
                    onSelect();
                  }
                : null),
    );
  }
}

class _ScoringResultOverlay extends StatefulWidget {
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
  State<_ScoringResultOverlay> createState() => _ScoringResultOverlayState();
}

class _ScoringResultOverlayState extends State<_ScoringResultOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2100),
    )..forward();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final score = widget.score;
    final pct = (score.finalPercent * 100).round();
    final steadyPct = (score.steadiness * 100).round();

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(
          color: AppColors.ink.withValues(alpha: 0.55),
          child: Center(
            child: AnimatedBuilder(
              animation: _anim,
              builder: (context, _) {
                final t = _anim.value;
                final tipT = Curves.easeOutCubic.transform((t / 0.48).clamp(0.0, 1.0));
                final shownTips = (score.tips * tipT).round();

                return Container(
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
                            : widget.customer.reactionLine(score.reaction),
                        style: AppTypography.cardTitle,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          for (var s = 1; s <= 3; s++) ...<Widget>[
                            Builder(
                              builder: (context) {
                                final earned = s <= score.stars;
                                final delay = (s - 1) * 0.14;
                                final rawS = ((t - delay) / 0.30).clamp(0.0, 1.0);
                                final scale = earned
                                    ? Curves.elasticOut.transform(rawS).clamp(0.0, 1.35)
                                    : 1.0;
                                return Transform.scale(
                                  scale: scale,
                                  child: Icon(
                                    earned
                                        ? Icons.star_rounded
                                        : Icons.star_border_rounded,
                                    color: earned
                                        ? AppColors.chaiGold
                                        : AppColors.outlineMuted,
                                    size: 36,
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Fill: $pct%  •  Steadiness: $steadyPct%  •  Tips: +$shownTips',
                        style: AppTypography.body,
                        textAlign: TextAlign.center,
                      ),
                      if (score.isZeroSpill ||
                          score.specialOrderMatched ||
                          score.droppedCherry ||
                          score.coasterAbsorbedFraction > 0.0 ||
                          score.sneakySipCount > 0) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (score.specialOrderMatched) 'SPECIAL ORDER +20%!',
                            if (score.isZeroSpill) 'ZERO SPILL BONUS!',
                            if (score.coasterAbsorbedFraction > 0.0)
                              'COASTER SAVED ${(score.coasterAbsorbedFraction * 100).toStringAsFixed(1)}%!',
                            if (score.droppedCherry) 'Cherry Lost (-8%)',
                            if (score.sneakySipCount > 0)
                              'Sneaky Sips: ${score.sneakySipCount}',
                          ].join('  •  '),
                          style: AppTypography.label.copyWith(
                            color: (score.droppedCherry || score.sneakySipCount > 0)
                                ? AppColors.coralAlert
                                : AppColors.coastalTeal,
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
                          if (widget.hasCheckpoint && score.didSpillFail)
                            PressableButton(
                              key: const Key('game_checkpoint_button'),
                              label: 'Checkpoint',
                              variant: PressableButtonVariant.neutral,
                              compact: true,
                              onPressed: widget.onRetryCheckpoint,
                            ),
                          PressableButton(
                            key: const Key('game_retry_button'),
                            label: 'Replay (<1s)',
                            variant: PressableButtonVariant.danger,
                            compact: true,
                            onPressed: widget.onRestart,
                          ),
                          if (score.isCleared)
                            PressableButton(
                              key: const Key('game_next_button'),
                              label: 'Next Level',
                              variant: PressableButtonVariant.primary,
                              compact: true,
                              onPressed: widget.onNext,
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        if (!score.didSpillFail && score.stars == 3)
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _anim,
              builder: (context, _) => CustomPaint(
                key: const Key('game_confetti_burst'),
                painter: ConfettiBurstPainter(progress: _anim.value),
              ),
            ),
          ),
      ],
    );
  }
}

class _BottomPlayHud extends StatelessWidget {
  const _BottomPlayHud({
    required this.runner,
    required this.leftHandMirror,
  });

  final LevelRunner runner;
  final bool leftHandMirror;

  @override
  Widget build(BuildContext context) {
    final trayDeg =
        (runner.renderTrayAngleRad * 180.0 / math.pi).toStringAsFixed(1);
    final gText = '${runner.activeGravityMultiplier.toStringAsFixed(2)}G';

    final sipButton = Listener(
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
    );

    final perkSpec = PerkSpec.forType(runner.equippedPerk);
    final perkButton = runner.equippedPerk != PerkType.none
        ? PressableButton(
            key: const Key('game_perk_button'),
            label: runner.equippedPerk == PerkType.coaster
                ? (runner.isPerkUsed ? 'Coaster Used' : 'Coaster Armed')
                : (runner.isPerkUsed
                      ? (runner.isPerkEffectActive
                            ? '${perkSpec.name} ${runner.perkEffectRemainingSeconds.toStringAsFixed(1)}s'
                            : '${perkSpec.name} Used')
                      : 'Use ${perkSpec.name}'),
            variant: runner.isPerkEffectActive
                ? PressableButtonVariant.primary
                : PressableButtonVariant.neutral,
            compact: true,
            onPressed: runner.canActivatePerk ? runner.activatePerk : null,
          )
        : null;

    final telemetryText = Expanded(
      child: Text(
        'Pace ${runner.trayState.paceMultiplier.toStringAsFixed(2)}x • Tray $trayDeg° • $gText',
        overflow: TextOverflow.ellipsis,
        style: AppTypography.label,
      ),
    );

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
            children: leftHandMirror
                ? <Widget>[
                    sipButton,
                    if (perkButton != null) ...<Widget>[
                      const SizedBox(width: 4),
                      perkButton,
                    ],
                    const SizedBox(width: AppSpacing.xs),
                    telemetryText,
                  ]
                : <Widget>[
                    telemetryText,
                    if (perkButton != null) ...<Widget>[
                      const SizedBox(width: 4),
                      perkButton,
                    ],
                    const SizedBox(width: AppSpacing.xs),
                    sipButton,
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
                PressableButton(
                  label: 'Level 0°',
                  variant: PressableButtonVariant.neutral,
                  compact: true,
                  onPressed: runner.resetTilt,
                ),
              ],
            ),
            const Text(
              'Keys: A/D or Left/Right = Tilt • W/S = Pace • Space = Rest/Retry • P = Perk',
              style: AppTypography.telemetrySub,
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}
