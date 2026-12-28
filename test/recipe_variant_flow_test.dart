import 'package:despensa_semanal/data/local/preparation_store.dart';
import 'package:despensa_semanal/data/local/user_data_store.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/presentation/home/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'crea variante manual, la planifica aparte y la usa en compras y cocina',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final catalog = await tester.runAsync(loadCatalog);
      final userStore = InMemoryUserDataStore();
      await tester.runAsync(() async {
        for (final entry in {'egg_whites': 3, 'tomato': 1, 'oil': 5}.entries) {
          await userStore.addMovement(
            InventoryMovement(
              ingredientId: entry.key,
              kind: InventoryMovementKind.entry,
              quantity: Decimal.fromInt(entry.value),
            ),
          );
        }
      });
      final preparationStore = InMemoryPreparationStore(userStore);

      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            loader: () async => catalog!,
            store: userStore,
            preparationStore: preparationStore,
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Huevos a la mexicana'));
      await tap(find.byKey(const ValueKey('create_variant_mexican_eggs')));
      expect(
        find.textContaining('no hay equivalencia culinaria verificada'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey('variant_name')),
        'Huevos con claras',
      );
      await tap(find.byKey(const ValueKey('variant_target_egg')));
      await tester.scrollUntilVisible(
        find.text('Claras de huevo (piezas)'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Claras de huevo (piezas)').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('Cantidad exacta en piezas'), findsOneWidget);
      expect(
        find.textContaining('Unidad explícita de Claras de huevo'),
        findsOneWidget,
      );
      final quantityField = tester.widget<TextField>(
        find.byKey(const ValueKey('variant_quantity_egg')),
      );
      expect(quantityField.controller!.text, isEmpty);
      await tester.enterText(
        find.byKey(const ValueKey('variant_quantity_egg')),
        '3',
      );
      await tap(find.text('Guardar variante'));

      expect(find.text('Huevos con claras'), findsOneWidget);
      final originalCard = find.byKey(const ValueKey('mexican_eggs'));
      final variantCard = find.byKey(const ValueKey('variant_mexican_eggs_1'));
      expect(originalCard, findsOneWidget);
      expect(variantCard, findsOneWidget);

      Finder originalAdd = find.descendant(
        of: originalCard,
        matching: find.textContaining('Añadir a compras'),
      );
      if (originalAdd.evaluate().isEmpty) {
        await tap(find.text('Huevos a la mexicana'));
        originalAdd = find.descendant(
          of: originalCard,
          matching: find.textContaining('Añadir a compras'),
        );
      }
      await tap(originalAdd);
      expect(
        find.descendant(of: originalCard, matching: find.text('Raciones: 1')),
        findsOneWidget,
      );

      Finder variantAdd = find.descendant(
        of: variantCard,
        matching: find.textContaining('Añadir a compras'),
      );
      if (variantAdd.evaluate().isEmpty) {
        await tap(find.text('Huevos con claras'));
        variantAdd = find.descendant(
          of: variantCard,
          matching: find.textContaining('Añadir a compras'),
        );
      }
      await tap(variantAdd);
      await tap(
        find.descendant(
          of: variantCard,
          matching: find.byTooltip('Aumentar raciones'),
        ),
      );

      expect(
        find.descendant(of: variantCard, matching: find.text('Raciones: 2')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: variantCard, matching: find.text('6 piezas')),
        findsOneWidget,
      );

      await tester.runAsync(() async {
        expect(await userStore.readPlan(), [
          RecipePlanItem(recipeId: 'mexican_eggs', batches: 1),
          RecipePlanItem(recipeId: 'variant_mexican_eggs_1', batches: 2),
        ]);
        final variants = await userStore.readVariants();
        expect(variants.single.name, 'Huevos con claras');
        expect(variants.single.replacements.single.sourceIngredientId, 'egg');
        expect(
          variants.single.replacements.single.targetIngredientId,
          'egg_whites',
        );
        expect(
          variants.single.replacements.single.quantity.amount,
          Decimal.fromInt(3),
        );
        expect(
          variants.single.replacements.single.quantity.unit,
          CanonicalUnit.piece,
        );
      });

      await tap(find.text('Compras'));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('shopping_egg')),
          matching: find.text('2 piezas'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('shopping_egg_whites')),
          matching: find.textContaining('Necesario 6 piezas'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('shopping_tomato')),
          matching: find.textContaining('Necesario 3 piezas'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('shopping_oil')),
          matching: find.textContaining('Necesario 15 ml'),
        ),
        findsOneWidget,
      );
      await tap(find.byKey(const ValueKey('register_purchase_egg')));

      await tap(find.text('Mi cocina'));
      expect(
        find.byKey(const ValueKey('plan_recipe_mexican_eggs')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('plan_recipe_variant_mexican_eggs_1')),
        findsOneWidget,
      );
      expect(find.textContaining('Huevos con claras'), findsOneWidget);

      await tap(find.byKey(const ValueKey('cook_variant_mexican_eggs_1')));
      await tester.enterText(
        find.byKey(const ValueKey('cook_date')),
        '2026-12-28',
      );
      await tester.tap(find.text('Cocinar lote'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('batch_1')), findsOneWidget);
      expect(
        find.textContaining('Huevos con claras · Lote #1'),
        findsOneWidget,
      );

      await tester.runAsync(() async {
        expect(await userStore.readPlan(), [
          RecipePlanItem(recipeId: 'mexican_eggs', batches: 1),
          RecipePlanItem(recipeId: 'variant_mexican_eggs_1', batches: 1),
        ]);
        final balances = inventoryBalances(await userStore.readMovements());
        expect(balances['egg'], Decimal.fromInt(2));
        expect(balances['egg_whites'], Decimal.fromInt(0));
        expect(balances['tomato'], Decimal.fromInt(0));
        expect(balances['oil'], Decimal.fromInt(0));
        final snapshot = await preparationStore.readPreparation();
        expect(snapshot.batches.single.recipeId, 'variant_mexican_eggs_1');
        expect(snapshot.batches.single.initialPortions, Decimal.fromInt(1));
      });
      expect(tester.takeException(), isNull);
    },
  );
}
