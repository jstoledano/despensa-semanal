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

Future<InMemoryUserDataStore> _storeWithChickenPackage(
  WidgetTester tester, {
  String? packagePrice = '50',
}) async {
  final store = InMemoryUserDataStore();
  await tester.runAsync(() async {
    await store.replacePlan([
      RecipePlanItem(recipeId: 'chicken_with_purslane', batches: 6),
    ]);
    await store.savePurchasePresentation(
      PurchasePresentation(
        ingredientId: 'chicken',
        mode: PurchaseSaleMode.package,
        packageAmount: Decimal.fromInt(375),
        packagePriceMxn: packagePrice == null
            ? null
            : Decimal.parse(packagePrice),
      ),
    );
    if (packagePrice != null) {
      for (final entry in {
        'purslane': '0.01',
        'red_rice': '0.05',
        'oil': '0.1',
        'corn_tortilla': '0.5',
      }.entries) {
        await store.savePrice(
          IngredientPrice(
            ingredientId: entry.key,
            brand: 'Dato del usuario',
            unitPriceMxn: Decimal.parse(entry.value),
          ),
        );
      }
    }
  });
  return store;
}

void main() {
  testWidgets(
    'Compras muestra neto exacto, paquete, excedente y costo real; registrar suma excedente',
    (tester) async {
      _usePhoneViewport(tester);
      final catalog = await tester.runAsync(loadCatalog);
      final store = await _storeWithChickenPackage(tester);

      await tester.pumpWidget(
        DespensaSemanalApp(loader: () async => catalog!, store: store),
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Compras'));

      final card = find.byKey(const ValueKey('shopping_chicken'));
      await _reveal(tester, card);
      expect(
        find.descendant(of: card, matching: find.text('360 g')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('package_chicken')), findsOneWidget);
      expect(
        find.text('Paquete cerrado: 1 × 375 g (redondeo hacia arriba)'),
        findsOneWidget,
      );
      expect(find.text('Excedente: 15 g'), findsOneWidget);
      expect(
        find.text('\$50 MXN por paquete · Costo real \$50 MXN'),
        findsOneWidget,
      );

      await _tap(
        tester,
        find.byKey(const ValueKey('register_purchase_chicken')),
      );
      expect(find.textContaining('(incluye excedente)'), findsOneWidget);
      await tester.runAsync(() async {
        final movements = await store.readMovements();
        expect(inventoryBalanceFor('chicken', movements), Decimal.fromInt(375));
      });
      await _reveal(tester, card);
      expect(
        find.descendant(
          of: card,
          matching: find.text('Cubierto por inventario'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Resumen gráfico usa costo real y detalle de paquete', (
    tester,
  ) async {
    _usePhoneViewport(tester);
    final catalog = await tester.runAsync(loadCatalog);
    final store = await _storeWithChickenPackage(tester);

    await tester.pumpWidget(
      DespensaSemanalApp(loader: () async => catalog!, store: store),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Resumen'));

    expect(find.textContaining('Total: \$91.4 MXN'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('purchase_slice_chicken')));
    expect(
      find.textContaining(
        'Pollo: 360 g · 1 paquete de 375 g · Excedente 15 g · '
        '\$50 MXN · \$50 MXN por paquete',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Resumen marca total parcial si el paquete no tiene precio', (
    tester,
  ) async {
    _usePhoneViewport(tester);
    final catalog = await tester.runAsync(loadCatalog);
    final store = await _storeWithChickenPackage(tester, packagePrice: null);

    await tester.pumpWidget(
      DespensaSemanalApp(loader: () async => catalog!, store: store),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Resumen'));

    await _reveal(tester, find.byKey(const ValueKey('purchase_no_prices')));
    expect(find.text('Precios faltantes (5)'), findsOneWidget);
    final missing = find.byKey(const ValueKey('purchase_missing_chicken'));
    await _reveal(tester, missing);
    expect(
      find.descendant(
        of: missing,
        matching: find.text('1 paquete de 375 g · Excedente 15 g'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Total parcial: \$0 MXN'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ajustes guarda paquete cerrado y venta exacta explícitos', (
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

    await _tap(tester, find.byKey(const ValueKey('edit_price_chicken')));
    await _tap(tester, find.text('Paquete cerrado'));
    await tester.enterText(
      find.byKey(const ValueKey('package_amount_field')),
      '375',
    );
    await tester.enterText(
      find.byKey(const ValueKey('package_price_field')),
      '50',
    );
    await _tap(tester, find.text('Guardar'));

    await _reveal(tester, find.byKey(const ValueKey('price_tile_chicken')));
    expect(
      find.textContaining('Paquete de 375 g · \$50 MXN por paquete'),
      findsOneWidget,
    );

    await _tap(tester, find.byKey(const ValueKey('edit_price_egg')));
    await tester.enterText(
      find.byKey(const ValueKey('brand_field')),
      'Granja local',
    );
    await tester.enterText(find.byKey(const ValueKey('price_field')), '3');
    await _tap(tester, find.text('Guardar'));

    await tester.runAsync(() async {
      expect(await store.readPurchasePresentations(), [
        PurchasePresentation(
          ingredientId: 'chicken',
          mode: PurchaseSaleMode.package,
          packageAmount: Decimal.fromInt(375),
          packagePriceMxn: Decimal.fromInt(50),
        ),
        PurchasePresentation(ingredientId: 'egg', mode: PurchaseSaleMode.exact),
      ]);
      final prices = await store.readPrices();
      expect(
        prices.singleWhere((price) => price.ingredientId == 'egg').brand,
        'Granja local',
      );
    });
    expect(tester.takeException(), isNull);
  });
}
