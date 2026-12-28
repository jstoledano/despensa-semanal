import 'dart:io';

import 'package:despensa_semanal/data/local/local_database.dart';
import 'package:despensa_semanal/data/local/user_data_repository.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

PurchasePresentation _package(
  String ingredientId, {
  String? amount = '375',
  String? price,
}) {
  return PurchasePresentation(
    ingredientId: ingredientId,
    mode: PurchaseSaleMode.package,
    packageAmount: amount == null ? null : Decimal.parse(amount),
    packagePriceMxn: price == null ? null : Decimal.parse(price),
  );
}

void main() {
  test(
    'persiste presentaciones y conserva precios, plan e inventario al reabrir',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'despensa_semanal_presentations_',
      );
      try {
        final file = File('${directory.path}/despensa_semanal.sqlite');
        final database = LocalDatabase(NativeDatabase(file));
        final repository = UserDataRepository(database);

        await repository.replacePlan([
          RecipePlanItem(recipeId: 'chicken_with_purslane', batches: 6),
        ]);
        await repository.addMovement(
          InventoryMovement(
            ingredientId: 'chicken',
            kind: InventoryMovementKind.entry,
            quantity: Decimal.fromInt(100),
          ),
        );
        await repository.savePrice(
          IngredientPrice(
            ingredientId: 'chicken',
            brand: 'Mercado',
            unitPriceMxn: Decimal.parse('0.05'),
          ),
        );
        final package = _package('chicken', amount: '375', price: '50');
        final exact = PurchasePresentation(
          ingredientId: 'egg',
          mode: PurchaseSaleMode.exact,
        );
        final missingPrice = _package('tuna', amount: '200');
        await repository.savePurchasePresentation(package);
        await repository.savePurchasePresentation(exact);
        await repository.savePurchasePresentation(missingPrice);
        await database.close();

        final reopened = LocalDatabase(NativeDatabase(file));
        addTearDown(reopened.close);
        final restored = UserDataRepository(reopened);

        expect(await restored.readPurchasePresentations(), [
          package,
          exact,
          missingPrice,
        ]);
        expect(await restored.readPlan(), [
          RecipePlanItem(recipeId: 'chicken_with_purslane', batches: 6),
        ]);
        expect(
          inventoryBalances(await restored.readMovements())['chicken'],
          Decimal.fromInt(100),
        );
        expect((await restored.readPrices()).single.brand, 'Mercado');
      } finally {
        directory.deleteSync(recursive: true);
      }
    },
  );

  test(
    'registrar compra con paquete incorpora excedente al inventario',
    () async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = UserDataRepository(database);

      await repository.savePurchasePresentation(
        _package('chicken', amount: '375', price: '50'),
      );
      await repository.setShoppingMark('chicken', marked: true);
      final movement = await repository.registerPurchase(
        ingredientId: 'chicken',
        requiredAmount: Decimal.fromInt(360),
      );
      expect(movement, isNotNull);
      expect(movement!.quantity, Decimal.fromInt(375));
      expect(await repository.readShoppingMarks(), isEmpty);
      var movements = await repository.readMovements();
      expect(inventoryBalanceFor('chicken', movements), Decimal.fromInt(375));

      final covered = await repository.registerPurchase(
        ingredientId: 'chicken',
        requiredAmount: Decimal.fromInt(360),
      );
      expect(covered, isNull);
      expect(await repository.readMovements(), hasLength(1));

      await repository.addMovement(
        InventoryMovement(
          ingredientId: 'chicken',
          kind: InventoryMovementKind.consumption,
          quantity: Decimal.fromInt(75),
        ),
      );
      final second = await repository.registerPurchase(
        ingredientId: 'chicken',
        requiredAmount: Decimal.fromInt(360),
      );
      expect(second!.quantity, Decimal.fromInt(375));
      movements = await repository.readMovements();
      expect(inventoryBalanceFor('chicken', movements), Decimal.fromInt(675));
    },
  );

  test('venta exacta registra solo la cantidad neta sin excedente', () async {
    final database = LocalDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = UserDataRepository(database);

    await repository.savePurchasePresentation(
      PurchasePresentation(ingredientId: 'egg', mode: PurchaseSaleMode.exact),
    );
    await repository.savePrice(
      IngredientPrice(
        ingredientId: 'egg',
        brand: 'Granja',
        unitPriceMxn: Decimal.fromInt(3),
      ),
    );
    await repository.addMovement(
      InventoryMovement(
        ingredientId: 'egg',
        kind: InventoryMovementKind.entry,
        quantity: Decimal.fromInt(1),
      ),
    );
    final movement = await repository.registerPurchase(
      ingredientId: 'egg',
      requiredAmount: Decimal.fromInt(4),
    );
    expect(movement!.quantity, Decimal.fromInt(3));
    expect(
      inventoryBalanceFor('egg', await repository.readMovements()),
      Decimal.fromInt(4),
    );
  });

  test(
    'migra v4 a v5 conservando datos previos y agrega presentaciones',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'despensa_semanal_presentation_migration_',
      );
      try {
        final file = File('${directory.path}/legacy_v4.sqlite');
        final legacy = LocalDatabase(NativeDatabase(file));
        await legacy.open();
        await legacy.execute('DROP TABLE purchase_presentations');
        await legacy.execute(
          "INSERT INTO plan_items (recipe_id, batches, position) VALUES ('chicken_with_purslane', 6, 0)",
        );
        await legacy.execute(
          "INSERT INTO inventory_movements (ingredient_id, kind, quantity) VALUES ('chicken', 'entry', '100')",
        );
        await legacy.execute(
          "INSERT INTO prices (ingredient_id, brand, unit_price_mxn) VALUES ('chicken', 'Mercado', '0.05')",
        );
        await legacy.execute('PRAGMA user_version = 4');
        await legacy.close();

        final upgraded = LocalDatabase(NativeDatabase(file));
        final repository = UserDataRepository(upgraded);
        try {
          expect(LocalDatabase.currentSchemaVersion, 6);
          expect(await repository.readPlan(), [
            RecipePlanItem(recipeId: 'chicken_with_purslane', batches: 6),
          ]);
          final movements = await repository.readMovements();
          expect(
            inventoryBalanceFor('chicken', movements),
            Decimal.fromInt(100),
          );
          expect((await repository.readPrices()).single.brand, 'Mercado');
          expect(await repository.readPurchasePresentations(), isEmpty);

          final presentation = _package('chicken', amount: '375', price: '50');
          await repository.savePurchasePresentation(presentation);
          expect(await repository.readPurchasePresentations(), [presentation]);
          final tables = await upgraded.select(
            "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name",
          );
          expect(
            tables.map((row) => row['name']),
            contains('purchase_presentations'),
          );
        } finally {
          await upgraded.close();
        }
      } finally {
        directory.deleteSync(recursive: true);
      }
    },
  );
}
