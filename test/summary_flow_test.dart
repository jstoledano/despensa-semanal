import 'package:despensa_semanal/data/local/preparation_store.dart';
import 'package:despensa_semanal/data/local/user_data_store.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/presentation/despensa_semanal_app.dart';
import 'package:despensa_semanal/presentation/home/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _usePhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 640);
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
  testWidgets('Resumen a 360x640 con gráficos interactivos y datos parciales', (
    tester,
  ) async {
    _usePhoneViewport(tester);
    final semantics = tester.ensureSemantics();

    final catalog = await tester.runAsync(loadCatalog);
    final userStore = InMemoryUserDataStore();
    final preparationStore = InMemoryPreparationStore(userStore);
    final today = DateTime.now();
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final isoTomorrow = formatIsoDate(tomorrow);

    await tester.runAsync(() async {
      await userStore.replacePlan([
        RecipePlanItem(recipeId: 'mexican_eggs', batches: 3),
      ]);
      for (final entry in {
        'egg': 4,
        'tomato': 2,
        'oil': 10,
        'lettuce': 720,
      }.entries) {
        await userStore.addMovement(
          InventoryMovement(
            ingredientId: entry.key,
            kind: InventoryMovementKind.entry,
            quantity: Decimal.fromInt(entry.value),
          ),
        );
      }
      await userStore.savePrice(
        IngredientPrice(
          ingredientId: 'egg',
          brand: 'Local',
          unitPriceMxn: Decimal.fromInt(5),
        ),
      );
      await userStore.savePrice(
        IngredientPrice(
          ingredientId: 'tomato',
          brand: 'Local',
          unitPriceMxn: Decimal.fromInt(3),
        ),
      );
      await userStore.saveBudgetMxn(Decimal.fromInt(40));
      final recipe = catalog!.recipes.firstWhere(
        (item) => item.id == 'mexican_eggs',
      );
      await preparationStore.cookFromPlan(
        recipe: recipe,
        batches: 2,
        cookedAt: today,
        location: BatchLocation.fridge,
      );
      await preparationStore.assignPortions(
        batchId: 1,
        date: tomorrow,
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
    final planBefore = await tester.runAsync(userStore.readPlan);

    await _tap(tester, find.text('Resumen'));
    expect(find.byKey(const ValueKey('summary_section')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Ilustración de una canasta')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('Gráfico circular de compras en MXN')),
      findsOneWidget,
    );
    expect(await tester.runAsync(userStore.readPlan), planBefore);

    expect(find.text('Compras y presupuesto'), findsOneWidget);
    expect(find.textContaining('Total parcial: \$13 MXN'), findsOneWidget);
    expect(find.textContaining('Presupuesto: \$40 MXN'), findsOneWidget);
    expect(find.text('Precios faltantes (1)'), findsOneWidget);
    expect(find.byKey(const ValueKey('purchase_missing_oil')), findsOneWidget);
    expect(find.byKey(const ValueKey('purchase_slice_tomato')), findsOneWidget);

    await _tap(tester, find.byKey(const ValueKey('purchase_slice_tomato')));
    expect(find.textContaining('Jitomate: 1 pieza · \$3 MXN'), findsOneWidget);
    await _reveal(tester, find.byKey(const ValueKey('purchase_donut')));
    final donutCenter = tester.getCenter(
      find.byKey(const ValueKey('purchase_donut')),
    );
    await tester.tapAt(donutCenter + const Offset(0, -55));
    await tester.pumpAndSettle();
    expect(find.textContaining('Huevo: 2 piezas · \$10 MXN'), findsOneWidget);
    expect(
      find.text('Presupuesto sin evaluar: faltan precios.'),
      findsOneWidget,
    );
    await _tap(tester, find.byKey(const ValueKey('budget_chart')));
    expect(
      find.textContaining('El total en MXN es parcial porque faltan precios'),
      findsOneWidget,
    );

    await _tap(tester, find.byKey(const ValueKey('portion_row_1')));
    expect(
      find.textContaining('Seleccionado: Huevos a la mexicana · Lote #1'),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Libres: 1 porción · Reservadas: 1 porción · Total: 2 porciones',
      ),
      findsOneWidget,
    );

    final dayHeader = find.byKey(
      ValueKey('consumption_day_header_$isoTomorrow'),
    );
    await _tap(tester, dayHeader);
    expect(find.textContaining('Día seleccionado: Mañana · '), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('consumption_assignment_1')),
        matching: find.textContaining(
          '1 porción · Comida · 2 comensales · Reservada',
        ),
      ),
      findsOneWidget,
    );

    final tunaSuggestion = find.byKey(
      const ValueKey('recipe_suggestion_tuna_salad'),
    );
    await _reveal(tester, tunaSuggestion);
    expect(
      find.descendant(
        of: tunaSuggestion,
        matching: find.text('Con existencias: Lechuga (720 ml).'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: tunaSuggestion,
        matching: find.text('Faltan: Atún (30 g), Aceite de oliva (5 ml).'),
      ),
      findsOneWidget,
    );
    await _reveal(tester, find.byKey(const ValueKey('leftover_suggestion_1')));
    expect(
      find.textContaining('Tiene 1 porción libre en Refrigerador.'),
      findsOneWidget,
    );
    expect(await tester.runAsync(userStore.readPlan), planBefore);

    await _tap(tester, find.byKey(const ValueKey('open_kitchen_leftover_1')));
    expect(find.text('Cocinar recetas del plan'), findsOneWidget);

    await _tap(tester, find.text('Resumen'));
    await _tap(
      tester,
      find.byKey(const ValueKey('accept_suggestion_tuna_salad')),
    );
    final planAfter = await tester.runAsync(userStore.readPlan);
    expect(
      planAfter!.any(
        (item) => item.recipeId == 'tuna_salad' && item.batches == 1,
      ),
      isTrue,
    );
    semantics.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Resumen a 360x640 muestra estados vacíos útiles', (
    tester,
  ) async {
    _usePhoneViewport(tester);
    final catalog = await tester.runAsync(loadCatalog);
    await tester.pumpWidget(DespensaSemanalApp(loader: () async => catalog!));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Resumen'));

    await _reveal(tester, find.byKey(const ValueKey('purchase_empty')));
    expect(find.textContaining('No hay compras pendientes.'), findsOneWidget);
    await _reveal(tester, find.byKey(const ValueKey('portion_empty')));
    expect(
      find.textContaining('Aún no hay lotes preparados con existencias.'),
      findsOneWidget,
    );
    await _reveal(tester, find.byKey(const ValueKey('calendar_empty')));
    expect(
      find.textContaining('No hay consumos reservados próximos.'),
      findsOneWidget,
    );
    await _reveal(
      tester,
      find.byKey(const ValueKey('pantry_suggestions_empty')),
    );
    expect(
      find.textContaining('No hay ingredientes disponibles en inventario'),
      findsOneWidget,
    );
    await _reveal(
      tester,
      find.byKey(const ValueKey('leftover_suggestions_empty')),
    );
    expect(
      find.textContaining('No hay porciones libres de lotes preparados'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Resumen parcial sin precios ni presupuesto no suma montos', (
    tester,
  ) async {
    _usePhoneViewport(tester);
    final catalog = await tester.runAsync(loadCatalog);
    final userStore = InMemoryUserDataStore();
    await tester.runAsync(() async {
      await userStore.replacePlan([
        RecipePlanItem(recipeId: 'mexican_eggs', batches: 1),
      ]);
    });
    await tester.pumpWidget(
      DespensaSemanalApp(loader: () async => catalog!, store: userStore),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Resumen'));

    await _reveal(tester, find.byKey(const ValueKey('purchase_no_prices')));
    expect(
      find.textContaining('Aún no hay precios registrados'),
      findsOneWidget,
    );
    expect(find.text('Precios faltantes (3)'), findsOneWidget);
    expect(find.byKey(const ValueKey('purchase_missing_egg')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('purchase_missing_tomato')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('purchase_missing_oil')), findsOneWidget);
    await _reveal(tester, find.byKey(const ValueKey('budget_unset')));
    expect(find.textContaining('Presupuesto: no configurado'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
