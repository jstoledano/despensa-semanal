import 'package:despensa_optimizer/despensa_optimizer.dart';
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

Future<InMemoryUserDataStore> _storeWithPlan(WidgetTester tester) async {
  final store = InMemoryUserDataStore();
  await tester.runAsync(() async {
    await store.replacePlan([
      RecipePlanItem(recipeId: 'tuna_salad', batches: 1),
    ]);
    for (final entry in {
      'tuna': '1',
      'lettuce': '0.01',
      'olive_oil': '0.1',
      'egg': '2',
      'tomato': '1',
      'oil': '0.1',
    }.entries) {
      await store.savePrice(
        IngredientPrice(
          ingredientId: entry.key,
          brand: 'Prueba',
          unitPriceMxn: Decimal.parse(entry.value),
        ),
      );
    }
  });
  return store;
}

void main() {
  testWidgets(
    'muestra propuesta con antes/después y aplica solo al confirmar',
    (tester) async {
      _usePhoneViewport(tester);
      final catalog = await tester.runAsync(loadCatalog);
      final store = await _storeWithPlan(tester);

      await tester.pumpWidget(
        DespensaSemanalApp(loader: () async => catalog!, store: store),
      );
      await tester.pumpAndSettle();
      final planBefore = await tester.runAsync(store.readPlan);

      await _tap(tester, find.text('Resumen'));
      final section = find.byKey(const ValueKey('optimizer_section'));
      await _reveal(tester, section);
      expect(find.text('Optimizador offline'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('optimizer_current_metrics')),
        findsOneWidget,
      );
      final proposalKey = const ValueKey(
        'optimizer_proposal_replace:tuna_salad:mexican_eggs',
      );
      await _reveal(tester, find.byKey(proposalKey));
      final proposal = find.byKey(proposalKey);
      expect(
        find.descendant(
          of: proposal,
          matching: find.text(
            'Sustituye 1 lote de Ensalada de atún por 1 lote de Huevos a la '
            'mexicana',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: proposal,
          matching: find.textContaining('Antes: Costo'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: proposal,
          matching: find.textContaining('Después: Costo'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: proposal,
          matching: find.textContaining('Mejora: Gasto estimado'),
        ),
        findsOneWidget,
      );
      expect(await tester.runAsync(store.readPlan), planBefore);

      await _tap(
        tester,
        find.byKey(
          const ValueKey('optimizer_accept_replace:tuna_salad:mexican_eggs'),
        ),
      );
      expect(
        find.byKey(const ValueKey('optimizer_confirm_dialog')),
        findsOneWidget,
      );
      expect(await tester.runAsync(store.readPlan), planBefore);
      await tester.tap(find.byKey(const ValueKey('optimizer_cancel_apply')));
      await tester.pumpAndSettle();
      expect(await tester.runAsync(store.readPlan), planBefore);

      await _tap(
        tester,
        find.byKey(
          const ValueKey('optimizer_accept_replace:tuna_salad:mexican_eggs'),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('optimizer_confirm_apply')));
      await tester.pumpAndSettle();
      expect(await tester.runAsync(store.readPlan), [
        RecipePlanItem(recipeId: 'mexican_eggs', batches: 1),
      ]);
      expect(find.text('Cambio aplicado al plan.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('descartar una propuesta no modifica el plan', (tester) async {
    _usePhoneViewport(tester);
    final catalog = await tester.runAsync(loadCatalog);
    final store = await _storeWithPlan(tester);

    await tester.pumpWidget(
      DespensaSemanalApp(loader: () async => catalog!, store: store),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Resumen'));
    await _reveal(tester, find.byKey(const ValueKey('optimizer_section')));
    await _tap(
      tester,
      find.byKey(
        const ValueKey('optimizer_discard_replace:tuna_salad:mexican_eggs'),
      ),
    );
    expect(
      find.byKey(
        const ValueKey('optimizer_proposal_replace:tuna_salad:mexican_eggs'),
      ),
      findsNothing,
    );
    expect(await tester.runAsync(store.readPlan), [
      RecipePlanItem(recipeId: 'tuna_salad', batches: 1),
    ]);
  });

  testWidgets('Ajustes persiste prioridades, vetos y comensales', (
    tester,
  ) async {
    _usePhoneViewport(tester);
    final catalog = await tester.runAsync(loadCatalog);
    final store = InMemoryUserDataStore();

    await tester.pumpWidget(
      DespensaSemanalApp(loader: () async => catalog!, store: store),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Ajustes'));

    await _tap(tester, find.byKey(const ValueKey('edit_priorities')));
    for (var i = 0; i < 3; i++) {
      await tester.tap(
        find.byKey(const ValueKey('priority_up_ingredients_to_buy')),
      );
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const ValueKey('save_priorities')));
    await tester.pumpAndSettle();

    await _tap(tester, find.byKey(const ValueKey('edit_vetoed')));
    await tester.tap(find.byKey(const ValueKey('ingredient_option_oil')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save_ingredient_set')));
    await tester.pumpAndSettle();

    await _tap(tester, find.byKey(const ValueKey('edit_default_diners')));
    await tester.enterText(
      find.byKey(const ValueKey('default_diners_field')),
      '3',
    );
    await tester.tap(find.byKey(const ValueKey('save_default_diners')));
    await tester.pumpAndSettle();

    final saved = await tester.runAsync(store.readPreferences);
    expect(saved!.priorityOrder.first, OptimizationPriority.ingredientsToBuy);
    expect(saved.vetoedIngredientIds, {'oil'});
    expect(saved.defaultDiners, 3);
    expect(find.text('3'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('vetoed_tile')),
        matching: find.text('Aceite'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
