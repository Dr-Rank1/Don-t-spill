import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_service.dart';
import '../core/config.dart';
import '../core/local_stats.dart';
import '../core/save_service.dart';
import '../data/game_catalog.dart';
import '../game/player_progress.dart';
import '../game/player_settings.dart';
import '../monetization/ad_service.dart';
import '../sim/glass_shape.dart';
import '../sim/perk_spec.dart';
import 'strings.dart';
import 'theme.dart';

/// In-game Shop browsing all drinks, cups, trays, and perks with non-color
/// unlock/owned indicators, tip costs, and minimum 48 dp thumb controls.
class ShopScreen extends StatefulWidget {
  /// Creates the Shop screen.
  const ShopScreen({super.key});

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  ShopCategory? _filter;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<PlayerSettings>();
    final progress = context.watch<PlayerProgress>();
    final adService = context.watch<AdService?>();
    final strings = settings.strings;

    final allItems = progress.catalog.shopItems;
    final items = _filter == null
        ? allItems
        : allItems.where((i) => i.category == _filter).toList();
    final giftAvailable = progress.canClaimDailyShopGift();
    final adCheck = adService?.canShowRewardedNow(
      placement: RewardedPlacement.shopDailyGift,
      dailyShopGiftAvailable: giftAvailable,
    );

    return Scaffold(
      key: const Key('shop_screen'),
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
                        key: const Key('shop_back_button'),
                        label: strings.t('back'),
                        icon: Icons.arrow_back_rounded,
                        variant: PressableButtonVariant.neutral,
                        compact: true,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          strings.t('shop_title'),
                          key: const Key('shop_title'),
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
                          '${progress.tipsBalance}¢ • ${progress.totalStars}★',
                          style: AppTypography.label.copyWith(color: AppColors.ink),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (adService != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: Container(
                        key: const Key('shop_daily_gift_card'),
                        padding: const EdgeInsets.all(AppSpacing.sm + 2),
                        decoration: BoxDecoration(
                          color: AppColors.warmSand,
                          borderRadius: BorderRadius.circular(AppRadii.card),
                          border: Border.all(color: AppColors.ink, width: 2.0),
                        ),
                        child: Row(
                          children: <Widget>[
                            const Icon(
                              Icons.card_giftcard_rounded,
                              color: AppColors.chaiGoldDark,
                              size: 24,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Text(
                                    strings.t('ad_daily_gift_title'),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.cardTitle.copyWith(
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  if (adCheck != null &&
                                      !adCheck.allowed &&
                                      giftAvailable)
                                    Text(
                                      adCheck.reason ==
                                              AdService.unavailableLabel
                                          ? strings.t('ad_unavailable')
                                          : 'Unlocked after 3m of play',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.label.copyWith(
                                        fontSize: 10.5,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 124),
                              child: PressableButton(
                                key: const Key('shop_daily_gift_button'),
                                label: giftAvailable
                                    ? strings.t('ad_daily_gift_btn')
                                    : strings.t('ad_daily_gift_claimed'),
                                variant: giftAvailable && (adCheck?.allowed ?? false)
                                    ? PressableButtonVariant.secondary
                                    : PressableButtonVariant.neutral,
                                compact: true,
                                onPressed:
                                    giftAvailable && (adCheck?.allowed ?? false)
                                    ? () {
                                        unawaited(
                                          adService.showRewarded(
                                            placement:
                                                RewardedPlacement.shopDailyGift,
                                            dailyShopGiftAvailable: giftAvailable,
                                            onRewardEarned: () {
                                              progress.claimDailyShopGift(
                                                giftTips: 60,
                                              );
                                              unawaited(
                                                context
                                                    .read<SaveService?>()
                                                    ?.autosaveImmediate(),
                                              );
                                            },
                                          ),
                                        );
                                      }
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: ListView.separated(
                      itemCount: items.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.sm),
                      itemBuilder: (context, i) => _ShopItemCard(
                        item: items[i],
                        progress: progress,
                        strings: strings,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  // Category filters in bottom thumb deck for one-handed reach.
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        _tabButton(strings.t('shop_tab_all'), null),
                        const SizedBox(width: 6),
                        _tabButton(strings.t('shop_tab_drink'), ShopCategory.drink),
                        const SizedBox(width: 6),
                        _tabButton(strings.t('shop_tab_cup'), ShopCategory.cup),
                        const SizedBox(width: 6),
                        _tabButton(strings.t('shop_tab_tray'), ShopCategory.tray),
                        const SizedBox(width: 6),
                        _tabButton(strings.t('shop_tab_perk'), ShopCategory.perk),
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

  Widget _tabButton(String label, ShopCategory? cat) {
    final active = _filter == cat;
    return PressableButton(
      key: Key('shop_tab_${cat?.name ?? "all"}'),
      label: label,
      variant: active
          ? PressableButtonVariant.primary
          : PressableButtonVariant.neutral,
      compact: true,
      onPressed: () {
        context.read<AudioService?>()?.playUiPop();
        setState(() {
          _filter = cat;
        });
      },
    );
  }
}

class _ShopItemCard extends StatelessWidget {
  const _ShopItemCard({
    required this.item,
    required this.progress,
    required this.strings,
  });

  final ShopItemSpec item;
  final PlayerProgress progress;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final unlocked = progress.isUnlocked(item.category, item.id);
    final canBuy = progress.canPurchase(item);
    final equipped = _isEquipped();
    final starBlocked = !unlocked && progress.totalStars < item.requiredStars;

    final (IconData icon, Color swatch, String title, String subtitle) =
        _describeItem();

    return Container(
      key: Key('shop_item_${item.category.name}_${item.id}'),
      padding: const EdgeInsets.all(AppSpacing.sm + 2),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(
          color: equipped ? AppColors.coastalTealDark : AppColors.ink,
          width: equipped ? 3.0 : 2.2,
        ),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: swatch.withValues(alpha: 0.28),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.ink, width: 2.0),
            ),
            child: Icon(icon, color: AppColors.ink),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: AppTypography.cardTitle),
                Text(
                  subtitle,
                  style: AppTypography.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          PressableButton(
            key: Key('shop_action_${item.category.name}_${item.id}'),
            label: equipped
                ? strings.t('shop_equipped')
                : (unlocked
                      ? strings.t('shop_equip')
                      : (starBlocked
                            ? strings.t('shop_need_stars', <String, String>{
                                'stars': '${item.requiredStars}',
                              })
                            : strings.t('shop_buy', <String, String>{
                                'cost': '${item.costTips}',
                              }))),
            icon: equipped
                ? Icons.check_circle_rounded
                : (unlocked
                      ? Icons.touch_app_rounded
                      : (starBlocked ? Icons.lock_rounded : Icons.shopping_bag_rounded)),
            variant: equipped
                ? PressableButtonVariant.secondary
                : (unlocked || canBuy
                      ? PressableButtonVariant.primary
                      : PressableButtonVariant.neutral),
            compact: true,
            onPressed: unlocked
                ? (equipped ? null : () => _equipItem(context))
                : (canBuy
                      ? () {
                          final bought = progress.purchase(item);
                          if (bought) {
                            context.read<AudioService?>()?.playUiPop();
                            context.read<AnalyticsService?>()?.logPurchase(
                              itemId: item.id,
                              category: item.category.name,
                              costTips: item.costTips,
                            );
                            unawaited(
                              context.read<SaveService?>()?.autosaveImmediate(),
                            );
                            _equipItem(context);
                          }
                        }
                      : null),
          ),
        ],
      ),
    );
  }

  bool _isEquipped() => switch (item.category) {
    ShopCategory.drink => progress.selectedDrinkOverrideId == item.id,
    ShopCategory.cup =>
      progress.selectedCupOverride ==
          GlassShapeSpec.shapeFromId(item.id),
    ShopCategory.tray => progress.selectedTray.id == item.id,
    ShopCategory.perk => PerkSpec.forType(progress.selectedPerk).id == item.id,
  };

  void _equipItem(BuildContext context) {
    context.read<AudioService?>()?.playUiWhoosh();
    switch (item.category) {
      case ShopCategory.drink:
        progress.selectDrinkOverride(item.id);
      case ShopCategory.cup:
        progress.selectCupOverride(GlassShapeSpec.shapeFromId(item.id));
      case ShopCategory.tray:
        progress.selectTray(item.id);
      case ShopCategory.perk:
        progress.selectPerk(PerkSpec.typeFromId(item.id));
    }
  }

  (IconData, Color, String, String) _describeItem() {
    switch (item.category) {
      case ShopCategory.drink:
        final d = progress.catalog.drinkById(item.id);
        return (
          Icons.local_bar_rounded,
          Color(d.colorStops.last),
          d.name,
          d.flavorText,
        );
      case ShopCategory.cup:
        final c = progress.catalog.cupForShape(
          GlassShapeSpec.shapeFromId(item.id),
        );
        return (
          Icons.local_cafe_rounded,
          AppColors.coastalTeal,
          c.name,
          c.flavorText,
        );
      case ShopCategory.tray:
        final t = progress.catalog.trayById(item.id);
        return (
          Icons.view_agenda_rounded,
          Color(t.colorArgb),
          t.name,
          t.description,
        );
      case ShopCategory.perk:
        final p = PerkSpec.forType(PerkSpec.typeFromId(item.id));
        return (
          Icons.auto_awesome_rounded,
          AppColors.chaiGold,
          p.name,
          p.description,
        );
    }
  }
}
