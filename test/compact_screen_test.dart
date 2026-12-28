import 'package:despensa_semanal/data/local/preparation_store.dart';
import 'package:despensa_semanal/data/local/user_data_store.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/presentation/despensa_semanal_app.dart';
import 'package:despensa_semanal/presentation/home/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _useCompactViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 568);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _reveal(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('320x568 navega secciones y diálogos sin desbordes', (
    tester,
  ) async {
    _useCompactViewport(tester);
    final catalog = await tester.runAsync(loadCatalog);
    final userStore = InMemoryUserDataStore();
    final preparationStore = InMemoryPreparationStore(userStore);
    await tester.runAsync(() async {
      await userStore.replacePlan([
        RecipePlanItem(recipeId: 'chicken_with_purslane', batches: 6),
        RecipePlanItem(recipeId: 'mexican_eggs', batches: 2),
      ]);
      await userStore.savePurchasePresentation(
        PurchasePresentation(
          ingredientId: 'chicken',
          mode: PurchaseSaleMode.package,
          packageAmount: Decimal.fromInt(375),
          packagePriceMxn: Decimal.fromInt(50),
        ),
      );
      await userStore.savePrice(
        IngredientPrice(
          ingredientId: 'egg',
          brand: 'Local',
          unitPriceMxn: Decimal.fromInt(5),
        ),
      );
      await userStore.saveBudgetMxn(Decimal.fromInt(120));
      for (final ingredient in catalog!.ingredients) {
        await userStore.addMovement(
          InventoryMovement(
            ingredientId: ingredient.id,
            kind: InventoryMovementKind.entry,
            quantity: Decimal.fromInt(1000),
          ),
        );
      }
      final recipe = catalog!.recipes.firstWhere(
        (item) => item.id == 'mexican_eggs',
      );
      await preparationStore.cookFromPlan(
        recipe: recipe,
        batches: 2,
        cookedAt: DateTime.now(),
        location: BatchLocation.fridge,
      );
      await preparationStore.assignPortions(
        batchId: 1,
        date: DateTime.now().add(const Duration(days: 1)),
        mealLabel: 'Comida',
        portions: Decimal.fromInt(1),
        diners: 2,
      );
    });

    await tester.pumpWidget(
      DespensaSemanalApp(
        loader: () async => catalog!,
        store: userStore,
        preparationStore: preparationStore,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await _tap(tester, find.text('Pollo con verdolagas'));
    expect(tester.takeException(), isNull);
    await _reveal(
      tester,
      find.byKey(const ValueKey('create_variant_chicken_with_purslane')),
    );
    await tester.tap(
      find.byKey(const ValueKey('create_variant_chicken_with_purslane')),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    await _tap(tester, find.text('Resumen'));
    await _reveal(tester, find.byKey(const ValueKey('optimizer_section')));
    expect(tester.takeException(), isNull, reason: 'Resumen 320x568');

    await _tap(tester, find.text('Compras'));
    expect(tester.takeException(), isNull);

    await _tap(tester, find.text('Mi cocina'));
    await _tap(tester, find.text('Calendario'));
    await _tap(tester, find.text('Inventario'));
    await _tap(tester, find.byKey(const ValueKey('movement_egg')));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Lotes'));
    expect(tester.takeException(), isNull);

    await _tap(tester, find.text('Ajustes'));
    await _tap(tester, find.byKey(const ValueKey('edit_priorities')));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const ValueKey('edit_vetoed')));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const ValueKey('edit_price_chicken')));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Paquete cerrado'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
