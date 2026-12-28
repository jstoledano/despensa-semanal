import 'dart:io';

import 'package:despensa_semanal/data/local/local_database.dart';
import 'package:despensa_semanal/data/local/preparation_repository.dart';
import 'package:despensa_semanal/data/local/user_data_repository.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

List<Ingredient> _catalog() => [
  Ingredient(
    id: 'chicken',
    name: 'Pollo',
    category: 'poultry',
    canonicalUnit: CanonicalUnit.gram,
  ),
  Ingredient(
    id: 'egg',
    name: 'Huevo',
    category: 'egg',
    canonicalUnit: CanonicalUnit.piece,
  ),
  Ingredient(
    id: 'egg_whites',
    name: 'Claras de huevo',
    category: 'egg',
    canonicalUnit: CanonicalUnit.piece,
  ),
];

Recipe _baseRecipe() => Recipe(
  id: 'test_plate',
  name: 'Plato de prueba',
  instructions: 'Cocer los ingredientes.',
  baseServings: 2,
  ingredients: [
    RecipeIngredient(
      ingredientId: 'chicken',
      quantity: Quantity(amount: Decimal.fromInt(60), unit: CanonicalUnit.gram),
    ),
    RecipeIngredient(
      ingredientId: 'egg',
      quantity: Quantity(amount: Decimal.fromInt(2), unit: CanonicalUnit.piece),
    ),
  ],
  source: 'internal:test',
);

RecipeVariant _variant() => RecipeVariant(
  id: 'variant_test_plate_1',
  baseRecipeId: 'test_plate',
  name: 'Plato con claras',
  replacements: [
    RecipeReplacement(
      sourceIngredientId: 'chicken',
      targetIngredientId: 'egg_whites',
      quantity: Quantity(amount: Decimal.fromInt(3), unit: CanonicalUnit.piece),
    ),
  ],
);

Future<void> _seedInventory(
  UserDataRepository repository, {
  required int chicken,
  required int egg,
  required int eggWhites,
}) async {
  for (final entry in {
    'chicken': chicken,
    'egg': egg,
    'egg_whites': eggWhites,
  }.entries) {
    await repository.addMovement(
      InventoryMovement(
        ingredientId: entry.key,
        kind: InventoryMovementKind.entry,
        quantity: Decimal.fromInt(entry.value),
      ),
    );
  }
}

void main() {
  test(
    'persiste variantes y permite planificar, comprar y cocinar aparte',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'despensa_semanal_variant_',
      );
      try {
        final file = File('${directory.path}/variants.sqlite');
        final database = LocalDatabase(NativeDatabase(file));
        final userData = UserDataRepository(database);
        final base = _baseRecipe();
        final variant = _variant();
        final effective = variant.applyTo(
          baseRecipe: base,
          ingredients: _catalog(),
        );

        await _seedInventory(userData, chicken: 1000, egg: 20, eggWhites: 20);
        await userData.saveVariant(variant);
        await userData.replacePlan([
          RecipePlanItem(recipeId: base.id, batches: 1),
          RecipePlanItem(recipeId: variant.id, batches: 2),
        ]);
        await database.close();

        final reopened = LocalDatabase(NativeDatabase(file));
        final restoredUserData = UserDataRepository(reopened);
        final restoredPreparation = PreparationRepository(reopened);
        try {
          expect(await restoredUserData.readVariants(), [variant]);
          expect(await restoredUserData.readPlan(), [
            RecipePlanItem(recipeId: base.id, batches: 1),
            RecipePlanItem(recipeId: variant.id, batches: 2),
          ]);
          final beforeCook = inventoryBalances(
            await restoredUserData.readMovements(),
          );
          expect(beforeCook['chicken'], Decimal.fromInt(1000));
          expect(beforeCook['egg_whites'], Decimal.fromInt(20));

          final batch = await restoredPreparation.cookFromPlan(
            recipe: effective,
            batches: 2,
            cookedAt: DateTime.utc(2026, 12, 28),
            location: BatchLocation.fridge,
          );
          expect(batch.recipeId, variant.id);
          expect(batch.initialPortions, Decimal.fromInt(4));
          expect(await restoredUserData.readPlan(), [
            RecipePlanItem(recipeId: base.id, batches: 1),
          ]);
          final balances = inventoryBalances(
            await restoredUserData.readMovements(),
          );
          expect(balances['chicken'], Decimal.fromInt(1000));
          expect(balances['egg'], Decimal.fromInt(16));
          expect(balances['egg_whites'], Decimal.fromInt(14));
        } finally {
          await reopened.close();
        }
      } finally {
        directory.deleteSync(recursive: true);
      }
    },
  );

  test(
    'actualiza y elimina variantes preservando orden de reemplazos',
    () async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = UserDataRepository(database);
      final first = RecipeVariant(
        id: 'variant_test_plate_1',
        baseRecipeId: 'test_plate',
        name: 'Primera',
        replacements: [
          RecipeReplacement(
            sourceIngredientId: 'chicken',
            targetIngredientId: 'egg_whites',
            quantity: Quantity(
              amount: Decimal.fromInt(3),
              unit: CanonicalUnit.piece,
            ),
          ),
          RecipeReplacement(
            sourceIngredientId: 'egg',
            targetIngredientId: 'chicken',
            quantity: Quantity(
              amount: Decimal.fromInt(50),
              unit: CanonicalUnit.gram,
            ),
          ),
        ],
      );
      final second = RecipeVariant(
        id: 'variant_test_plate_2',
        baseRecipeId: 'test_plate',
        name: 'Segunda',
        replacements: [
          RecipeReplacement(
            sourceIngredientId: 'egg',
            targetIngredientId: 'egg_whites',
            quantity: Quantity(
              amount: Decimal.fromInt(2),
              unit: CanonicalUnit.piece,
            ),
          ),
        ],
      );

      await repository.saveVariant(first);
      await repository.saveVariant(second);
      expect(await repository.readVariants(), [first, second]);

      final updated = RecipeVariant(
        id: first.id,
        baseRecipeId: first.baseRecipeId,
        name: 'Primera editada',
        replacements: [
          RecipeReplacement(
            sourceIngredientId: 'egg',
            targetIngredientId: 'chicken',
            quantity: Quantity(
              amount: Decimal.parse('55.5'),
              unit: CanonicalUnit.gram,
            ),
          ),
        ],
      );
      await repository.saveVariant(updated);
      expect(await repository.readVariants(), [updated, second]);

      await repository.deleteVariant(updated.id);
      expect(await repository.readVariants(), [second]);
      final remaining = await database.select(
        'SELECT COUNT(*) AS total FROM recipe_variant_replacements',
      );
      expect(remaining.single['total'], 1);
    },
  );

  test(
    'migra datos v3 a v7 conservando datos existentes y variantes',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'despensa_semanal_variant_migration_',
      );
      try {
        final file = File('${directory.path}/legacy_v3.sqlite');
        final legacy = LocalDatabase(NativeDatabase(file));
        await legacy.open();
        await legacy.execute('DROP TABLE recipe_variant_replacements');
        await legacy.execute('DROP TABLE recipe_variants');
        await legacy.execute('DROP TABLE purchase_presentations');
        await legacy.execute(
          "INSERT INTO plan_items (recipe_id, batches, position) VALUES ('mexican_eggs', 2, 0)",
        );
        await legacy.execute(
          "INSERT INTO inventory_movements (ingredient_id, kind, quantity) VALUES ('chicken', 'entry', '500')",
        );
        await legacy.execute(
          "INSERT INTO prices (ingredient_id, brand, unit_price_mxn) VALUES ('chicken', 'Mercado', '0.05')",
        );
        await legacy.execute(
          "INSERT INTO shopping_marks (ingredient_id) VALUES ('egg')",
        );
        await legacy.execute(
          "INSERT INTO preferences (id, budget_mxn) VALUES (1, '300.50')",
        );
        await legacy.execute(
          "INSERT INTO prepared_batches (recipe_id, cooked_at, initial_portions, location) VALUES ('mexican_eggs', '2026-12-20', '2', 'fridge')",
        );
        await legacy.execute(
          "INSERT INTO batch_movements (batch_id, kind, quantity, date) VALUES (1, 'production', '2', '2026-12-20')",
        );
        await legacy.execute(
          "INSERT INTO meal_assignments (batch_id, date, meal_label, portions, status) VALUES (1, '2026-12-21', 'Comida', '1', 'active')",
        );
        await legacy.execute('PRAGMA user_version = 3');
        await legacy.close();

        final upgraded = LocalDatabase(NativeDatabase(file));
        final userData = UserDataRepository(upgraded);
        final preparation = PreparationRepository(upgraded);
        try {
          expect(LocalDatabase.currentSchemaVersion, 7);
          expect(await userData.readPlan(), [
            RecipePlanItem(recipeId: 'mexican_eggs', batches: 2),
          ]);
          expect(
            inventoryBalances(await userData.readMovements())['chicken'],
            Decimal.fromInt(500),
          );
          expect(await userData.readShoppingMarks(), {'egg'});
          expect((await userData.readPrices()).single.brand, 'Mercado');
          expect(await userData.readBudgetMxn(), Decimal.parse('300.50'));
          final snapshot = await preparation.readPreparation();
          expect(snapshot.batches.single.recipeId, 'mexican_eggs');
          expect(snapshot.assignments.single.mealLabel, 'Comida');
          expect(snapshot.assignments.single.status, AssignmentStatus.active);

          final variant = _variant();
          await userData.saveVariant(variant);
          expect(await userData.readVariants(), [variant]);
          final tables = await upgraded.select(
            "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name",
          );
          expect(
            tables.map((row) => row['name']),
            containsAll(['recipe_variants', 'recipe_variant_replacements']),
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
