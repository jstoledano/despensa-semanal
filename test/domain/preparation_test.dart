import 'package:despensa_semanal/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PreparedBatch batch(
    int id, {
    int portions = 5,
    int? source,
    int? sourceQty,
  }) => PreparedBatch(
    id: id,
    recipeId: 'chicken_with_purslane',
    cookedAt: DateTime.utc(2026, 12, 28, 18, 30),
    initialPortions: Decimal.fromInt(portions),
    location: BatchLocation.fridge,
    sourceBatchId: source,
    sourcePortions: sourceQty == null ? null : Decimal.fromInt(sourceQty),
  );

  BatchMovement movement(
    int id,
    int batchId,
    BatchMovementKind kind,
    int quantity, {
    DateTime? date,
    BatchLocation? from,
    BatchLocation? to,
  }) => BatchMovement(
    id: id,
    batchId: batchId,
    kind: kind,
    quantity: Decimal.fromInt(quantity),
    date: date ?? DateTime.utc(2026, 12, 28),
    fromLocation: from,
    toLocation: to,
  );

  test('normaliza fechas por día y rechaza fechas inválidas', () {
    final lateEvening = dateOnly(DateTime.utc(2026, 12, 28, 23, 59));
    final earlyMorning = dateOnly(DateTime.utc(2026, 12, 28));
    expect(lateEvening, earlyMorning);
    expect(formatIsoDate(lateEvening), '2026-12-28');
    expect(parseIsoDate('2026-12-28'), earlyMorning);
    expect(() => parseIsoDate('2026-02-30'), throwsFormatException);
    expect(() => parseIsoDate('28/12/2026'), throwsFormatException);
  });

  test('porciones derivan de base_servings y no inventan gramos', () {
    final recipe = Recipe(
      id: 'chicken_plate',
      name: 'Pollo sencillo',
      instructions: 'Cocinar el pollo.',
      baseServings: 2,
      ingredients: [
        RecipeIngredient(
          ingredientId: 'chicken',
          quantity: Quantity(
            amount: Decimal.fromInt(60),
            unit: CanonicalUnit.gram,
          ),
        ),
      ],
      source: 'internal:test',
      yieldQuantity: Decimal.fromInt(500),
      yieldUnit: CanonicalUnit.gram,
    );
    expect(initialPortionsForRecipe(recipe, 3), Decimal.fromInt(6));
    expect(requiredRecipeAmounts(recipe, Decimal.fromInt(3)), {
      'chicken': Decimal.fromInt(180),
    });
    expect(() => initialPortionsForRecipe(recipe, 0), throwsArgumentError);
  });

  test('reserva, cancelación y consumo no confunden planeado con físico', () {
    final batches = [batch(1)];
    final production = movement(1, 1, BatchMovementKind.production, 5);
    final assignment = MealAssignment(
      id: 1,
      batchId: 1,
      date: DateTime.utc(2026, 12, 29, 15),
      mealLabel: 'Comida',
      portions: Decimal.fromInt(2),
      diners: 2,
    );
    expect(batchPhysicalOnHand(1, [production]), Decimal.fromInt(5));
    expect(batchReservedPortions(1, [assignment]), Decimal.fromInt(2));
    expect(
      batchAvailablePortions(
        batchId: 1,
        movements: [production],
        assignments: [assignment],
      ),
      Decimal.fromInt(3),
    );

    final cancelled = assignment.copyWith(status: AssignmentStatus.cancelled);
    expect(batchReservedPortions(1, [cancelled]), Decimal.fromInt(0));
    expect(
      batchAvailablePortions(
        batchId: 1,
        movements: [production],
        assignments: [cancelled],
      ),
      Decimal.fromInt(5),
    );

    final consume = movement(
      2,
      1,
      BatchMovementKind.consume,
      2,
      date: DateTime.utc(2026, 12, 29),
    );
    final consumed = assignment.copyWith(status: AssignmentStatus.consumed);
    expect(batchPhysicalOnHand(1, [production, consume]), Decimal.fromInt(3));
    expect(batchReservedPortions(1, [consumed]), Decimal.fromInt(0));
    expect(
      batchAvailablePortions(
        batchId: 1,
        movements: [production, consume],
        assignments: [consumed],
      ),
      Decimal.fromInt(3),
    );
    expect(
      () => applyBatchMovement(
        Decimal.fromInt(3),
        movement(3, 1, BatchMovementKind.consume, 4),
      ),
      throwsStateError,
    );
    validatePreparationLedger(
      batches: batches,
      movements: [production, consume],
      assignments: [consumed],
    );
  });

  test('merma y traslado ajustan saldo o ubicación sin doble conteo', () {
    final batches = [batch(1)];
    final production = movement(1, 1, BatchMovementKind.production, 5);
    final waste = movement(2, 1, BatchMovementKind.waste, 2);
    final transfer = BatchMovement(
      id: 3,
      batchId: 1,
      kind: BatchMovementKind.transfer,
      quantity: Decimal.fromInt(3),
      date: DateTime.utc(2026, 12, 30),
      fromLocation: BatchLocation.fridge,
      toLocation: BatchLocation.freezer,
    );
    expect(
      batchPhysicalOnHand(1, [production, waste, transfer]),
      Decimal.fromInt(3),
    );
    expect(
      () => BatchMovement(
        batchId: 1,
        kind: BatchMovementKind.transfer,
        quantity: Decimal.fromInt(1),
        date: DateTime.utc(2026, 12, 30),
        fromLocation: BatchLocation.fridge,
        toLocation: BatchLocation.fridge,
      ),
      throwsArgumentError,
    );
    validatePreparationLedger(
      batches: batches,
      movements: [production, waste, transfer],
      assignments: const [],
    );
  });

  test('reutilizar sobrante conserva trazabilidad y previene ciclos', () {
    final batches = [batch(1), batch(2, portions: 2, source: 1, sourceQty: 1)];
    final movements = [
      movement(1, 1, BatchMovementKind.production, 5),
      movement(2, 1, BatchMovementKind.reuse, 1),
      movement(3, 2, BatchMovementKind.production, 2),
    ];
    expect(batchPhysicalOnHand(1, movements), Decimal.fromInt(4));
    expect(batchPhysicalOnHand(2, movements), Decimal.fromInt(2));
    expect(batchLineage(batches, 2).map((item) => item.id), [2, 1]);
    validatePreparationLedger(
      batches: batches,
      movements: movements,
      assignments: const [],
    );

    final cyclic = [
      batch(1, source: 2, sourceQty: 1),
      batch(2, source: 1, sourceQty: 1),
    ];
    expect(() => validateAcyclicLineage(cyclic), throwsStateError);
    expect(() => batchLineage(cyclic, 1), throwsStateError);
  });

  test('ledger rechaza reservas mayores al inventario disponible', () {
    final batches = [batch(1)];
    final movements = [movement(1, 1, BatchMovementKind.production, 2)];
    final assignments = [
      MealAssignment(
        id: 1,
        batchId: 1,
        date: DateTime.utc(2026, 12, 29),
        portions: Decimal.fromInt(3),
      ),
    ];
    expect(
      () => validatePreparationLedger(
        batches: batches,
        movements: movements,
        assignments: assignments,
      ),
      throwsStateError,
    );
  });

  test('consumo de inventario crudo nunca deja saldo negativo', () {
    final entry = InventoryMovement(
      ingredientId: 'chicken',
      kind: InventoryMovementKind.entry,
      quantity: Decimal.fromInt(360),
    );
    final consumption = InventoryMovement(
      ingredientId: 'chicken',
      kind: InventoryMovementKind.consumption,
      quantity: Decimal.fromInt(120),
    );
    expect(
      inventoryBalanceFor('chicken', [entry, consumption]),
      Decimal.fromInt(240),
    );
  });
}
