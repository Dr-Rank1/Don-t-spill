import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_service.dart';
import '../core/config.dart';
import '../data/game_catalog.dart';
import '../data/level_spec.dart';
import '../data/world_spec.dart';
import '../game/player_progress.dart';
import '../game/player_settings.dart';
import '../render/customer_painter.dart';
import '../sim/character_state.dart';
import '../sim/glass_shape.dart';
import '../sim/hazards.dart';
import '../sim/perk_spec.dart';
import 'shop_screen.dart';
import 'theme.dart';

/// Pre-level customer order sheet showing procedural customer avatar, order,
/// hazard preview icons, unlocked drink/cup/tray pickers, and one-use perk slot.
class PreLevelCardSheet extends StatelessWidget {
  /// Creates a modal pre-level briefing card.
  const PreLevelCardSheet({
    super.key,
    required this.level,
    required this.world,
  });

  final LevelSpec level;
  final WorldSpec world;

  @override
  Widget build(BuildContext context) {
    final progress = context.watch<PlayerProgress>();
    final maxH = MediaQuery.sizeOf(context).height * 0.86;
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: UiConfig.maxPortraitStageWidth,
            maxHeight: maxH,
          ),
          child: PreLevelCardContent(
            level: level,
            world: world,
            progress: progress,
            onClose: () => Navigator.of(context).pop(false),
            onApplyStart: () => Navigator.of(context).pop(true),
          ),
        ),
      ),
    );
  }
}

/// Reusable Pre-Level Customer Order, Hazard Preview, Loadout & Perk panel
/// used both before starting from Map/Level Select and in-game via `Order`.
class PreLevelCardContent extends StatelessWidget {
  /// Creates the pre-level loadout content panel.
  const PreLevelCardContent({
    super.key,
    required this.level,
    this.world,
    required this.progress,
    required this.onClose,
    required this.onApplyStart,
  });

  final LevelSpec level;
  final WorldSpec? world;
  final PlayerProgress progress;
  final VoidCallback onClose;
  final VoidCallback onApplyStart;

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<PlayerSettings?>()?.strings ??
        PlayerSettings().strings;
    final special = level.specialOrderDrink;
    final orderedCupSpec = GlassShapeSpec.forShape(level.cup);
    final uniqueHazards = _distinctHazards();

    return Container(
      key: const Key('prelevel_loadout_card'),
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
          // Header + Dev Unlock + Close.
          Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        level.displayTitle,
                        style: AppTypography.cardTitle,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        world != null ? world!.name : strings.t('prelevel_title'),
                        style: AppTypography.label,
                      ),
                    ],
                  ),
                ),
                PressableButton(
                  key: const Key('prelevel_dev_unlock_button'),
                  label: progress.devUnlockAll ? 'Dev: All ON' : 'Dev Unlock',
                  variant: progress.devUnlockAll
                      ? PressableButtonVariant.primary
                      : PressableButtonVariant.neutral,
                  compact: true,
                  onPressed: () =>
                      progress.devUnlockAll = !progress.devUnlockAll,
                ),
                const SizedBox(width: 4),
                Semantics(
                  button: true,
                  label: strings.t('close'),
                  child: IconButton(
                    key: const Key('prelevel_close_button'),
                    onPressed: onClose,
                    constraints: const BoxConstraints(
                      minWidth: UiConfig.minTapTargetDp,
                      minHeight: UiConfig.minTapTargetDp,
                    ),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Customer avatar & order bubble.
                    Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.sunlitCream,
                borderRadius: BorderRadius.circular(AppRadii.chip),
                border: Border.all(color: AppColors.ink, width: 1.8),
              ),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    key: const Key('prelevel_customer_avatar'),
                    width: 48,
                    height: 54,
                    child: CustomPaint(
                      painter: _CustomerPortraitPainter(
                        archetype: level.customer,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          level.customer.displayName,
                          style: AppTypography.cardTitle.copyWith(fontSize: 14),
                        ),
                        Text(
                          '${level.drink.name} • ${orderedCupSpec.name} (${level.lengthMeters.toStringAsFixed(0)}m)',
                          style: AppTypography.body.copyWith(fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (special != null) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Container(
                padding: const EdgeInsets.all(AppSpacing.xs + 2),
                decoration: BoxDecoration(
                  color: AppColors.warmSand,
                  borderRadius: BorderRadius.circular(AppRadii.chip),
                  border: Border.all(color: AppColors.ink, width: 1.6),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.star_rounded,
                      size: 16,
                      color: AppColors.chaiGoldDark,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        strings.t('prelevel_special_order', <String, String>{
                          'drink': special.name,
                        }),
                        style: AppTypography.label.copyWith(color: AppColors.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.xs),
            // Hazard preview icons row.
            Text(strings.t('prelevel_hazards'), style: AppTypography.label),
            const SizedBox(height: 4),
            if (uniqueHazards.isEmpty)
              Text(
                strings.t('prelevel_no_hazards'),
                style: AppTypography.label.copyWith(
                  color: AppColors.coastalTealDark,
                ),
              )
            else
              Wrap(
                key: const Key('prelevel_hazard_icons'),
                spacing: 6,
                runSpacing: 4,
                children: <Widget>[
                  for (final h in uniqueHazards) _HazardPreviewBadge(type: h),
                ],
              ),
            const SizedBox(height: AppSpacing.sm),
            // Drink / Cup / Tray / Perk pickers.
            Text(
              level.allowDrinkChoice
                  ? strings.t('prelevel_drink', <String, String>{
                      'unlocked': '${progress.unlockedDrinks.length}',
                      'total': '${progress.catalog.drinks.length}',
                    })
                  : strings.t('prelevel_drink_locked', <String, String>{
                      'drink': level.drink.name,
                    }),
              style: AppTypography.label,
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: <Widget>[
                for (final d in progress.catalog.drinks)
                  _LoadoutChoiceChip(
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
            Text(strings.t('prelevel_cup'), style: AppTypography.label),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: <Widget>[
                for (final c in progress.catalog.cups)
                  _LoadoutChoiceChip(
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
            Text(strings.t('prelevel_tray'), style: AppTypography.label),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: <Widget>[
                for (final t in progress.catalog.trays)
                  _LoadoutChoiceChip(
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
            Text(strings.t('prelevel_perk'), style: AppTypography.label),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: <Widget>[
                    for (final p in PerkSpec.all)
                      _LoadoutChoiceChip(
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
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: <Widget>[
                PressableButton(
                  key: const Key('prelevel_shop_button'),
                  label: strings.t('prelevel_shop_link'),
                  icon: Icons.storefront_rounded,
                  variant: PressableButtonVariant.neutral,
                  compact: true,
                  onPressed: () {
                    context.read<AudioService?>()?.playUiPop();
                    Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const ShopScreen(),
                      ),
                    );
                  },
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: PressableButton(
                    key: const Key('prelevel_start_button'),
                    label: strings.t('prelevel_start'),
                    icon: Icons.play_arrow_rounded,
                    variant: PressableButtonVariant.primary,
                    onPressed: onApplyStart,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  List<HazardType> _distinctHazards() {
    final seen = <HazardType>{};
    final out = <HazardType>[];
    for (final ev in level.events) {
      if (seen.add(ev.type)) {
        out.add(ev.type);
      }
    }
    return out;
  }
}

class _HazardPreviewBadge extends StatelessWidget {
  const _HazardPreviewBadge({required this.type});

  final HazardType type;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, String label, bool isHelpful) = switch (type) {
      HazardType.pothole => (Icons.warning_amber_rounded, 'Pothole', false),
      HazardType.speedBump => (Icons.speed_rounded, 'Bump', false),
      HazardType.stairs => (Icons.stairs_rounded, 'Stairs', false),
      HazardType.gust => (Icons.air_rounded, 'Wind Gust', false),
      HazardType.shove => (Icons.groups_rounded, 'Crowd', false),
      HazardType.brake => (Icons.minor_crash_rounded, 'Brake', false),
      HazardType.launch => (Icons.rocket_launch_rounded, 'Launch', false),
      HazardType.waveRoll => (Icons.waves_rounded, 'Wave Swell', false),
      HazardType.monkeyAmbush => (Icons.pets_rounded, 'Monkey', false),
      HazardType.lowGPulse => (Icons.public_rounded, 'Low-G', false),
      HazardType.tremor => (Icons.vibration_rounded, 'Tremor', false),
      HazardType.restStop => (Icons.table_restaurant_rounded, 'Rest Table', true),
    };

    return Semantics(
      label: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isHelpful ? AppColors.tealMist : AppColors.warmSand,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          border: Border.all(color: AppColors.ink, width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              icon,
              size: 14,
              color: isHelpful ? AppColors.coastalTealDark : AppColors.ink,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: AppTypography.label.copyWith(
                fontSize: 11,
                color: AppColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadoutChoiceChip extends StatelessWidget {
  const _LoadoutChoiceChip({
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
    final canBuy =
        !unlocked && shopItem != null && progress.canPurchase(shopItem!);
    final display = unlocked
        ? label
        : (shopItem == null
              ? label
              : '$label (${shopItem!.costTips}¢/${shopItem!.requiredStars}★)');
    return PressableButton(
      label: display,
      icon: selected
          ? Icons.check_rounded
          : (!unlocked ? Icons.lock_outline_rounded : null),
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

class _CustomerPortraitPainter extends CustomPainter {
  _CustomerPortraitPainter({required this.archetype});

  final CustomerArchetype archetype;
  static final CustomerFigureRenderer _renderer = CustomerFigureRenderer();

  @override
  void paint(Canvas canvas, Size size) {
    _renderer.paintCustomer(
      canvas: canvas,
      feetAnchor: Offset(size.width * 0.5, size.height * 0.94),
      figureHeightPx: size.height * 0.82,
      archetype: archetype,
      reaction: CustomerReaction.delighted,
      showTable: false,
    );
  }

  @override
  bool shouldRepaint(covariant _CustomerPortraitPainter oldDelegate) =>
      oldDelegate.archetype != archetype;
}
