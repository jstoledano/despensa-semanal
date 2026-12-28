import 'dart:io';

import 'package:despensa_semanal/data/local/local_database.dart';
import 'package:despensa_semanal/data/local/preparation_repository.dart';
import 'package:despensa_semanal/data/local/user_data_repository.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/domain/shopping.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

Recipe _recipe({int baseServings = 2}) => Recipe(
  id: 'test_plate',
  name: 'Plato de prueba',
  instructions: 'Cocer los ingredientes.',
  baseServings: baseServings,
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

Future<void> _seedInventory(
  UserDataRepository repository, {
  required int chicken,
  required int egg,
}) async {
  await repository.addMovement(
    InventoryMovement(
      ingredientId: 'chicken',
      kind: InventoryMovementKind.entry,
      quantity: Decimal.fromInt(chicken),
    ),
  );
  await repository.addMovement(
    InventoryMovement(
      ingredientId: 'egg',
      kind: InventoryMovementKind.entry,
      quantity: Decimal.fromInt(egg),
    ),
  );
}

void main() {
  test(
    'cocinar del plan descuenta solo lo cocinado y evita doble compra',
    () async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final userData = UserDataRepository(database);
      final preparations = PreparationRepository(database);
      final recipe = _recipe();

      await _seedInventory(userData, chicken: 100, egg: 4);
      await userData.replacePlan([
        RecipePlanItem(recipeId: recipe.id, batches: 3),
      ]);

      final beforeRequired = totals({recipe: 3});
      final beforeAvailable = inventoryBalances(await userData.readMovements());
      final beforeNet = netRequiredAmount(
        requiredAmount: beforeRequired['chicken']!,
        availableAmount: beforeAvailable['chicken']!,
      );
      expect(beforeNet, Decimal.fromInt(80));

      final batch = await preparations.cookFromPlan(
        recipe: recipe,
        batches: 1,
        cookedAt: DateTime.utc(2026, 12, 28, 20, 15),
        location: BatchLocation.fridge,
      );

      expect(batch.id, 1);
      expect(batch.cookedAt, DateTime.utc(2026, 12, 28));
      expect(batch.initialPortions, Decimal.fromInt(2));
      expect(batch.location, BatchLocation.fridge);
      expect(await userData.readPlan(), [
        RecipePlanItem(recipeId: recipe.id, batches: 2),
      ]);
      final afterBalances = inventoryBalances(await userData.readMovements());
      expect(afterBalances['chicken'], Decimal.fromInt(40));
      expect(afterBalances['egg'], Decimal.fromInt(2));

      final afterRequired = totals({recipe: 2});
      final afterNet = netRequiredAmount(
        requiredAmount: afterRequired['chicken']!,
        availableAmount: afterBalances['chicken']!,
      );
      expect(afterNet, beforeNet);

      final snapshot = await preparations.readPreparation();
      expect(snapshot.batches, hasLength(1));
      expect(snapshot.movements.single.kind, BatchMovementKind.production);

      await expectLater(
        preparations.cookFromPlan(
          recipe: recipe,
          batches: 1,
          cookedAt: DateTime.utc(2026, 12, 29),
          location: BatchLocation.fridge,
        ),
        throwsStateError,
      );
      expect(await userData.readPlan(), [
        RecipePlanItem(recipeId: recipe.id, batches: 2),
      ]);
      expect((await preparations.readPreparation()).batches, hasLength(1));
      expect(inventoryBalances(await userData.readMovements()), afterBalances);
    },
  );

  test(
    'persiste lotes, asignaciones, calendario, merma, traslado y reapertura',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'despensa_semanal_preparation_',
      );
      try {
        final file = File('${directory.path}/preparations.sqlite');
        final database = LocalDatabase(NativeDatabase(file));
        final userData = UserDataRepository(database);
        final preparations = PreparationRepository(database);
        final recipe = _recipe();

        await _seedInventory(userData, chicken: 1000, egg: 20);
        await userData.replacePlan([
          RecipePlanItem(recipeId: recipe.id, batches: 3),
        ]);

        final batch = await preparations.cookFromPlan(
          recipe: recipe,
          batches: 1,
          cookedAt: DateTime.utc(2026, 12, 28, 20),
          location: BatchLocation.fridge,
        );

        await expectLater(
          preparations.assignPortions(
            batchId: batch.id!,
            date: DateTime.utc(2026, 12, 29),
            portions: Decimal.fromInt(3),
          ),
          throwsStateError,
        );
        final first = await preparations.assignPortions(
          batchId: batch.id!,
          date: DateTime.utc(2026, 12, 29, 8),
          mealLabel: 'Comida',
          portions: Decimal.fromInt(1),
          diners: 2,
        );
        expect(first.date, DateTime.utc(2026, 12, 29));
        final edited = await preparations.updateAssignment(
          assignmentId: first.id!,
          date: DateTime.utc(2026, 12, 30, 19),
          mealLabel: 'Cena',
        );
        expect(edited.date, DateTime.utc(2026, 12, 30));
        expect(edited.mealLabel, 'Cena');

        final second = await preparations.assignPortions(
          batchId: batch.id!,
          date: DateTime.utc(2026, 12, 31),
          mealLabel: 'Snack',
          portions: Decimal.fromInt(1),
        );
        await expectLater(
          preparations.assignPortions(
            batchId: batch.id!,
            date: DateTime.utc(2027, 1, 1),
            portions: Decimal.fromInt(1),
          ),
          throwsStateError,
        );
        final cancelled = await preparations.cancelAssignment(second.id!);
        expect(cancelled.status, AssignmentStatus.cancelled);

        final consumed = await preparations.consumeAssignment(
          assignmentId: first.id!,
          date: DateTime.utc(2026, 12, 30),
        );
        expect(consumed.status, AssignmentStatus.consumed);
        await expectLater(
          preparations.cancelAssignment(first.id!),
          throwsStateError,
        );

        final transfer = await preparations.transferBatch(
          batchId: batch.id!,
          toLocation: BatchLocation.freezer,
          date: DateTime.utc(2026, 12, 30),
        );
        expect(transfer.fromLocation, BatchLocation.fridge);
        expect(transfer.toLocation, BatchLocation.freezer);
        expect(transfer.quantity, Decimal.fromInt(1));

        final waste = await preparations.wastePortions(
          batchId: batch.id!,
          portions: Decimal.fromInt(1),
          date: DateTime.utc(2026, 12, 31),
        );
        expect(waste.kind, BatchMovementKind.waste);
        await expectLater(
          preparations.consumePortions(
            batchId: batch.id!,
            portions: Decimal.fromInt(1),
            date: DateTime.utc(2027, 1, 1),
          ),
          throwsStateError,
        );
        await database.close();

        final reopened = LocalDatabase(NativeDatabase(file));
        addTearDown(reopened.close);
        final restoredUserData = UserDataRepository(reopened);
        final restoredPreparations = PreparationRepository(reopened);
        final snapshot = await restoredPreparations.readPreparation();

        expect(snapshot.batches.single.location, BatchLocation.freezer);
        expect(snapshot.batches.single.cookedAt, DateTime.utc(2026, 12, 28));
        expect(await restoredUserData.readPlan(), [
          RecipePlanItem(recipeId: recipe.id, batches: 2),
        ]);
        final balances = inventoryBalances(
          await restoredUserData.readMovements(),
        );
        expect(balances['chicken'], Decimal.fromInt(940));
        expect(balances['egg'], Decimal.fromInt(18));
        expect(snapshot.movements.map((item) => item.kind), [
          BatchMovementKind.production,
          BatchMovementKind.consume,
          BatchMovementKind.transfer,
          BatchMovementKind.waste,
        ]);
        expect(snapshot.assignments.map((item) => item.status), [
          AssignmentStatus.consumed,
          AssignmentStatus.cancelled,
        ]);
        expect(snapshot.assignments.first.mealLabel, 'Cena');
        expect(snapshot.assignments.first.date, DateTime.utc(2026, 12, 30));
        expect(batchPhysicalOnHand(1, snapshot.movements), Decimal.fromInt(0));
      } finally {
        directory.deleteSync(recursive: true);
      }
    },
  );

  test(
    'reutilizar sobrante crea lote nuevo con trazabilidad y sin doble consumo',
    () async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final userData = UserDataRepository(database);
      final preparations = PreparationRepository(database);
      final recipe = _recipe();

      await _seedInventory(userData, chicken: 1000, egg: 20);
      await userData.replacePlan([
        RecipePlanItem(recipeId: recipe.id, batches: 3),
      ]);
      final source = await preparations.cookFromPlan(
        recipe: recipe,
        batches: 1,
        cookedAt: DateTime.utc(2026, 12, 28),
        location: BatchLocation.fridge,
      );
      final assignment = await preparations.assignPortions(
        batchId: source.id!,
        date: DateTime.utc(2026, 12, 29),
        portions: Decimal.fromInt(1),
      );

      await expectLater(
        preparations.reuseIntoNewBatch(
          recipe: recipe,
          batches: 1,
          cookedAt: DateTime.utc(2026, 12, 29),
          location: BatchLocation.freezer,
          sourceBatchId: source.id!,
          sourcePortions: Decimal.fromInt(2),
        ),
        throwsStateError,
      );

      final reused = await preparations.reuseIntoNewBatch(
        recipe: recipe,
        batches: 1,
        cookedAt: DateTime.utc(2026, 12, 29),
        location: BatchLocation.freezer,
        sourceBatchId: source.id!,
        sourcePortions: Decimal.fromInt(1),
      );
      expect(reused.id, 2);
      expect(reused.sourceBatchId, source.id);
      expect(reused.sourcePortions, Decimal.fromInt(1));
      expect(reused.initialPortions, Decimal.fromInt(2));

      var snapshot = await preparations.readPreparation();
      expect(batchPhysicalOnHand(1, snapshot.movements), Decimal.fromInt(1));
      expect(
        batchReservedPortions(1, snapshot.assignments),
        Decimal.fromInt(1),
      );
      expect(
        batchAvailablePortions(
          batchId: 1,
          movements: snapshot.movements,
          assignments: snapshot.assignments,
        ),
        Decimal.fromInt(0),
      );
      expect(batchLineage(snapshot.batches, 2).map((item) => item.id), [2, 1]);

      await expectLater(
        preparations.reuseIntoNewBatch(
          recipe: recipe,
          batches: 1,
          cookedAt: DateTime.utc(2026, 12, 30),
          location: BatchLocation.freezer,
          sourceBatchId: source.id!,
          sourcePortions: Decimal.fromInt(1),
        ),
        throwsStateError,
      );

      await preparations.consumeAssignment(
        assignmentId: assignment.id!,
        date: DateTime.utc(2026, 12, 29),
      );
      snapshot = await preparations.readPreparation();
      expect(batchPhysicalOnHand(1, snapshot.movements), Decimal.fromInt(0));
      expect(
        snapshot.movements
            .where((item) => item.batchId == 1)
            .map((item) => item.kind),
        [
          BatchMovementKind.production,
          BatchMovementKind.reuse,
          BatchMovementKind.consume,
        ],
      );
      expect(await userData.readPlan(), [
        RecipePlanItem(recipeId: recipe.id, batches: 2),
      ]);
      final balances = inventoryBalances(await userData.readMovements());
      expect(balances['chicken'], Decimal.fromInt(880));
      expect(balances['egg'], Decimal.fromInt(16));
    },
  );
}
