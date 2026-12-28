import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/domain/shopping.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Recipe recipeWithChicken({int baseServings = 1}) => Recipe(
    id: 'chicken_plate',
    name: 'Pollo sencillo',
    instructions: 'Cocinar el pollo.',
    baseServings: baseServings,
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
  );

  group('Lista de compras neta', () {
    test('60 g por ración, 3 consumos para 2 personas = 360 g exactos', () {
      final needed = totals({recipeWithChicken(): 6});
      expect(needed['chicken'], Decimal.fromInt(360));

      final lines = buildShoppingLines(
        requiredAmounts: needed,
        units: const {'chicken': CanonicalUnit.gram},
        availableAmounts: const {},
        prices: const {},
      );
      expect(lines.single.netAmount, Decimal.fromInt(360));
      expect(lines.single.isMissingPrice, isTrue);
    });

    test('descuenta inventario y nunca produce negativos', () {
      final partial = buildShoppingLines(
        requiredAmounts: {'chicken': Decimal.fromInt(360)},
        units: const {'chicken': CanonicalUnit.gram},
        availableAmounts: {'chicken': Decimal.fromInt(100)},
        prices: const {},
      );
      expect(partial.single.netAmount, Decimal.fromInt(260));
      expect(partial.single.availableAmount, Decimal.fromInt(100));

      final covered = buildShoppingLines(
        requiredAmounts: {'chicken': Decimal.fromInt(360)},
        units: const {'chicken': CanonicalUnit.gram},
        availableAmounts: {'chicken': Decimal.fromInt(500)},
        prices: const {},
      );
      expect(covered.single.netAmount, Decimal.fromInt(0));
      expect(covered.single.isCovered, isTrue);
      expect(covered.single.subtotalMxn, Decimal.fromInt(0));
    });

    test('precio faltante produce total parcial y presupuesto desconocido', () {
      final lines = buildShoppingLines(
        requiredAmounts: {
          'chicken': Decimal.fromInt(360),
          'egg': Decimal.fromInt(4),
        },
        units: const {
          'chicken': CanonicalUnit.gram,
          'egg': CanonicalUnit.piece,
        },
        availableAmounts: const {},
        prices: {
          'chicken': IngredientPrice(
            ingredientId: 'chicken',
            brand: 'Marca local',
            unitPriceMxn: Decimal.parse('0.05'),
          ),
        },
      );
      final summary = summarizeShopping(lines, budgetMxn: Decimal.fromInt(100));
      expect(summary.isTotalPartial, isTrue);
      expect(summary.knownTotalMxn, Decimal.parse('18'));
      expect(summary.budgetStatus, BudgetStatus.unknown);

      final complete = buildShoppingLines(
        requiredAmounts: {
          'chicken': Decimal.fromInt(360),
          'egg': Decimal.fromInt(4),
        },
        units: const {
          'chicken': CanonicalUnit.gram,
          'egg': CanonicalUnit.piece,
        },
        availableAmounts: const {},
        prices: {
          'chicken': IngredientPrice(
            ingredientId: 'chicken',
            brand: 'Marca local',
            unitPriceMxn: Decimal.parse('0.05'),
          ),
          'egg': IngredientPrice(
            ingredientId: 'egg',
            brand: 'Rancho',
            unitPriceMxn: Decimal.fromInt(3),
          ),
        },
      );
      final within = summarizeShopping(
        complete,
        budgetMxn: Decimal.fromInt(30),
      );
      expect(within.isTotalPartial, isFalse);
      expect(within.knownTotalMxn, Decimal.fromInt(30));
      expect(within.budgetStatus, BudgetStatus.withinBudget);

      final exceeded = summarizeShopping(
        complete,
        budgetMxn: Decimal.parse('29.99'),
      );
      expect(exceeded.budgetStatus, BudgetStatus.exceeded);
    });
  });

  group('Inventario', () {
    test('acumula entradas, ajustes y mermas sin saldo negativo', () {
      final movements = [
        InventoryMovement(
          ingredientId: 'chicken',
          kind: InventoryMovementKind.entry,
          quantity: Decimal.fromInt(500),
        ),
        InventoryMovement(
          ingredientId: 'chicken',
          kind: InventoryMovementKind.waste,
          quantity: Decimal.fromInt(100),
        ),
        InventoryMovement(
          ingredientId: 'chicken',
          kind: InventoryMovementKind.adjustment,
          quantity: Decimal.parse('-50'),
        ),
        InventoryMovement(
          ingredientId: 'egg',
          kind: InventoryMovementKind.entry,
          quantity: Decimal.fromInt(6),
        ),
      ];
      final balances = inventoryBalances(movements);
      expect(balances['chicken'], Decimal.fromInt(350));
      expect(balances['egg'], Decimal.fromInt(6));

      expect(
        () => applyInventoryMovement(
          Decimal.fromInt(10),
          InventoryMovement(
            ingredientId: 'egg',
            kind: InventoryMovementKind.waste,
            quantity: Decimal.fromInt(11),
          ),
        ),
        throwsStateError,
      );
    });

    test('valida signos y cantidades de movimientos', () {
      expect(
        () => InventoryMovement(
          ingredientId: 'egg',
          kind: InventoryMovementKind.entry,
          quantity: Decimal.fromInt(0),
        ),
        throwsArgumentError,
      );
      expect(
        () => InventoryMovement(
          ingredientId: 'egg',
          kind: InventoryMovementKind.waste,
          quantity: Decimal.parse('-1'),
        ),
        throwsArgumentError,
      );
      expect(
        () => InventoryMovement(
          ingredientId: 'egg',
          kind: InventoryMovementKind.adjustment,
          quantity: Decimal.fromInt(0),
        ),
        throwsArgumentError,
      );
    });
  });

  group('Plan y precios', () {
    test('ración de plan escala por base_servings', () {
      final recipe = recipeWithChicken(baseServings: 2);
      final item = RecipePlanItem(recipeId: recipe.id, batches: 3);
      expect(item.batches * recipe.baseServings, 6);
    });

    test('precio exige marca y valor MXN positivo', () {
      expect(
        () => IngredientPrice(
          ingredientId: 'egg',
          brand: ' ',
          unitPriceMxn: Decimal.fromInt(3),
        ),
        throwsArgumentError,
      );
      expect(
        () => IngredientPrice(
          ingredientId: 'egg',
          brand: 'Rancho',
          unitPriceMxn: Decimal.fromInt(0),
        ),
        throwsArgumentError,
      );
    });
  });
}
