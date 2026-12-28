import 'dart:io';

import 'package:despensa_optimizer/despensa_optimizer.dart';
import 'package:despensa_semanal/data/local/local_database.dart';
import 'package:despensa_semanal/data/local/user_data_repository.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('persiste plan, inventario, marcas y precios tras reapertura', () async {
    final directory = Directory.systemTemp.createTempSync(
      'despensa_semanal_user_data_',
    );
    try {
      final file = File('${directory.path}/despensa_semanal.sqlite');
      final database = LocalDatabase(NativeDatabase(file));
      final repository = UserDataRepository(database);

      await repository.replacePlan([
        RecipePlanItem(recipeId: 'mexican_eggs', batches: 2),
        RecipePlanItem(recipeId: 'tuna_salad', batches: 1),
      ]);
      await repository.addMovement(
        InventoryMovement(
          ingredientId: 'chicken',
          kind: InventoryMovementKind.entry,
          quantity: Decimal.fromInt(500),
        ),
      );
      await repository.addMovement(
        InventoryMovement(
          ingredientId: 'chicken',
          kind: InventoryMovementKind.waste,
          quantity: Decimal.fromInt(100),
        ),
      );
      await repository.addMovement(
        InventoryMovement(
          ingredientId: 'chicken',
          kind: InventoryMovementKind.adjustment,
          quantity: Decimal.parse('-50'),
        ),
      );
      await repository.setShoppingMark('egg', marked: true);
      await repository.savePrice(
        IngredientPrice(
          ingredientId: 'chicken',
          brand: 'Pollo del mercado',
          unitPriceMxn: Decimal.parse('0.045'),
        ),
      );
      await repository.saveBudgetMxn(Decimal.parse('450.50'));
      await database.close();

      final reopened = LocalDatabase(NativeDatabase(file));
      addTearDown(reopened.close);
      final restored = UserDataRepository(reopened);

      expect(await restored.readPlan(), [
        RecipePlanItem(recipeId: 'mexican_eggs', batches: 2),
        RecipePlanItem(recipeId: 'tuna_salad', batches: 1),
      ]);
      final movements = await restored.readMovements();
      expect(movements, hasLength(3));
      expect(inventoryBalances(movements)['chicken'], Decimal.fromInt(350));
      expect(await restored.readShoppingMarks(), {'egg'});
      expect(await restored.readPrices(), [
        IngredientPrice(
          ingredientId: 'chicken',
          brand: 'Pollo del mercado',
          unitPriceMxn: Decimal.parse('0.045'),
        ),
      ]);
      expect(await restored.readBudgetMxn(), Decimal.parse('450.50'));
    } finally {
      directory.deleteSync(recursive: true);
    }
  });

  test('registrar compra descuenta exacto y no duplica', () async {
    final database = LocalDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = UserDataRepository(database);

    await repository.setShoppingMark('chicken', marked: true);
    final first = await repository.registerPurchase(
      ingredientId: 'chicken',
      requiredAmount: Decimal.fromInt(360),
    );
    expect(first, isNotNull);
    expect(first!.kind, InventoryMovementKind.entry);
    expect(first.quantity, Decimal.fromInt(360));
    expect(await repository.readShoppingMarks(), isEmpty);

    final second = await repository.registerPurchase(
      ingredientId: 'chicken',
      requiredAmount: Decimal.fromInt(360),
    );
    expect(second, isNull);
    final movements = await repository.readMovements();
    expect(movements, hasLength(1));
    expect(inventoryBalanceFor('chicken', movements), Decimal.fromInt(360));

    await repository.addMovement(
      InventoryMovement(
        ingredientId: 'chicken',
        kind: InventoryMovementKind.entry,
        quantity: Decimal.fromInt(100),
      ),
    );
    final covered = await repository.registerPurchase(
      ingredientId: 'chicken',
      requiredAmount: Decimal.fromInt(360),
    );
    expect(covered, isNull);
    expect(await repository.readMovements(), hasLength(2));
  });

  test('rechaza merma sin saldo suficiente sin insertar movimiento', () async {
    final database = LocalDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = UserDataRepository(database);

    await repository.addMovement(
      InventoryMovement(
        ingredientId: 'egg',
        kind: InventoryMovementKind.entry,
        quantity: Decimal.fromInt(2),
      ),
    );
    await expectLater(
      repository.addMovement(
        InventoryMovement(
          ingredientId: 'egg',
          kind: InventoryMovementKind.waste,
          quantity: Decimal.fromInt(3),
        ),
      ),
      throwsStateError,
    );
    expect(await repository.readMovements(), hasLength(1));
    expect(
      inventoryBalanceFor('egg', await repository.readMovements()),
      Decimal.fromInt(2),
    );
  });

  test(
    'persiste preferencias de optimización sin borrar el presupuesto',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'despensa_semanal_preferences_',
      );
      try {
        final file = File('${directory.path}/despensa_semanal.sqlite');
        final database = LocalDatabase(NativeDatabase(file));
        final repository = UserDataRepository(database);

        await repository.saveBudgetMxn(Decimal.parse('250.75'));
        final preferences = UserPreferences(
          priorityOrder: const [
            OptimizationPriority.inventoryUse,
            OptimizationPriority.cost,
          ],
          preferredIngredientIds: const ['egg'],
          vetoedIngredientIds: const ['tuna'],
          defaultDiners: 3,
        );
        await repository.savePreferences(preferences);
        await repository.saveBudgetMxn(Decimal.parse('300'));
        await database.close();

        final reopened = LocalDatabase(NativeDatabase(file));
        addTearDown(reopened.close);
        final restored = UserDataRepository(reopened);

        expect(await restored.readBudgetMxn(), Decimal.fromInt(300));
        expect(await restored.readPreferences(), preferences);
        expect((await restored.readPreferences()).priorityOrder.take(2), [
          OptimizationPriority.inventoryUse,
          OptimizationPriority.cost,
        ]);
      } finally {
        directory.deleteSync(recursive: true);
      }
    },
  );

  test(
    'migra v5 a v6 conservando presupuesto y preferencias por defecto',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'despensa_semanal_migration_v6_',
      );
      try {
        final file = File('${directory.path}/legacy_v5.sqlite');
        final legacy = LocalDatabase(NativeDatabase(file));
        await legacy.open();
        await legacy.execute('DROP TABLE preferences');
        await legacy.execute(
          'CREATE TABLE preferences ('
          'id INTEGER PRIMARY KEY CHECK (id = 1), budget_mxn TEXT'
          ')',
        );
        await legacy.execute(
          "INSERT INTO preferences (id, budget_mxn) VALUES (1, '250.75')",
        );
        await legacy.execute(
          "INSERT INTO plan_items (recipe_id, batches, position) "
          "VALUES ('mexican_eggs', 2, 0)",
        );
        await legacy.execute('PRAGMA user_version = 5');
        await legacy.close();

        final upgraded = LocalDatabase(NativeDatabase(file));
        final repository = UserDataRepository(upgraded);
        try {
          expect(LocalDatabase.currentSchemaVersion, 6);
          expect(await repository.readBudgetMxn(), Decimal.parse('250.75'));
          expect(await repository.readPreferences(), UserPreferences());
          expect(
            (await upgraded.select('PRAGMA table_info(preferences)'))
                .map((row) => row['name']),
            containsAll([
              'priorities_json',
              'preferred_ingredients_json',
              'vetoed_ingredients_json',
              'default_diners',
            ]),
          );

          await repository.savePreferences(
            UserPreferences(
              priorityOrder: const [OptimizationPriority.cost],
              vetoedIngredientIds: const ['tuna'],
              defaultDiners: 4,
            ),
          );
          expect(await repository.readBudgetMxn(), Decimal.parse('250.75'));
          expect((await repository.readPreferences()).defaultDiners, 4);
        } finally {
          await upgraded.close();
        }
      } finally {
        directory.deleteSync(recursive: true);
      }
    },
  );

  test('soporta migración incremental de esquema v1 a v2', () async {
    final directory = Directory.systemTemp.createTempSync(
      'despensa_semanal_migration_',
    );
    try {
      final file = File('${directory.path}/legacy.sqlite');
      final legacy = LocalDatabase(NativeDatabase(file));
      await legacy.open();
      await legacy.execute('DROP TABLE plan_items');
      await legacy.execute('DROP TABLE inventory_movements');
      await legacy.execute('DROP TABLE prices');
      await legacy.execute('DROP TABLE shopping_marks');
      await legacy.execute('DROP TABLE preferences');
      await legacy.execute('DROP TABLE prepared_batches');
      await legacy.execute('DROP TABLE batch_movements');
      await legacy.execute('DROP TABLE meal_assignments');
      await legacy.execute('DROP TABLE recipe_variant_replacements');
      await legacy.execute('DROP TABLE recipe_variants');
      await legacy.execute('DROP TABLE purchase_presentations');
      await legacy.execute('PRAGMA user_version = 1');
      await legacy.close();

      final upgraded = LocalDatabase(NativeDatabase(file));
      addTearDown(upgraded.close);
      final repository = UserDataRepository(upgraded);
      await repository.replacePlan([
        RecipePlanItem(recipeId: 'mexican_eggs', batches: 1),
      ]);
      expect(await repository.readPlan(), hasLength(1));
      final tables = await upgraded.select(
        "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name",
      );
      expect(
        tables.map((row) => row['name']),
        containsAll([
          'plan_items',
          'inventory_movements',
          'prices',
          'shopping_marks',
          'preferences',
          'purchase_presentations',
        ]),
      );
    } finally {
      directory.deleteSync(recursive: true);
    }
  });
}
