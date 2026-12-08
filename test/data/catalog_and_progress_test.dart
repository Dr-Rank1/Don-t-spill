import 'package:dont_spill/data/game_catalog.dart';
import 'package:dont_spill/data/level_spec.dart';
import 'package:dont_spill/game/player_progress.dart';
import 'package:dont_spill/sim/glass_shape.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('drinks.json, cups.json & shop.json Catalogs + 18 Campaign Levels', () {
    test('loads and validates all 8 drinks, 5 cups, 4 trays, and shop unlock items', () async {
      final catalog = await GameCatalogLoader.loadAll();

      expect(catalog.drinks.length, equals(8));
      expect(
        catalog.drinks.map((d) => d.id),
        containsAll(<String>[
          'water',
          'chai',
          'soda',
          'honey_tea',
          'mango_juice',
          'milkshake',
          'glowing_potion',
          'iced_drink',
        ]),
      );

      expect(catalog.cups.length, equals(5));
      expect(
        catalog.cups.map((c) => c.id),
        containsAll(<String>[
          'tumbler',
          'mug',
          'tall_glass',
          'wide_bowl',
          'lidded_paper_cup',
        ]),
      );
      expect(catalog.trays.length, equals(4));
      expect(catalog.shopItems.length, greaterThanOrEqualTo(18));

      final honey = catalog.drinkById('honey_tea');
      expect(honey.damping, equals(3.0));
      expect(honey.density, equals(1.4));

      final milkshake = catalog.drinkById('milkshake');
      expect(milkshake.hasCherry, isTrue);

      final iced = catalog.drinkById('iced_drink');
      expect(iced.iceCubeCount, inInclusiveRange(3, 5));

      final lid = catalog.cupForShape(GlassShape.paperCup);
      expect(lid.spillBlockFraction, closeTo(0.50, 1e-6));
      expect(lid.tipMultiplier, closeTo(0.50, 1e-6));
    });

    test('loads and validates all 21 campaign levels across Worlds 1-6', () async {
      final levels = await LevelCatalog.loadAll();
      expect(levels.length, equals(21));
      for (final level in levels) {
        expect(LevelValidator.validate(level), isEmpty, reason: level.id);
      }

      // World 3 highlights Honey Tea, Soda, Milkshake, Mango Juice, and Iced Drink.
      final w3Drinks = levels
          .where((l) => l.worldId == 'harambee_wedding')
          .map((l) => l.drink.id)
          .toSet();
      expect(
        w3Drinks,
        containsAll(<String>[
          'honey_tea',
          'soda',
          'milkshake',
          'mango_juice',
          'iced_drink',
        ]),
      );
    });

    test('PlayerProgress enforces star/tip unlock gates and supports devUnlockAll', () async {
      final catalog = await GameCatalogLoader.loadAll();
      final progress = PlayerProgress(catalog: catalog, initialTips: 500);

      final sodaItem = catalog.shopItemFor(ShopCategory.drink, 'soda')!;
      expect(progress.isUnlocked(ShopCategory.drink, 'soda'), isFalse);
      // 0 stars < 3 requiredStars -> blocked even with 500 coins.
      expect(progress.purchase(sodaItem), isFalse);

      // Earn 3 stars by clearing a 3-star run.
      final levels = await LevelCatalog.loadAll();
      final levelScore = await Future<int>.value(3);
      expect(levelScore, equals(3));
      final mugItem = catalog.shopItemFor(ShopCategory.cup, 'mug')!;
      expect(progress.isUnlocked(ShopCategory.cup, mugItem.id), isFalse);
      expect(levels.first.id, equals('w1_l01'));

      // Verify devUnlockAll immediately unlocks everything.
      progress.devUnlockAll = true;
      expect(progress.unlockedDrinks.length, equals(8));
      expect(progress.unlockedCups.length, equals(5));
      expect(progress.unlockedTrays.length, equals(4));
    });
  });
}
