import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../audio/audio_service.dart';
import '../audio/haptics_service.dart';
import '../core/config.dart';
import '../core/frame_governor.dart';
import '../core/local_stats.dart';
import '../core/save_service.dart';
import '../core/tilt_source.dart';
import '../data/level_spec.dart';
import '../data/world_spec.dart';
import '../game/achievements.dart';
import '../game/level_generator.dart';
import '../game/level_runner.dart';
import '../game/player_progress.dart';
import '../game/player_settings.dart';
import '../game/replay_progress.dart';
import '../game/scoring.dart';
import '../monetization/ad_service.dart';
import '../render/customer_painter.dart';
import '../render/hazard_painter.dart';
import '../render/hud_painters.dart';
import '../render/juice_overlay_painter.dart';
import '../render/liquid_painter.dart';
import '../render/stage_painter.dart';
import '../sim/character_state.dart';
import '../sim/perk_spec.dart';
import '../sim/tray_spec.dart';
import 'pre_level_card.dart';
import 'strings.dart';
import 'theme.dart';
import 'world_map_screen.dart';

/// Playable campaign (Levels 1–18), Endless, and Daily challenge screen with
/// zero loading spinners, `< 1 s` restarts, left liquid vial, bottom-40%
/// one-handed controls (Steady-o-meter spirit level, Pace, Sip, Pause, Perk),
/// interactive Levels 1–3 tutorial coach marks, Pre-Level card, and Result screen.
class GameScreen extends StatefulWidget {
  /// Creates the playable game screen.
  const GameScreen({
    super.key,
    this.initialLevelId,
    this.initialLevelSpec,
    this.levelsOverride,
    this.worldsOverride,
    this.runnerFactory,
    this.tiltSourceFactory,
    this.isMarathonMode = false,
    this.marathonSeed = 2026,
    this.isDailyMode = false,
    this.relayPlayerLabel,
    this.onMarathonFinished,
    this.onDailyFinished,
    this.onRelayTurnComplete,
  });

  /// Optional campaign level ID to start immediately (e.g. `'w1_l01'`).
  final String? initialLevelId;

  /// Optional prebuilt [LevelSpec] (e.g. Daily challenge or Endless world shift).
  final LevelSpec? initialLevelSpec;

  final List<LevelSpec>? levelsOverride;
  final List<WorldSpec>? worldsOverride;
  final LevelRunner Function(LevelSpec level, WorldSpec world)? runnerFactory;
  final TiltSource Function()? tiltSourceFactory;

  /// Enables unbounded Endless Marathon mechanics (checkpoints every 200 m, no sips).
  final bool isMarathonMode;

  /// Deterministic chunk seed when [isMarathonMode] is active.
  final int marathonSeed;

  /// Marks this shift as an official/practice Daily Delivery run.
  final bool isDailyMode;

  /// Player banner when inside a 2-player Pass-and-Play Relay turn.
  final String? relayPlayerLabel;

  /// Callback fired once when a Marathon run finishes or banks cleanly.
  final void Function(
    double distanceMeters,
    double remainingFraction,
    String drinkId,
    String cupId,
  )?
  onMarathonFinished;

  /// Callback fired once when a Daily Delivery run finishes cleanly.
  final void Function(
    LevelScore score, {
    required int spillMarks,
    required String drinkId,
    required String cupId,
    required bool survivedMonkeyAt100,
  })?
  onDailyFinished;

  /// Callback fired when the current Relay player locks in their score.
  final ValueChanged<LevelScore>? onRelayTurnComplete;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  final FocusNode _focusNode = FocusNode(debugLabel: 'PlayGameKeys');

  List<LevelSpec> _levels = const <LevelSpec>[];
  Map<String, WorldSpec> _worldsById = const <String, WorldSpec>{};
  int _selectedIndex = 0;
  int _winStreak = 0;
  bool _showLoadoutCard = false;
  bool _coachDismissedForRun = false;
  String? _loadError;
  LevelRunner? _runner;
  String? _lastCreditedRunKey;
  bool _timingsRegistered = false;

  void _onFrameTimings(List<FrameTiming> timings) {
    final runner = _runner;
    if (runner == null || !runner.isTrayOfThree) {
      return;
    }
    for (final timing in timings) {
      final workMs =
          (timing.buildDuration + timing.rasterDuration).inMicroseconds /
          1000.0;
      runner.recordFrameWorkDurationMs(workMs);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initDataSyncOrAsync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // Auto-pause mid-level so backgrounding/calls never cause unfair spills
      // and app resumes paused cleanly.
      _runner?.pause();
    }
  }

  void _initDataSyncOrAsync() {
    final progress = context.read<PlayerProgress?>();
    final cachedWorlds = widget.worldsOverride ?? progress?.worlds ?? const <WorldSpec>[];
    final cachedLevels = widget.levelsOverride ?? progress?.levels ?? const <LevelSpec>[];

    if (cachedWorlds.isNotEmpty && cachedLevels.isNotEmpty) {
      _applyLoadedData(cachedWorlds, cachedLevels);
      return;
    }
    unawaited(_loadGameDataAsync(progress));
  }

  Future<void> _loadGameDataAsync(PlayerProgress? progress) async {
    try {
      final worlds = widget.worldsOverride ?? await WorldCatalog.loadAll();
      final levels = widget.levelsOverride ?? await LevelCatalog.loadAll();
      if (!mounted) {
        return;
      }
      progress?.setWorldAndLevelData(worlds, levels);
      _applyLoadedData(worlds, levels);
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loadError = e.toString();
      });
    }
  }

  void _applyLoadedData(List<WorldSpec> worlds, List<LevelSpec> levels) {
    final worldMap = <String, WorldSpec>{
      for (final w in worlds) w.id: w,
    };
    var initialIdx = 0;
    if (widget.initialLevelId != null) {
      final found = levels.indexWhere((l) => l.id == widget.initialLevelId);
      if (found >= 0) {
        initialIdx = found;
      }
    }
    setState(() {
      _worldsById = worldMap;
      _levels = levels;
      _selectedIndex = initialIdx;
    });
    final startSpec = widget.initialLevelSpec ?? levels[initialIdx];
    _startLevelSpec(startSpec);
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
    _coachDismissedForRun = false;

    if (runner == null) {
      TiltSource Function()? resolvedTiltFactory = widget.tiltSourceFactory;
      if (resolvedTiltFactory == null) {
        try {
          resolvedTiltFactory = context.read<TiltSource Function()?>();
        } catch (_) {
          resolvedTiltFactory = null;
        }
      }
      final created =
          widget.runnerFactory?.call(spec, world) ??
          LevelRunner(
            level: spec,
            world: world,
            tiltSource: resolvedTiltFactory?.call(),
            initialQualityTier:
                context.read<FrameGovernor?>()?.activeTier ?? settings.qualityTier,
            initialCalibration: settings.calibration,
            initialAssist: settings.assist,
            drinkOverride: drinkOverride,
            cupOverride: cupOverride,
            tray: tray,
            perk: perk,
            audioService: audio,
            hapticsService: haptics,
            winStreak: _winStreak,
            isMarathon: widget.isMarathonMode,
            marathonSeed: widget.marathonSeed,
            analytics: context.read<LocalStats?>(),
            shaderCache: context.read<LiquidShaderCache?>(),
            frameGovernor: context.read<FrameGovernor?>(),
          );
      if (!_timingsRegistered) {
        SchedulerBinding.instance.addTimingsCallback(_onFrameTimings);
        _timingsRegistered = true;
      }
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
    _coachDismissedForRun = false;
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

  void _openWorldMap() {
    context.read<AudioService?>()?.playUiPop();
    Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(
        builder: (_) => WorldMapScreen(
          worldsOverride: _worldsById.values.toList(growable: false),
          levelsOverride: _levels,
        ),
      ),
    );
  }

  void _creditScoreIfNeeded(LevelScore? score) {
    if (score == null) {
      return;
    }
    final runner = _runner;
    if (runner == null) {
      return;
    }
    final progress = context.read<PlayerProgress?>();
    final replay = context.read<ReplayProgress?>();
    final saveService = context.read<SaveService?>();
    final adService = context.read<AdService?>();
    final runKey = '${score.levelId}_${score.elapsedSeconds.toStringAsFixed(3)}';
    if (_lastCreditedRunKey == runKey) {
      return;
    }
    _lastCreditedRunKey = runKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (widget.onDailyFinished != null) {
        widget.onDailyFinished!(
          score,
          spillMarks: runner.spillMarkCount,
          drinkId: runner.activeDrink.id,
          cupId: runner.activeCupSpec.id,
          survivedMonkeyAt100: runner.survivedMonkeyAmbushAt100,
        );
      } else if (widget.onMarathonFinished != null) {
        widget.onMarathonFinished!(
          runner.distanceMeters,
          runner.effectiveRemainingFraction,
          runner.activeDrink.id,
          runner.activeCupSpec.id,
        );
      } else {
        progress?.recordRunResult(score);
        replay?.recordCampaignRun(
          run: AchievementRunContext(
            score: score,
            drinkId: runner.activeDrink.id,
            cupId: runner.activeCupSpec.id,
            cupCount: runner.activeCupCount,
            minCupRemainingFraction: runner.minCupRemainingFraction,
            survivedMonkeyAmbushAt100: runner.survivedMonkeyAmbushAt100,
          ),
          bestStarsByLevel: progress?.bestStarsByLevel ?? const <String, int>{},
        );
      }

      // Autosave immediately on level completion/end.
      unawaited(saveService?.autosaveImmediate());

      // Evaluate natural-break interstitial policy strictly (never on fail/Daily/1-5/<3min).
      unawaited(
        adService?.maybeShowInterstitialAfterCompletion(
          levelId: runner.level.id,
          isCompleted: score.isCleared,
          isDailyShare: widget.isDailyMode,
          runDurationSeconds: score.elapsedSeconds,
        ),
      );

      final toast = replay?.consumeNextUnlockedToast();
      if (toast != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            key: const Key('achievement_unlock_toast'),
            content: Text('Badge Unlocked: ${toast.title}!'),
            backgroundColor: AppColors.coastalTealDark,
            duration: const Duration(milliseconds: 2200),
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_timingsRegistered) {
      SchedulerBinding.instance.removeTimingsCallback(_onFrameTimings);
      _timingsRegistered = false;
    }
    _runner?.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<PlayerSettings>();
    final governor = context.watch<FrameGovernor?>();
    final progress = context.watch<PlayerProgress?>();
    final strings = settings.strings;
    final runner = _runner;
    if (runner != null) {
      runner.updatePlayerSettings(
        calibration: settings.calibration,
        assist: settings.assist,
        qualityTier: governor?.activeTier ?? settings.qualityTier,
      );
    }

    if (_loadError != null) {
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

    // Never display loading spinners: render sunlit cream backdrop until microtask finishes.
    if (runner == null) {
      return const Scaffold(body: SizedBox.shrink());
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
          key: const Key('game_screen'),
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
                    final showCoachMark =
                        !_coachDismissedForRun &&
                        !settings.tutorialSkipped &&
                        runner.finalScore == null &&
                        (runner.level.id == 'w1_l01' ||
                            runner.level.id == 'w1_l02' ||
                            runner.level.id == 'w1_l03');

                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: AppSpacing.xs,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          RepaintBoundary(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                _TopGameHeader(
                                  runner: runner,
                                  progress: progress,
                                  strings: strings,
                                  relayPlayerLabel: widget.relayPlayerLabel,
                                  onBack: () => Navigator.of(context).maybePop(),
                                ),
                                const SizedBox(height: 2),
                                _LevelSelectorStrip(
                                  levels: _levels,
                                  activeId: runner.level.id,
                                  onSelect: _selectCampaignLevel,
                                  onEndless: _startEndless,
                                  onDaily: _startDaily,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          // Upper ~58-60%: Scenic stage + Left Vertical Vial + Coach Marks.
                          Expanded(
                            flex: 60,
                            child: Stack(
                              fit: StackFit.expand,
                              children: <Widget>[
                                _PlayStageArea(
                                  runner: runner,
                                  strings: strings,
                                  showCoachMark: showCoachMark,
                                  onDismissCoach: () {
                                    setState(() {
                                      _coachDismissedForRun = true;
                                    });
                                  },
                                  onSkipTutorial: () {
                                    settings.setTutorialSkipped(true);
                                    setState(() {
                                      _coachDismissedForRun = true;
                                    });
                                  },
                                  onNextLevel: _advanceNextLevel,
                                  onOpenMap: _openWorldMap,
                                  onRelayFinish: widget.onRelayTurnComplete,
                                ),
                                if (_showLoadoutCard && progress != null)
                                  ColoredBox(
                                    color: AppColors.ink.withValues(alpha: 0.65),
                                    child: Center(
                                      child: PreLevelCardContent(
                                        level: runner.level,
                                        world: runner.world,
                                        progress: progress,
                                        onClose: () => setState(() {
                                          _showLoadoutCard = false;
                                        }),
                                        onApplyStart: _applyLoadoutFromProgress,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          // Bottom 40% one-handed thumb deck.
                          RepaintBoundary(
                            child: _BottomPlayHud(
                              runner: runner,
                              strings: strings,
                              showLoadoutCard: _showLoadoutCard,
                              leftHandMirror: settings.assist.leftHandMirror,
                              onToggleLoadout: () {
                                context.read<AudioService?>()?.playUiPop();
                                setState(() {
                                  _showLoadoutCard = !_showLoadoutCard;
                                });
                              },
                            ),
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
    required this.strings,
    required this.onBack,
    this.relayPlayerLabel,
  });

  final LevelRunner runner;
  final PlayerProgress? progress;
  final AppStrings strings;
  final VoidCallback onBack;
  final String? relayPlayerLabel;

  @override
  Widget build(BuildContext context) {
    final specialId = runner.level.specialOrderDrinkId;
    final specialLabel = specialId != null
        ? ' • ★ ${runner.specialOrderMatched ? '+20%' : runner.level.specialOrderDrink!.name}'
        : '';

    return Row(
      children: <Widget>[
        PressableButton(
          key: const Key('game_back_button'),
          label: strings.t('back'),
          icon: Icons.arrow_back_rounded,
          variant: PressableButtonVariant.neutral,
          compact: true,
          onPressed: onBack,
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                relayPlayerLabel != null
                    ? '$relayPlayerLabel • ${runner.level.displayTitle}'
                    : runner.level.displayTitle,
                key: const Key('game_level_title'),
                style: AppTypography.cardTitle.copyWith(fontSize: 15),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '${runner.world.name} • ${runner.activeDrink.name} • ${runner.activeCupSpec.name}$specialLabel',
                style: AppTypography.label.copyWith(fontSize: 11),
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
    return SizedBox(
      height: 48,
      child: SingleChildScrollView(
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
      ),
    );
  }
}

class _PlayStageArea extends StatelessWidget {
  const _PlayStageArea({
    required this.runner,
    required this.strings,
    required this.showCoachMark,
    required this.onDismissCoach,
    required this.onSkipTutorial,
    required this.onNextLevel,
    required this.onOpenMap,
    this.onRelayFinish,
  });

  final LevelRunner runner;
  final AppStrings strings;
  final bool showCoachMark;
  final VoidCallback onDismissCoach;
  final VoidCallback onSkipTutorial;
  final ValueChanged<LevelScore> onNextLevel;
  final VoidCallback onOpenMap;
  final ValueChanged<LevelScore>? onRelayFinish;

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
      multiCups: runner.multiCupRenderSnapshots,
    );

    final score = runner.finalScore;
    final juice = runner.juice;
    final remainingFrac = runner.effectiveRemainingFraction;
    final remainingPct = (remainingFrac * 100).round();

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
              ..translateByDouble(
                juice.shakeOffsetX,
                juice.shakeOffsetY,
                0.0,
                1.0,
              )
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
          RepaintBoundary(
            child: CustomPaint(
              painter: HazardTelegraphPainter(
                telegraphs: runner.visibleTelegraphs,
                timeSeconds: runner.timeSeconds,
              ),
            ),
          ),
          RepaintBoundary(
            child: IgnorePointer(
              child: CustomPaint(
                painter: JuiceOverlayPainter(
                  vignetteAlpha: juice.vignetteAlpha,
                  captions: juice.captions,
                ),
              ),
            ),
          ),
          // Top course progress strip.
          Positioned(
            top: AppSpacing.xs,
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
                        color: remainingPct < 25
                            ? AppColors.coralAlert
                            : AppColors.cardWhite.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        border: Border.all(color: AppColors.ink, width: 1.8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            remainingPct < 25
                                ? Icons.warning_amber_rounded
                                : Icons.water_drop_rounded,
                            size: 13,
                            color: remainingPct < 25
                                ? AppColors.cardWhite
                                : AppColors.coastalTealDark,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '$remainingPct% Left'
                            '${runner.activeDrink.hasCherry && !runner.sim.cherryAttached ? ' (No Cherry!)' : ''}',
                            key: const Key('game_fill_pct'),
                            style: AppTypography.label.copyWith(
                              color: remainingPct < 25
                                  ? AppColors.cardWhite
                                  : AppColors.ink,
                            ),
                          ),
                        ],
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
                        runner.isMarathon
                            ? '${runner.distanceMeters.toStringAsFixed(0)}m • ${runner.marathonScore} pts'
                            : '${runner.distanceMeters.toStringAsFixed(0)}/${runner.level.lengthMeters.toStringAsFixed(0)} m',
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

          // Left vertical liquid vial gauge.
          Positioned(
            left: AppSpacing.sm,
            top: 52,
            bottom: 24,
            child: RepaintBoundary(
              child: Semantics(
                label: 'Liquid remaining vial $remainingPct percent',
                child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Expanded(
                    child: SizedBox(
                      key: const Key('hud_liquid_vial'),
                      width: runner.isTrayOfThree ? 44 : 24,
                      child: runner.isTrayOfThree
                          ? Row(
                              children: <Widget>[
                                for (var c = 0; c < runner.cupSims.length; c++) ...<Widget>[
                                  Expanded(
                                    child: CustomPaint(
                                      painter: LiquidVialPainter(
                                        fillFraction: runner
                                            .cupSims[c]
                                            .effectiveRemainingFraction,
                                        liquidTopColor:
                                            runner
                                                    .cupSims[c]
                                                    .effectiveRemainingFraction <
                                                0.25
                                            ? AppColors.coralAlert
                                            : Color(
                                                runner.activeDrink.colorStops.last,
                                              ),
                                        liquidBottomColor: Color(
                                          runner.activeDrink.colorStops.first,
                                        ),
                                        phaseSeconds: runner.timeSeconds + c * 0.4,
                                      ),
                                    ),
                                  ),
                                  if (c < runner.cupSims.length - 1)
                                    const SizedBox(width: 2),
                                ],
                              ],
                            )
                          : CustomPaint(
                              painter: LiquidVialPainter(
                                fillFraction: remainingFrac,
                                liquidTopColor: Color(
                                  runner.activeDrink.colorStops.last,
                                ),
                                liquidBottomColor: Color(
                                  runner.activeDrink.colorStops.first,
                                ),
                                phaseSeconds: runner.timeSeconds,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.cardWhite.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: AppColors.ink, width: 1.4),
                    ),
                    child: Text(
                      '$remainingPct%',
                      style: AppTypography.label.copyWith(
                        fontSize: 10,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          ),

          // Interactive coach marks on Tutorial Levels 1-3 (skippable, non-blocking).
          if (showCoachMark)
            Positioned(
              left: 44,
              right: 12,
              top: 46,
              child: _TutorialCoachCard(
                levelId: runner.level.id,
                strings: strings,
                onDismiss: onDismissCoach,
                onSkipTutorial: onSkipTutorial,
              ),
            ),

          if (score != null)
            _ScoringResultOverlay(
              score: score,
              runner: runner,
              strings: strings,
              customer: runner.level.customer,
              hasCheckpoint: runner.hasCheckpoint,
              onRetryCheckpoint: runner.retryFromCheckpoint,
              onRestart: runner.restart,
              onNext: () => onNextLevel(score),
              onOpenMap: onOpenMap,
              onRelayFinish: onRelayFinish,
            ),
        ],
      ),
    );
  }
}

class _TutorialCoachCard extends StatelessWidget {
  const _TutorialCoachCard({
    required this.levelId,
    required this.strings,
    required this.onDismiss,
    required this.onSkipTutorial,
  });

  final String levelId;
  final AppStrings strings;
  final VoidCallback onDismiss;
  final VoidCallback onSkipTutorial;

  @override
  Widget build(BuildContext context) {
    final (String titleKey, String bodyKey, IconData icon) = switch (levelId) {
      'w1_l01' => ('tut_l1_title', 'tut_l1_body', Icons.straighten_rounded),
      'w1_l02' => ('tut_l2_title', 'tut_l2_body', Icons.warning_amber_rounded),
      _ => ('tut_l3_title', 'tut_l3_body', Icons.directions_walk_rounded),
    };

    return Container(
      key: const Key('tutorial_coach_card'),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.cardWhite.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.ink, width: 2.2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 18, color: AppColors.coastalTealDark),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  strings.t(titleKey),
                  style: AppTypography.cardTitle.copyWith(fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            strings.t(bodyKey),
            style: AppTypography.label.copyWith(
              color: AppColors.ink,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 6,
            runSpacing: 4,
            children: <Widget>[
              PressableButton(
                key: const Key('tutorial_skip_button'),
                label: strings.t('skip_tutorial'),
                variant: PressableButtonVariant.neutral,
                compact: true,
                onPressed: onSkipTutorial,
              ),
              PressableButton(
                key: const Key('tutorial_got_it_button'),
                label: strings.t('got_it'),
                variant: PressableButtonVariant.primary,
                compact: true,
                onPressed: onDismiss,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ScoringResultOverlay extends StatefulWidget {
  const _ScoringResultOverlay({
    required this.score,
    required this.runner,
    required this.strings,
    required this.customer,
    required this.hasCheckpoint,
    required this.onRetryCheckpoint,
    required this.onRestart,
    required this.onNext,
    required this.onOpenMap,
    this.onRelayFinish,
  });

  final LevelScore score;
  final LevelRunner runner;
  final AppStrings strings;
  final CustomerArchetype customer;
  final bool hasCheckpoint;
  final VoidCallback onRetryCheckpoint;
  final VoidCallback onRestart;
  final VoidCallback onNext;
  final VoidCallback onOpenMap;
  final ValueChanged<LevelScore>? onRelayFinish;

  @override
  State<_ScoringResultOverlay> createState() => _ScoringResultOverlayState();
}

class _ScoringResultOverlayState extends State<_ScoringResultOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  bool _hasDoubledTips = false;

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

  Future<void> _shareSummary() async {
    final score = widget.score;
    final pct = (score.finalPercent * 100).round();
    final msg = widget.strings.t('share_template', <String, String>{
      'level': widget.runner.level.displayTitle,
      'stars': '${score.stars}',
      'pct': '$pct',
      'tips': '${score.tips}',
    });
    await Clipboard.setData(ClipboardData(text: msg));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(widget.strings.t('result_copied')),
        duration: const Duration(milliseconds: 1400),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final score = widget.score;
    final strings = widget.strings;
    final pct = (score.finalPercent * 100).round();
    final steadyPct = (score.steadiness * 100).round();

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(
          color: AppColors.ink.withValues(alpha: 0.58),
          child: Center(
            child: SingleChildScrollView(
              child: AnimatedBuilder(
                animation: _anim,
                builder: (context, _) {
                  final t = _anim.value;
                  final tipT = Curves.easeOutCubic.transform(
                    (t / 0.48).clamp(0.0, 1.0),
                  );
                  final shownTips = (score.tips * tipT).round();

                  return Container(
                    key: const Key('game_result_card'),
                    margin: const EdgeInsets.all(AppSpacing.md),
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
                              ? strings.t('result_spill_title')
                              : widget.customer.reactionLine(score.reaction),
                          style: AppTypography.cardTitle,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            for (var s = 1; s <= 3; s++)
                              Builder(
                                builder: (context) {
                                  final earned = s <= score.stars;
                                  final delay = (s - 1) * 0.14;
                                  final rawS = ((t - delay) / 0.30).clamp(
                                    0.0,
                                    1.0,
                                  );
                                  final scale = earned
                                      ? Curves.elasticOut
                                            .transform(rawS)
                                            .clamp(0.0, 1.35)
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
                                      size: 34,
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${strings.t('result_fill')}: $pct%  •  ${strings.t('result_steady')}: $steadyPct%  •  ${strings.t('result_tips')}: +$shownTips¢',
                          style: AppTypography.body,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${strings.t('result_slosh_graph')} (${widget.runner.spillMarkCount == 0 ? strings.t('result_no_spills') : '${widget.runner.spillMarkCount}x spill'})',
                          style: AppTypography.label.copyWith(fontSize: 10.5),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 4),
                        SizedBox(
                          key: const Key('result_slosh_chart'),
                          height: 68,
                          child: CustomPaint(
                            painter: SloshHistoryChartPainter(
                              sloshHistory: widget.runner.sloshHistory,
                              sampleCount: widget.runner.sloshHistoryCount,
                              spillMarkSeconds: widget.runner.spillMarkSeconds,
                              spillMarkCount: widget.runner.spillMarkCount,
                              elapsedSeconds: score.elapsedSeconds,
                            ),
                          ),
                        ),
                        if (score.isZeroSpill ||
                            score.specialOrderMatched ||
                            score.droppedCherry ||
                            score.coasterAbsorbedFraction > 0.0 ||
                            score.sneakySipCount > 0) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (score.specialOrderMatched)
                                '★ SPECIAL ORDER +20%!',
                              if (score.isZeroSpill) '✓ ZERO SPILL BONUS!',
                              if (score.coasterAbsorbedFraction > 0.0)
                                '✓ COASTER SAVED ${(score.coasterAbsorbedFraction * 100).toStringAsFixed(1)}%!',
                              if (score.droppedCherry) '! Cherry Lost (-8%)',
                              if (score.sneakySipCount > 0)
                                '! Sneaky Sips: ${score.sneakySipCount}',
                            ].join('  •  '),
                            style: AppTypography.label.copyWith(
                              color:
                                  (score.droppedCherry ||
                                      score.sneakySipCount > 0)
                                  ? AppColors.coralAlert
                                  : AppColors.coastalTeal,
                              fontSize: 11,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                        const SizedBox(height: AppSpacing.sm),
                        if (widget.onRelayFinish != null) ...<Widget>[
                          PressableButton(
                            key: const Key('game_relay_lock_button'),
                            label: strings.t('relay_lock_pass'),
                            icon: Icons.check_circle_outline_rounded,
                            variant: PressableButtonVariant.primary,
                            onPressed: () => widget.onRelayFinish!(score),
                          ),
                          const SizedBox(height: 6),
                        ] else ...<Widget>[
                          // Huge primary Retry button (< 1 s instant restart).
                          PressableButton(
                            key: const Key('game_retry_button'),
                            label: strings.t('result_retry'),
                            icon: Icons.replay_rounded,
                            variant: PressableButtonVariant.danger,
                            onPressed: widget.onRestart,
                          ),
                          const SizedBox(height: 6),
                        ],
                        Row(
                          children: <Widget>[
                            if (score.isCleared) ...<Widget>[
                              Expanded(
                                child: PressableButton(
                                  key: const Key('game_next_button'),
                                  label: strings.t('result_next'),
                                  icon: Icons.arrow_forward_rounded,
                                  variant: PressableButtonVariant.primary,
                                  compact: true,
                                  onPressed: widget.onNext,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ] else if (widget.hasCheckpoint &&
                                score.didSpillFail) ...<Widget>[
                              Expanded(
                                child: PressableButton(
                                  key: const Key('game_checkpoint_button'),
                                  label: strings.t('result_checkpoint'),
                                  variant: PressableButtonVariant.secondary,
                                  compact: true,
                                  onPressed: widget.onRetryCheckpoint,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            Expanded(
                              child: PressableButton(
                                key: const Key('result_map_button'),
                                label: strings.t('result_map'),
                                icon: Icons.map_rounded,
                                variant: PressableButtonVariant.neutral,
                                compact: true,
                                onPressed: widget.onOpenMap,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: PressableButton(
                                key: const Key('result_share_button'),
                                label: strings.t('result_share'),
                                icon: Icons.share_rounded,
                                variant: PressableButtonVariant.secondary,
                                compact: true,
                                onPressed: _shareSummary,
                              ),
                            ),
                          ],
                        ),
                        ..._buildOptionalRewardedSection(
                          context: context,
                          score: score,
                          strings: strings,
                        ),
                      ],
                    ),
                  );
                },
              ),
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

  List<Widget> _buildOptionalRewardedSection({
    required BuildContext context,
    required LevelScore score,
    required AppStrings strings,
  }) {
    if (widget.onRelayFinish != null) {
      return const <Widget>[];
    }
    final adService = context.watch<AdService?>();
    if (adService == null) {
      return const <Widget>[];
    }
    final runner = widget.runner;
    final progress = context.read<PlayerProgress?>();
    final saveService = context.read<SaveService?>();

    if (score.didSpillFail && runner.canOfferRewardedRefill) {
      final decision = adService.canShowRewardedNow(
        placement: RewardedPlacement.refillAndContinue,
        levelId: runner.level.id,
        hasUsedRefillThisAttempt: runner.hasUsedRewardedRefill,
        hasCheckpointForRefill: true,
      );
      if (decision.allowed) {
        return <Widget>[
          const SizedBox(height: 16),
          PressableButton(
            key: const Key('game_refill_continue_button'),
            label: strings.t('ad_refill_continue'),
            icon: Icons.play_circle_filled_rounded,
            variant: PressableButtonVariant.secondary,
            compact: true,
            onPressed: () {
              unawaited(
                adService.showRewarded(
                  placement: RewardedPlacement.refillAndContinue,
                  levelId: runner.level.id,
                  hasUsedRefillThisAttempt: runner.hasUsedRewardedRefill,
                  hasCheckpointForRefill: true,
                  onRewardEarned: () {
                    runner.refillAndContinueFromCheckpoint(
                      targetFillFraction: AdPolicy.refillContinueTargetFraction,
                    );
                  },
                ),
              );
            },
          ),
        ];
      }
      if (decision.reason == AdService.unavailableLabel) {
        return <Widget>[
          const SizedBox(height: 16),
          Text(
            strings.t('ad_unavailable'),
            key: const Key('game_ad_unavailable_text'),
            style: AppTypography.label.copyWith(fontSize: 11),
            textAlign: TextAlign.center,
          ),
        ];
      }
      return const <Widget>[];
    }

    if (score.isCleared && score.tips > 0 && !_hasDoubledTips) {
      final decision = adService.canShowRewardedNow(
        placement: RewardedPlacement.doubleTips,
        levelId: runner.level.id,
        hasDoubledTipsThisResult: _hasDoubledTips,
      );
      if (decision.allowed) {
        return <Widget>[
          const SizedBox(height: 16),
          PressableButton(
            key: const Key('game_double_tips_button'),
            label: strings.t('ad_double_tips', <String, String>{
              'tips': '${score.tips}',
            }),
            icon: Icons.monetization_on_rounded,
            variant: PressableButtonVariant.secondary,
            compact: true,
            onPressed: () {
              unawaited(
                adService.showRewarded(
                  placement: RewardedPlacement.doubleTips,
                  levelId: runner.level.id,
                  hasDoubledTipsThisResult: _hasDoubledTips,
                  onRewardEarned: () {
                    if (mounted) {
                      setState(() => _hasDoubledTips = true);
                    }
                    progress?.grantBonusTips(score.tips);
                    unawaited(saveService?.autosaveImmediate());
                  },
                ),
              );
            },
          ),
        ];
      }
      if (decision.reason == AdService.unavailableLabel) {
        return <Widget>[
          const SizedBox(height: 16),
          Text(
            strings.t('ad_unavailable'),
            key: const Key('game_ad_unavailable_text'),
            style: AppTypography.label.copyWith(fontSize: 11),
            textAlign: TextAlign.center,
          ),
        ];
      }
    }
    return const <Widget>[];
  }
}

class _BottomPlayHud extends StatelessWidget {
  const _BottomPlayHud({
    required this.runner,
    required this.strings,
    required this.showLoadoutCard,
    required this.leftHandMirror,
    required this.onToggleLoadout,
  });

  final LevelRunner runner;
  final AppStrings strings;
  final bool showLoadoutCard;
  final bool leftHandMirror;
  final VoidCallback onToggleLoadout;

  @override
  Widget build(BuildContext context) {
    final trayDegNum = runner.renderTrayAngleRad * 180.0 / math.pi;
    final trayDeg = trayDegNum.toStringAsFixed(1);
    final inSafeZone = trayDegNum.abs() <= UiConfig.steadyLevelHalfAngleDeg;
    final statusWord = inSafeZone
        ? strings.t('hud_steady_level')
        : (trayDegNum > 0
              ? strings.t('hud_steady_right')
              : strings.t('hud_steady_left'));

    final sipButton = Listener(
      onPointerDown: (_) => runner.setEmergencySipHeld(true),
      onPointerUp: (_) => runner.setEmergencySipHeld(false),
      onPointerCancel: (_) => runner.setEmergencySipHeld(false),
      child: PressableButton(
        key: const Key('game_sip_button'),
        label: runner.isMarathon
            ? strings.t('marathon_bank')
            : strings.t('hud_sip'),
        icon: runner.isMarathon
            ? Icons.savings_rounded
            : Icons.local_drink_rounded,
        variant: runner.isMarathon
            ? PressableButtonVariant.primary
            : PressableButtonVariant.secondary,
        compact: true,
        onPressed: runner.isMarathon
            ? () {
                runner.bankAndFinishMarathon();
              }
            : () {},
      ),
    );

    final perkSpec = PerkSpec.forType(runner.equippedPerk);
    final perkButton = runner.equippedPerk != PerkType.none
        ? PressableButton(
            key: const Key('game_perk_button'),
            label: runner.equippedPerk == PerkType.coaster
                ? (runner.isPerkUsed ? 'Coaster Used' : 'Coaster')
                : (runner.isPerkUsed
                      ? (runner.isPerkEffectActive
                            ? '${runner.perkEffectRemainingSeconds.toStringAsFixed(1)}s'
                            : 'Used')
                      : perkSpec.name),
            variant: runner.isPerkEffectActive
                ? PressableButtonVariant.primary
                : PressableButtonVariant.neutral,
            compact: true,
            onPressed: runner.canActivatePerk ? runner.activatePerk : null,
          )
        : null;

    final pacePill = Container(
      key: const Key('hud_pace_indicator'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.warmSand,
        borderRadius: BorderRadius.circular(AppRadii.chip),
        border: Border.all(color: AppColors.ink, width: 1.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            runner.trayState.paceMultiplier > 1.15
                ? Icons.fast_forward_rounded
                : (runner.trayState.paceMultiplier < 0.90
                      ? Icons.slow_motion_video_rounded
                      : Icons.directions_walk_rounded),
            size: 16,
            color: AppColors.ink,
          ),
          const SizedBox(width: 4),
          Text(
            '${strings.t('hud_pace', <String, String>{'speed': runner.trayState.paceMultiplier.toStringAsFixed(2)})} • ${runner.activeGravityMultiplier.toStringAsFixed(1)}G',
            style: AppTypography.label.copyWith(
              color: AppColors.ink,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );

    return Container(
      key: const Key('hud_bottom_deck'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs + 2,
      ),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.ink, width: 2.2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Spirit-level Steady-o-meter (bubble + non-color status cue + degrees).
          Row(
            children: <Widget>[
              Semantics(
                label: 'Steady-o-meter tray angle $trayDeg degrees $statusWord',
                child: SizedBox(
                  height: 30,
                  width: 56,
                  child: Center(
                    child: Text(
                      '$trayDeg°',
                      style: AppTypography.label.copyWith(
                        color: AppColors.ink,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: SizedBox(
                  key: const Key('hud_steady_meter'),
                  height: 30,
                  child: CustomPaint(
                    painter: SteadyOMeterPainter(
                      trayAngleRad: runner.renderTrayAngleRad,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: inSafeZone ? AppColors.tealMist : AppColors.warmSand,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.ink, width: 1.5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      inSafeZone
                          ? Icons.check_circle_outline_rounded
                          : Icons.warning_amber_rounded,
                      size: 13,
                      color: inSafeZone
                          ? AppColors.coastalTealDark
                          : AppColors.coralAlertDark,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      statusWord,
                      style: AppTypography.label.copyWith(
                        fontSize: 10,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (runner.alignedRestStop != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: PressableButton(
                key: const Key('game_rest_button'),
                label: strings.t('hud_rest'),
                icon: Icons.table_restaurant_rounded,
                variant: PressableButtonVariant.secondary,
                compact: true,
                onPressed: runner.activateRestStop,
              ),
            ),
          // Primary one-handed action row (Pace + Perk + Sip).
          Row(
            children: leftHandMirror
                ? <Widget>[
                    sipButton,
                    if (perkButton != null) ...<Widget>[
                      const SizedBox(width: 4),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: perkButton,
                        ),
                      ),
                    ],
                    const Spacer(),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: pacePill,
                      ),
                    ),
                  ]
                : <Widget>[
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: pacePill,
                      ),
                    ),
                    const Spacer(),
                    if (perkButton != null) ...<Widget>[
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: perkButton,
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    sipButton,
                  ],
          ),
          const SizedBox(height: 4),
          // Utility thumb row (Pause, Order, Bot, Retry).
          Row(
            children: <Widget>[
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: PressableButton(
                    key: const Key('game_pause_button'),
                    label: runner.isPaused
                        ? strings.t('hud_resume')
                        : strings.t('hud_pause'),
                    icon: runner.isPaused
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded,
                    variant: runner.isPaused
                        ? PressableButtonVariant.primary
                        : PressableButtonVariant.neutral,
                    compact: true,
                    onPressed: runner.togglePause,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: PressableButton(
                    key: const Key('game_loadout_button'),
                    label: strings.t('hud_gear'),
                    icon: Icons.local_cafe_rounded,
                    variant: showLoadoutCard
                        ? PressableButtonVariant.primary
                        : PressableButtonVariant.secondary,
                    compact: true,
                    onPressed: onToggleLoadout,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: PressableButton(
                    key: const Key('game_bot_button'),
                    label: runner.isBotEnabled
                        ? strings.t('hud_bot')
                        : strings.t('hud_manual'),
                    variant: runner.isBotEnabled
                        ? PressableButtonVariant.secondary
                        : PressableButtonVariant.neutral,
                    compact: true,
                    onPressed: runner.toggleBotPlay,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: PressableButton(
                    key: const Key('game_restart_button'),
                    label: strings.t('hud_retry'),
                    icon: Icons.refresh_rounded,
                    variant: PressableButtonVariant.danger,
                    compact: true,
                    onPressed: runner.restart,
                  ),
                ),
              ),
            ],
          ),
          if (runner.isDebugSource && !runner.isBotEnabled)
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
                  label: '0°',
                  variant: PressableButtonVariant.neutral,
                  compact: true,
                  semanticLabel: 'Level tray 0 degrees',
                  onPressed: runner.resetTilt,
                ),
              ],
            ),
        ],
      ),
    );
  }
}
