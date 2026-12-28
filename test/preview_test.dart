import 'dart:io';

import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/presentation/home/home_screen.dart';
import 'package:despensa_semanal/domain/shopping.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('suma aceite compartido sin mezclar aceite de oliva', () async {
    final c = SeedCatalog.fromJsonStrings(
      ingredientsSource: File('test/fixtures/catalog_v1/ingredients.json')
          .readAsStringSync(),
      recipesSource: File('test/fixtures/catalog_v1/recipes.json')
          .readAsStringSync(),
    );
    final result = totals({for (final r in c.recipes) r: 2});
    expect(result['oil'].toString(), '40');
    expect(result['olive_oil'].toString(), '10');
    expect(result['corn_tortilla'].toString(), '12');
    expect(() => totals({c.recipes.first: -1}), throwsArgumentError);
  });
  testWidgets('busca, añade, escala y marca una compra', (t) async {
    final catalog = await t.runAsync(loadCatalog);
    await t.pumpWidget(
      MaterialApp(home: HomeScreen(loader: () async => catalog!)),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), 'tomate');
    await t.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.text('Huevos a la mexicana'));
    expect(find.textContaining('Añadir a compras · 1 ración'), findsOneWidget);
    await tap(find.textContaining('Añadir a compras'));
    expect(find.textContaining('En compras · 1 ración'), findsOneWidget);
    await tap(find.byTooltip('Aumentar raciones'));
    expect(find.textContaining('En compras · 2 raciones'), findsOneWidget);
    await tap(find.text('Compras'));
    expect(find.text('4 piezas'), findsOneWidget);
    await tap(find.text('Aceite'));
    expect(find.textContaining('1 de 3'), findsOneWidget);
  });
  testWidgets(
    'móvil: scroll, reciclado y retorno conservan lista y selección',
    (t) async {
      t.view.physicalSize = const Size(1080, 1920);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final catalog = await t.runAsync(loadCatalog);
      await t.pumpWidget(
        MaterialApp(home: HomeScreen(loader: () async => catalog!)),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      final names = catalog!.recipes.map((r) => r.name).toList();
      await tap(find.text(names[0]));
      await tap(find.text(names[1]));
      await tap(find.text(names[2]));
      final list = find.byType(ListView);
      await t.drag(list, const Offset(0, -1400));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.drag(list, const Offset(0, 1400));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      await tap(find.textContaining('Añadir a compras').first);
      await tap(find.byTooltip('Aumentar raciones'));
      expect(find.textContaining('En compras ·'), findsOneWidget);

      await tap(find.text('Compras'));
      expect(find.textContaining('0 de '), findsOneWidget);
      await tap(find.byType(CheckboxListTile).first);
      expect(find.textContaining('1 de '), findsOneWidget);

      await tap(find.text('Recetas'));
      expect(find.textContaining('En compras ·'), findsOneWidget);
      await t.drag(list, const Offset(0, -1400));
      await t.pumpAndSettle();
      await t.drag(list, const Offset(0, 1400));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.textContaining('En compras ·'), findsOneWidget);

      await t.scrollUntilVisible(
        find.text(names[0]),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await tap(find.text(names[0]));
      await tap(find.text(names[0]));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('ayuda de compras y medidas en móvil', (t) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final catalog = await t.runAsync(loadCatalog);
    await t.pumpWidget(
      MaterialApp(home: HomeScreen(loader: () async => catalog!)),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Compras'));
    await t.pumpAndSettle();
    expect(find.text('Marca lo que ya compraste.'), findsOneWidget);
    await t.tap(find.text('Medidas'));
    await t.pumpAndSettle();
    expect(find.textContaining('volumen, no peso'), findsOneWidget);
    expect(
      find.textContaining('No se muestran equivalencias en gramos'),
      findsOneWidget,
    );
    expect(find.text('1 taza = 240 ml'), findsOneWidget);
    expect(find.text('1 cucharada = 15 ml'), findsOneWidget);
    expect(find.text('1 cucharadita = 5 ml'), findsOneWidget);
    expect(
      find.textContaining(
        '200 ml de lechuga rebanada = ¾ de taza + 1 cucharada + 1 cucharadita',
      ),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
    await t.tap(find.text('Cerrar'));
    await t.pumpAndSettle();
  });
  testWidgets('lechuga rebanada muestra tazas y escala con raciones', (
    t,
  ) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final catalog = await t.runAsync(loadCatalog);
    await t.pumpWidget(
      MaterialApp(home: HomeScreen(loader: () async => catalog!)),
    );
    await t.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await t.enterText(find.byType(TextFormField), 'atún');
    await t.pumpAndSettle();
    await tap(find.text('Ensalada de atún'));
    expect(
      find.textContaining('720 ml = 3 tazas de lechuga rebanada'),
      findsOneWidget,
    );
    await tap(find.textContaining('Añadir a compras'));
    await tap(find.byTooltip('Aumentar raciones'));
    expect(
      find.textContaining('1440 ml = 6 tazas de lechuga rebanada'),
      findsOneWidget,
    );
    await tap(find.text('Compras'));
    expect(
      find.textContaining('1440 ml = 6 tazas de lechuga rebanada'),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });
}
