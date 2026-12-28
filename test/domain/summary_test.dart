import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/domain/summary.dart';
import 'package:flutter_test/flutter_test.dart';

Recipe _recipe(
  String id,
  String name, {
  int baseServings = 1,
  required List<RecipeIngredient> ingredients,
}) {
  return Recipe(
    id: id,
    name: name,
    instructions: 'Preparar y servir.',
    baseServings: baseServings,
    ingredients: ingredients,
    source: 'prueba',
  );
}

RecipeIngredient _item(String id, String amount, CanonicalUnit unit) {
  return RecipeIngredient(
    ingredientId: id,
    quantity: Quantity(amount: Decimal.parse(amount), unit: unit),
  );
}

void main() {
  group('summarizePortionStock', () {
    test('separa libres y reservadas sin alterar porciones', () {
      final batchOne = PreparedBatch(
        id: 1,
        recipeId: 'stew',
        cookedAt: DateTime.utc(2026, 12, 27),
        initialPortions: Decimal.fromInt(4),
        location: BatchLocation.fridge,
      );
      final batchTwo = PreparedBatch(
        id: 2,
        recipeId: 'rice',
        cookedAt: DateTime.utc(2026, 12, 27),
        initialPortions: Decimal.fromInt(2),
        location: BatchLocation.freezer,
      );
      final movements = [
        BatchMovement(
          id: 1,
          batchId: 1,
          kind: BatchMovementKind.production,
          quantity: Decimal.fromInt(4),
          date: DateTime.utc(2026, 12, 27),
        ),
        BatchMovement(
          id: 2,
          batchId: 2,
          kind: BatchMovementKind.production,
          quantity: Decimal.fromInt(2),
          date: DateTime.utc(2026, 12, 27),
        ),
      ];
      final assignments = [
        MealAssignment(
          id: 1,
          batchId: 1,
          date: DateTime.utc(2026, 12, 29),
          portions: Decimal.fromInt(1),
        ),
        MealAssignment(
          id: 2,
          batchId: 2,
          date: DateTime.utc(2026, 12, 28),
          portions: Decimal.fromInt(1),
          status: AssignmentStatus.consumed,
        ),
      ];

      final summary = summarizePortionStock(
        batches: [batchTwo, batchOne],
        movements: movements,
        assignments: assignments,
      );

      expect(summary.rows.map((row) => row.batchId), [2, 1]);
      final rice = summary.rows.first;
      final stew = summary.rows.last;
      expect(rice.recipeId, 'rice');
      expect(rice.reservedPortions, Decimal.fromInt(0));
      expect(rice.freePortions, Decimal.fromInt(2));
      expect(rice.location, BatchLocation.freezer);
      expect(stew.reservedPortions, Decimal.fromInt(1));
      expect(stew.freePortions, Decimal.fromInt(3));
      expect(summary.totalReserved, Decimal.fromInt(1));
      expect(summary.totalFree, Decimal.fromInt(5));
    });

    test('omite lotes sin existencias y rechaza reservas inválidas', () {
      final batch = PreparedBatch(
        id: 1,
        recipeId: 'stew',
        cookedAt: DateTime.utc(2026, 12, 27),
        initialPortions: Decimal.fromInt(1),
        location: BatchLocation.fridge,
      );
      final summary = summarizePortionStock(
        batches: [batch],
        movements: [
          BatchMovement(
            id: 1,
            batchId: 1,
            kind: BatchMovementKind.production,
            quantity: Decimal.fromInt(1),
            date: DateTime.utc(2026, 12, 27),
          ),
          BatchMovement(
            id: 2,
            batchId: 1,
            kind: BatchMovementKind.consume,
            quantity: Decimal.fromInt(1),
            date: DateTime.utc(2026, 12, 28),
          ),
        ],
        assignments: const [],
      );
      expect(summary.isEmpty, isTrue);

      expect(
        () => summarizePortionStock(
          batches: [batch],
          movements: [
            BatchMovement(
              id: 1,
              batchId: 1,
              kind: BatchMovementKind.production,
              quantity: Decimal.fromInt(1),
              date: DateTime.utc(2026, 12, 27),
            ),
          ],
          assignments: [
            MealAssignment(
              id: 1,
              batchId: 1,
              date: DateTime.utc(2026, 12, 28),
              portions: Decimal.fromInt(2),
            ),
          ],
        ),
        throwsStateError,
      );
    });
  });

  group('upcomingConsumptionDays', () {
    test('agrupa solo reservas activas desde hoy en orden estable', () {
      final today = DateTime.utc(2026, 12, 28);
      final assignments = [
        MealAssignment(
          id: 4,
          batchId: 1,
          date: DateTime.utc(2026, 12, 29),
          portions: Decimal.fromInt(1),
          mealLabel: 'Cena',
        ),
        MealAssignment(
          id: 1,
          batchId: 1,
          date: DateTime.utc(2026, 12, 28),
          portions: Decimal.fromInt(1),
        ),
        MealAssignment(
          id: 2,
          batchId: 1,
          date: DateTime.utc(2026, 12, 27),
          portions: Decimal.fromInt(1),
        ),
        MealAssignment(
          id: 3,
          batchId: 1,
          date: DateTime.utc(2026, 12, 30),
          portions: Decimal.fromInt(2),
          status: AssignmentStatus.cancelled,
        ),
        MealAssignment(
          id: 5,
          batchId: 1,
          date: DateTime.utc(2026, 12, 29),
          portions: Decimal.parse('1.5'),
          mealLabel: 'Comida',
        ),
      ];

      final days = upcomingConsumptionDays(assignments, fromDate: today);

      expect(days.map((day) => formatIsoDate(day.date)), [
        '2026-12-28',
        '2026-12-29',
      ]);
      expect(days.first.assignments.single.id, 1);
      expect(days.last.assignments.map((item) => item.id), [4, 5]);
      expect(days.last.totalPortions, Decimal.parse('2.5'));
    });

    test('devuelve lista vacía sin reservas futuras', () {
      final days = upcomingConsumptionDays([
        MealAssignment(
          id: 1,
          batchId: 1,
          date: DateTime.utc(2026, 12, 1),
          portions: Decimal.fromInt(1),
        ),
      ], fromDate: DateTime.utc(2026, 12, 28));
      expect(days, isEmpty);
    });
  });

  group('suggestRecipesFromInventory', () {
    final recipes = [
      _recipe(
        'complete',
        'Zeta completa',
        ingredients: [
          _item('egg', '2', CanonicalUnit.piece),
          _item('oil', '5', CanonicalUnit.milliliter),
        ],
      ),
      _recipe(
        'partial',
        'Alfa parcial',
        ingredients: [
          _item('egg', '2', CanonicalUnit.piece),
          _item('tomato', '3', CanonicalUnit.piece),
        ],
      ),
      _recipe(
        'unavailable',
        'Sin existencias',
        ingredients: [_item('tuna', '30', CanonicalUnit.gram)],
      ),
    ];

    test('ordena por menos faltantes y conserva unidades', () {
      final inventory = {
        'egg': Decimal.fromInt(2),
        'oil': Decimal.fromInt(5),
        'tomato': Decimal.fromInt(1),
      };
      final snapshot = Map<String, Decimal>.from(inventory);

      final suggestions = suggestRecipesFromInventory(
        recipes: recipes,
        inventoryBalances: inventory,
      );

      expect(suggestions.map((item) => item.recipeId), ['complete', 'partial']);
      final complete = suggestions.first;
      expect(complete.isFullyCovered, isTrue);
      expect(complete.coveredCount, 2);
      final partial = suggestions.last;
      expect(partial.availableCount, 2);
      expect(partial.missingCount, 1);
      final missing = partial.missingIngredients.single;
      expect(missing.ingredientId, 'tomato');
      expect(missing.requiredAmount, Decimal.fromInt(3));
      expect(missing.availableAmount, Decimal.fromInt(1));
      expect(missing.shortfall, Decimal.fromInt(2));
      expect(missing.unit, CanonicalUnit.piece);

      final repeated = suggestRecipesFromInventory(
        recipes: recipes,
        inventoryBalances: inventory,
      );
      expect(repeated.map((item) => item.recipeId), ['complete', 'partial']);
      expect(inventory, snapshot);
    });

    test('respeta límite y devuelve vacío sin inventario', () {
      final suggestions = suggestRecipesFromInventory(
        recipes: recipes,
        inventoryBalances: {'egg': Decimal.fromInt(1)},
        limit: 1,
      );
      expect(suggestions, hasLength(1));
      expect(suggestions.single.recipeId, 'partial');
      expect(
        suggestRecipesFromInventory(
          recipes: recipes,
          inventoryBalances: const {},
        ),
        isEmpty,
      );
      expect(
        () => suggestRecipesFromInventory(
          recipes: recipes,
          inventoryBalances: const {},
          limit: 0,
        ),
        throwsArgumentError,
      );
    });
  });

  group('suggestLeftoverReuse', () {
    test('sugiere solo lotes con porciones libres de forma determinista', () {
      final stock = PortionStockSummary(
        rows: [
          PortionStockRow(
            batchId: 3,
            recipeId: 'rice',
            cookedAt: DateTime.utc(2026, 12, 27),
            location: BatchLocation.freezer,
            reservedPortions: Decimal.fromInt(2),
            freePortions: Decimal.fromInt(1),
          ),
          PortionStockRow(
            batchId: 1,
            recipeId: 'stew',
            cookedAt: DateTime.utc(2026, 12, 27),
            location: BatchLocation.fridge,
            reservedPortions: Decimal.fromInt(1),
            freePortions: Decimal.fromInt(0),
          ),
          PortionStockRow(
            batchId: 2,
            recipeId: 'stew',
            cookedAt: DateTime.utc(2026, 12, 27),
            location: BatchLocation.fridge,
            reservedPortions: Decimal.fromInt(0),
            freePortions: Decimal.fromInt(2),
          ),
        ],
      );

      final suggestions = suggestLeftoverReuse(stock);

      expect(suggestions.map((item) => item.batchId), [3, 2]);
      expect(suggestions.first.recipeId, 'rice');
      expect(suggestions.first.freePortions, Decimal.fromInt(1));
      expect(suggestions.first.location, BatchLocation.freezer);
      expect(suggestions.last.recipeId, 'stew');
      expect(suggestions.last.freePortions, Decimal.fromInt(2));
    });
  });
}
