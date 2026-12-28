import 'package:despensa_semanal/data/catalog/bundled_catalog.dart';
import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/data/local/catalog_repository.dart';
import 'package:despensa_semanal/data/local/local_database.dart';
import 'package:despensa_semanal/data/local/user_data_store.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/presentation/despensa_semanal_app.dart';
import 'package:drift/native.dart';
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
      200,
      scrollable: find.byType(Scrollable).last,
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

Future<({SeedCatalog catalog, DocumentaryCatalog documentary})> _seedDatabase(
  WidgetTester tester,
) async {
  final database = LocalDatabase(NativeDatabase.memory());
  addTearDown(database.close);
  final repository = CatalogRepository(database);
  expect(LocalDatabase.currentSchemaVersion, 7);
  final bundled = await tester.runAsync(
    () => repository.loadOrSeedBundledCatalog(
      loadBundledCatalog,
      bundledCatalogVersion: bundledCatalogVersion,
    ),
  );
  expect(bundled, isNotNull);
  final catalog = await tester.runAsync(repository.readStoredCatalog);
  final documentary = await tester.runAsync(
    repository.readStoredDocumentaryCatalog,
  );
  expect(catalog, isNotNull);
  expect(documentary, isNotNull);
  expect(documentary!.entityCount, 306);
  return (catalog: catalog!, documentary: documentary);
}

Future<void> _openCartera(WidgetTester tester) async {
  await _tap(tester, find.byKey(const ValueKey('open_cartera')));
  expect(tester.takeException(), isNull);
  expect(find.byKey(const ValueKey('cartera_result_count')), findsOneWidget);
  expect(find.text('Mostrando 306 de 306 fichas'), findsOneWidget);
}

void main() {
  testWidgets('Recetas y Cartera: búsqueda sin acentos, alias, filtros y ficha '
      'no operativa con datos reales', (tester) async {
    _useCompactViewport(tester);
    final seeded = await _seedDatabase(tester);
    final userStore = InMemoryUserDataStore();

    await tester.pumpWidget(
      DespensaSemanalApp(
        loader: () async => seeded.catalog,
        documentaryLoader: () async => seeded.documentary,
        store: userStore,
      ),
    );
    await tester.pumpAndSettle();

    final mainSearch = find.byKey(const ValueKey('recipes_search'));
    await _reveal(tester, mainSearch);
    await tester.enterText(mainSearch, 'atun');
    await tester.pumpAndSettle();
    expect(find.text('Ensalada de atún'), findsOneWidget);
    await tester.enterText(mainSearch, 'champinones');
    await tester.pumpAndSettle();
    expect(find.text('Omelette de champiñones'), findsOneWidget);
    await tester.enterText(mainSearch, '');
    await tester.pumpAndSettle();

    await _openCartera(tester);

    final carteraSearch = find.byKey(const ValueKey('cartera_search'));
    await tester.enterText(carteraSearch, 'albondigas');
    await tester.pumpAndSettle();
    expect(find.text('Albóndigas de pollo'), findsOneWidget);

    await _tap(
      tester,
      find.byKey(const ValueKey('cartera_card_dish:albondigas_de_pollo')),
    );
    expect(tester.takeException(), isNull);
    expect(
      find.textContaining('Estado documental: Solo documental'),
      findsOneWidget,
    );
    expect(find.textContaining('Sin versión calculable'), findsWidgets);
    await _reveal(tester, find.text('60 g'));
    expect(find.text('60 g'), findsOneWidget);
    expect(find.text('1/2 pieza'), findsOneWidget);
    await _reveal(
      tester,
      find.textContaining('documentado como «al gusto»').first,
    );
    expect(find.textContaining('documentado como «al gusto»'), findsWidgets);
    expect(find.textContaining('Página impresa: 25'), findsWidgets);
    expect(find.textContaining('to_taste'), findsNothing);
    expect(find.textContaining('occ-'), findsNothing);
    expect(find.textContaining('dish:'), findsNothing);
    expect(find.textContaining('ingredients.json'), findsNothing);

    await _tap(tester, find.byKey(const ValueKey('cartera_detail_back')));

    await tester.enterText(carteraSearch, 'ahogados');
    await tester.pumpAndSettle();
    expect(find.text('Huevo en salsa verde con nopales'), findsOneWidget);

    await tester.enterText(carteraSearch, '');
    await tester.pumpAndSettle();
    await _tap(
      tester,
      find.byKey(const ValueKey('cartera_filter_kind_beverage')),
    );
    expect(find.text('Mostrando 12 de 306 fichas'), findsOneWidget);
    await _tap(
      tester,
      find.byKey(const ValueKey('cartera_filter_availability_pending')),
    );
    expect(find.text('Mostrando 12 de 306 fichas'), findsOneWidget);
    await _tap(
      tester,
      find.byKey(const ValueKey('cartera_filter_availability_calculable')),
    );
    expect(find.text('Mostrando 0 de 306 fichas'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('cartera_filter_kind_dish')));
    expect(find.text('Mostrando 32 de 306 fichas'), findsOneWidget);
    await _tap(
      tester,
      find.byKey(const ValueKey('cartera_filter_kind_ingredient')),
    );
    expect(find.text('Mostrando 123 de 306 fichas'), findsOneWidget);
    await _tap(
      tester,
      find.byKey(const ValueKey('cartera_filter_kind_preparation')),
    );
    expect(find.text('Mostrando 13 de 306 fichas'), findsOneWidget);
    await _tap(
      tester,
      find.byKey(const ValueKey('cartera_filter_availability_pending')),
    );
    expect(find.text('Mostrando 8 de 306 fichas'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('cartera_filter_kind_all')));
    expect(find.text('Mostrando 138 de 306 fichas'), findsOneWidget);
    await _tap(
      tester,
      find.byKey(const ValueKey('cartera_filter_availability_all')),
    );
    expect(find.text('Mostrando 306 de 306 fichas'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Cartera: ficha operativa abre su receta y añade al plan sin duplicar',
    (tester) async {
      _useCompactViewport(tester);
      final seeded = await _seedDatabase(tester);
      final userStore = InMemoryUserDataStore();

      await tester.pumpWidget(
        DespensaSemanalApp(
          loader: () async => seeded.catalog,
          documentaryLoader: () async => seeded.documentary,
          store: userStore,
        ),
      );
      await tester.pumpAndSettle();

      await _openCartera(tester);
      await tester.enterText(
        find.byKey(const ValueKey('cartera_search')),
        'alambre',
      );
      await tester.pumpAndSettle();
      await _tap(
        tester,
        find.byKey(const ValueKey('cartera_card_dish:alambre_de_pollo')),
      );
      expect(tester.takeException(), isNull);
      expect(
        find.textContaining('Estado documental: Revisión pendiente'),
        findsOneWidget,
      );
      expect(find.textContaining('Con versión calculable'), findsOneWidget);
      await _reveal(tester, find.text('60 g'));
      expect(find.text('60 g'), findsOneWidget);
      expect(find.text('1/4 de taza'), findsOneWidget);
      expect(find.textContaining('Página impresa: 26'), findsWidgets);
      await _reveal(
        tester,
        find.textContaining('Revisión culinaria y del propietario pendiente'),
      );
      expect(
        find.textContaining('Revisión culinaria y del propietario pendiente'),
        findsOneWidget,
      );
      expect(find.textContaining('to_taste'), findsNothing);
      expect(find.textContaining('occ-'), findsNothing);
      expect(find.textContaining('dish:'), findsNothing);

      final recipe = seeded.catalog.recipes.firstWhere(
        (item) => item.id == 'dish_alambre_de_pollo',
      );
      await _tap(
        tester,
        find.byKey(const ValueKey('cartera_open_recipe_dish_alambre_de_pollo')),
      );
      final dialog = find.byKey(
        const ValueKey('cartera_recipe_dialog_dish_alambre_de_pollo'),
      );
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text(recipe.instructions)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.textContaining('Versión calculable del catálogo'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      await _tap(
        tester,
        find.byKey(const ValueKey('cartera_add_plan_dish_alambre_de_pollo')),
      );
      expect(find.text('Ya está en el plan'), findsOneWidget);
      var plan = await userStore.readPlan();
      expect(plan.length, 1);
      expect(plan.single.recipeId, 'dish_alambre_de_pollo');
      expect(plan.single.batches, 1);

      await tester.tap(find.text('Ya está en el plan'));
      await tester.pumpAndSettle();
      plan = await userStore.readPlan();
      expect(plan.length, 1);
      expect(plan.single.batches, 1);

      await _tap(tester, find.byKey(const ValueKey('cartera_detail_back')));
      expect(
        find.byKey(const ValueKey('cartera_card_dish:alambre_de_pollo')),
        findsOneWidget,
      );
      expect(find.text('En el plan'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
