import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_service.dart';
import '../core/config.dart';
import '../data/level_spec.dart';
import '../data/world_spec.dart';
import '../game/level_generator.dart';
import '../game/player_progress.dart';
import '../game/player_settings.dart';
import '../render/waiter_painter.dart';
import '../sim/character_state.dart';
import '../sim/glass_shape.dart';
import '../sim/liquid_spec.dart';
import '../sim/walk_cycle.dart';
import 'game_screen.dart';
import 'level_select_screen.dart';
import 'pre_level_card.dart';
import 'strings.dart';
import 'theme.dart';

/// Scrolling 6-world winding path map with star gates and animated mini Baraka
/// walking toward the player's current frontier level.
class WorldMapScreen extends StatefulWidget {
  /// Creates the World Map screen.
  const WorldMapScreen({
    super.key,
    this.worldsOverride,
    this.levelsOverride,
  });

  /// Optional worlds override for unit tests.
  final List<WorldSpec>? worldsOverride;

  /// Optional levels override for unit tests.
  final List<LevelSpec>? levelsOverride;

  @override
  State<WorldMapScreen> createState() => _WorldMapScreenState();
}

class _WorldMapScreenState extends State<WorldMapScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _walkAnim;
  List<WorldSpec> _worlds = const <WorldSpec>[];
  List<LevelSpec> _levels = const <LevelSpec>[];

  @override
  void initState() {
    super.initState();
    _walkAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();

    final progress = context.read<PlayerProgress>();
    _worlds = widget.worldsOverride ?? progress.worlds;
    _levels = widget.levelsOverride ?? progress.levels;
    if (_worlds.isEmpty || _levels.isEmpty) {
      unawaited(_ensureLoaded(progress));
    }
  }

  Future<void> _ensureLoaded(PlayerProgress progress) async {
    try {
      final worlds = widget.worldsOverride ?? await WorldCatalog.loadAll();
      final levels = widget.levelsOverride ?? await LevelCatalog.loadAll();
      if (!mounted) {
        return;
      }
      progress.setWorldAndLevelData(worlds, levels);
      setState(() {
        _worlds = worlds;
        _levels = levels;
      });
    } catch (_) {
      // Built-in data unavailable; keep UI responsive without spinner.
    }
  }

  @override
  void dispose() {
    _walkAnim.dispose();
    super.dispose();
  }

  void _openWorld(WorldSpec world) {
    final progress = context.read<PlayerProgress>();
    if (!progress.isWorldUnlocked(world.id)) {
      context.read<AudioService?>()?.playUiPop();
      final req = progress.requiredStarsForWorld(world.id);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.read<PlayerSettings>().strings.t(
              'world_locked_gate',
              <String, String>{'stars': '$req'},
            ),
          ),
          duration: const Duration(milliseconds: 1400),
        ),
      );
      return;
    }
    context.read<AudioService?>()?.playUiWhoosh();
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LevelSelectScreen(
          world: world,
          worlds: _worlds,
          levels: _levels,
        ),
      ),
    );
  }

  Future<void> _continueCurrentShift() async {
    if (_worlds.isEmpty) {
      return;
    }
    final progress = context.read<PlayerProgress>();
    context.read<AudioService?>()?.playUiPop();

    if (_levels.isNotEmpty) {
      final frontierIdx = progress.currentFrontierLevelIndex;
      final level = _levels[frontierIdx];
      final world = _worlds.firstWhere(
        (w) => w.id == level.worldId,
        orElse: () => _worlds.first,
      );
      await _launchWithPreLevelCard(level, world);
    } else {
      final world = _worlds.first;
      final gen = LevelGenerator(world: world.id, difficulty: 0.35, seed: 101);
      await _launchWithPreLevelCard(gen.generate(), world);
    }
  }

  Future<void> _launchWithPreLevelCard(LevelSpec level, WorldSpec world) async {
    final progress = context.read<PlayerProgress>();
    final started = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChangeNotifierProvider<PlayerProgress>.value(
        value: progress,
        child: PreLevelCardSheet(level: level, world: world),
      ),
    );
    if (started == true && mounted) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => GameScreen(
            initialLevelId: level.id,
            initialLevelSpec: level,
            levelsOverride: _levels.isEmpty ? null : _levels,
            worldsOverride: _worlds.isEmpty ? null : _worlds,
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

    final frontierWorldIdx = progress.currentFrontierWorldIndex(_worlds);

    return Scaffold(
      key: const Key('world_map_screen'),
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
                        key: const Key('map_back_button'),
                        label: strings.t('back'),
                        icon: Icons.arrow_back_rounded,
                        variant: PressableButtonVariant.neutral,
                        compact: true,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          strings.t('world_map_title'),
                          key: const Key('world_map_title'),
                          style: AppTypography.displayTitle,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.warmSand,
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          border: Border.all(color: AppColors.ink, width: 2.0),
                        ),
                        child: Text(
                          '${progress.totalStars}★ • ${progress.tipsBalance}¢',
                          style: AppTypography.label.copyWith(color: AppColors.ink),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Expanded(
                    flex: 65,
                    child: _worlds.isEmpty
                        ? const SizedBox.shrink()
                        : _WorldPathScrollView(
                            worlds: _worlds,
                            levels: _levels,
                            progress: progress,
                            strings: strings,
                            frontierWorldIndex: frontierWorldIdx,
                            walkAnim: _walkAnim,
                            onTapWorld: _openWorld,
                          ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  // Bottom 40% one-handed thumb action zone.
                  Container(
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
                        PressableButton(
                          key: const Key('map_continue_button'),
                          label: _levels.isNotEmpty
                              ? '${strings.t('world_map_continue')}: ${_levels[progress.currentFrontierLevelIndex].displayTitle}'
                              : strings.t('world_map_continue'),
                          icon: Icons.play_arrow_rounded,
                          variant: PressableButtonVariant.primary,
                          onPressed: _worlds.isEmpty ? null : _continueCurrentShift,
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
    );
  }
}

class _WorldPathScrollView extends StatelessWidget {
  const _WorldPathScrollView({
    required this.worlds,
    required this.levels,
    required this.progress,
    required this.strings,
    required this.frontierWorldIndex,
    required this.walkAnim,
    required this.onTapWorld,
  });

  final List<WorldSpec> worlds;
  final List<LevelSpec> levels;
  final PlayerProgress progress;
  final AppStrings strings;
  final int frontierWorldIndex;
  final AnimationController walkAnim;
  final ValueChanged<WorldSpec> onTapWorld;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.warmSand.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.ink, width: 2.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
        itemCount: worlds.length,
        itemBuilder: (context, index) {
          final world = worlds[index];
          final unlocked = progress.isWorldUnlocked(world.id);
          final reqStars = progress.requiredStarsForWorld(world.id);
          final earnedWorldStars = progress.starsInWorld(world.id);
          final maxWorldStars = math.max(9, progress.maxStarsInWorld(world.id));
          final isFrontier = index == frontierWorldIndex;
          final alignLeft = index.isEven;

          return Column(
            children: <Widget>[
              if (index > 0)
                _StarGateConnector(
                  requiredStars: reqStars,
                  unlocked: unlocked,
                  earnedStars: progress.totalStars,
                ),
              Align(
                alignment: alignLeft
                    ? Alignment.centerLeft
                    : Alignment.centerRight,
                child: FractionallySizedBox(
                  widthFactor: 0.96,
                  child: Semantics(
                    button: true,
                    label:
                        '${world.name}, ${unlocked ? "unlocked" : "locked requires $reqStars stars"}',
                    child: InkWell(
                      key: Key('world_node_${world.id}'),
                      borderRadius: BorderRadius.circular(AppRadii.card),
                      onTap: () => onTapWorld(world),
                      child: Container(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        decoration: BoxDecoration(
                          color: unlocked
                              ? AppColors.cardWhite
                              : AppColors.warmSand,
                          borderRadius: BorderRadius.circular(AppRadii.card),
                          border: Border.all(
                            color: isFrontier
                                ? AppColors.chaiGoldDark
                                : AppColors.ink,
                            width: isFrontier ? 3.2 : 2.2,
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: Color(world.palette.skyTopArgb),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: AppColors.ink,
                                  width: 2.0,
                                ),
                              ),
                              child: isFrontier
                                  ? AnimatedBuilder(
                                      animation: walkAnim,
                                      builder: (context, _) => CustomPaint(
                                        key: const Key('world_map_mini_baraka'),
                                        painter: _MiniBarakaPainter(
                                          t: walkAnim.value,
                                        ),
                                      ),
                                    )
                                  : Icon(
                                      unlocked
                                          ? Icons.flag_rounded
                                          : Icons.lock_rounded,
                                      color: unlocked
                                          ? AppColors.ink
                                          : AppColors.inkMuted,
                                      size: 26,
                                    ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    '${index + 1}. ${world.name}',
                                    style: AppTypography.cardTitle,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: <Widget>[
                                      Icon(
                                        unlocked
                                            ? Icons.star_rounded
                                            : Icons.lock_outline_rounded,
                                        size: 16,
                                        color: unlocked
                                            ? AppColors.chaiGoldDark
                                            : AppColors.inkMuted,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        unlocked
                                            ? '$earnedWorldStars / $maxWorldStars★'
                                            : '$reqStars★ gate',
                                        style: AppTypography.label,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: AppColors.ink,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StarGateConnector extends StatelessWidget {
  const _StarGateConnector({
    required this.requiredStars,
    required this.unlocked,
    required this.earnedStars,
  });

  final int requiredStars;
  final bool unlocked;
  final int earnedStars;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Container(
            width: 3,
            height: 16,
            color: unlocked ? AppColors.coastalTeal : AppColors.inkMuted,
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: unlocked ? AppColors.tealMist : AppColors.cardWhite,
              borderRadius: BorderRadius.circular(AppRadii.pill),
              border: Border.all(color: AppColors.ink, width: 1.6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  unlocked ? Icons.lock_open_rounded : Icons.lock_rounded,
                  size: 13,
                  color: unlocked ? AppColors.coastalTealDark : AppColors.coralAlert,
                ),
                const SizedBox(width: 4),
                Text(
                  '$earnedStars / $requiredStars★',
                  style: AppTypography.label.copyWith(fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniBarakaPainter extends CustomPainter {
  _MiniBarakaPainter({required this.t});

  final double t;
  static final WaiterFigureRenderer _renderer = WaiterFigureRenderer();

  @override
  void paint(Canvas canvas, Size size) {
    final bobX = math.sin(t * math.pi * 2.0) * 3.0;
    _renderer.paintWaiter(
      canvas: canvas,
      feetAnchor: Offset(size.width * 0.44 + bobX, size.height * 0.90),
      figureHeightPx: size.height * 0.62,
      walk: WalkCycleState(
        walkPhase: (t * 2.0) % 1.0,
        worldDistancePx: 0.0,
        stepCount: 0,
        hipBobPx: math.sin(t * math.pi * 4.0) * 1.5,
        squashX: 1.0,
        squashY: 1.0,
        footImpactPulse: 0.0,
      ),
      trayAngleRad: math.sin(t * math.pi * 2.0) * 0.08,
      expression: WaiterExpression.calm,
      skin: WaiterOutfitSkin.classicChai,
      glassShape: GlassShape.tumbler,
      liquidSpec: LiquidSpec.chai,
      sloshEnergy: 0.1,
    );
  }

  @override
  bool shouldRepaint(covariant _MiniBarakaPainter oldDelegate) =>
      (oldDelegate.t - t).abs() > 0.02;
}
