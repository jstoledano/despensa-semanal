import 'dart:io';

import 'package:despensa_optimizer/despensa_optimizer.dart';
import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

SeedCatalog _catalog() {
  return SeedCatalog.fromJsonStrings(
    ingredientsSource: File('test/fixtures/catalog_v1/ingredients.json')
        .readAsStringSync(),
    recipesSource: File('test/fixtures/catalog_v1/recipes.json')
        .readAsStringSync(),
  );
}

Map<String, IngredientPrice> _prices(Map<String, String> values) => {
  for (final entry in values.entries)
    entry.key: IngredientPrice(
      ingredientId: entry.key,
      brand: 'Prueba',
      unitPriceMxn: Decimal.parse(entry.value),
    ),
};

void main() {
  late SeedCatalog catalog;
  late Map<String, Recipe> recipes;
  late Map<String, Ingredient> ingredients;

  setUp(() {
    catalog = _catalog();
    recipes = {for (final recipe in catalog.recipes) recipe.id: recipe};
    ingredients = {for (final item in catalog.ingredients) item.id: item};
  });

  test(
    'propone una alternativa más barata con precio completo y es determinista',
    () {
      final prices = _prices({
        'tuna': '1',
        'lettuce': '0.01',
        'olive_oil': '0.1',
        'egg': '2',
        'tomato': '1',
        'oil': '0.1',
      });
      OptimizationResult run() => optimizeOfflinePlan(
        recipes: recipes,
        ingredients: ingredients,
        planBatches: const {'tuna_salad': 1},
        movements: const [],
        prices: prices,
        presentations: const {},
        budgetMxn: null,
        preferences: UserPreferences(),
      );

      final first = run();
      final second = run();
      expect(first.proposals, isNotEmpty);
      expect(
        first.proposals.map((p) => p.id),
        second.proposals.map((p) => p.id),
      );
      expect(first.currentMetrics.isCostPartial, isFalse);
      expect(first.currentMetrics.costMxn, OptimizerDecimal.parse('37.7'));
      final top = first.proposals.first;
      expect(top.fromRecipeId, 'tuna_salad');
      expect(top.toRecipeId, 'mexican_eggs');
      expect(top.after.costMxn, OptimizerDecimal.parse('5.5'));
      expect(top.decidingPriority, OptimizationPriority.cost);
      expect(top.proposedPlan, {'mexican_eggs': 1});
    },
  );

  test('con precios ausentes marca costo parcial y no inventa comparación', () {
    final movements = [
      InventoryMovement(
        ingredientId: 'egg',
        kind: InventoryMovementKind.entry,
        quantity: Decimal.fromInt(2),
      ),
      InventoryMovement(
        ingredientId: 'tomato',
        kind: InventoryMovementKind.entry,
        quantity: Decimal.parse('1'),
      ),
    ];
    final result = optimizeOfflinePlan(
      recipes: recipes,
      ingredients: ingredients,
      planBatches: const {'tuna_salad': 1},
      movements: movements,
      prices: const {},
      presentations: const {},
      budgetMxn: null,
      preferences: UserPreferences(
        priorityOrder: const [
          OptimizationPriority.cost,
          OptimizationPriority.inventoryUse,
        ],
      ),
    );
    expect(result.currentMetrics.isCostPartial, isTrue);
    expect(result.currentMetrics.costMxn, OptimizerDecimal.parse('0'));
    final proposal = result.proposals.firstWhere(
      (p) => p.toRecipeId == 'mexican_eggs',
    );
    expect(proposal.unknownPriorities, contains(OptimizationPriority.cost));
    expect(
      proposal.unknownPriorities,
      contains(OptimizationPriority.activeTime),
    );
    expect(proposal.decidingPriority, OptimizationPriority.inventoryUse);
    expect(proposal.after.inventoryUsedCount, 2);
  });

  test(
    'excluye candidatos con ingredientes vetados y prefiere configurados',
    () {
      final vetoed = optimizeOfflinePlan(
        recipes: recipes,
        ingredients: ingredients,
        planBatches: const {'tuna_salad': 1},
        movements: const [],
        prices: _prices({
          'tuna': '1',
          'lettuce': '0.01',
          'olive_oil': '0.1',
          'egg': '2',
          'tomato': '1',
          'oil': '0.1',
        }),
        presentations: const {},
        budgetMxn: null,
        preferences: UserPreferences(vetoedIngredientIds: const ['egg']),
      );
      expect(
        vetoed.proposals.map((p) => p.toRecipeId),
        isNot(contains('mexican_eggs')),
      );

      final preferred = optimizeOfflinePlan(
        recipes: recipes,
        ingredients: ingredients,
        planBatches: const {'tuna_salad': 1},
        movements: const [],
        prices: const {},
        presentations: const {},
        budgetMxn: null,
        preferences: UserPreferences(
          priorityOrder: const [OptimizationPriority.preferences],
          preferredIngredientIds: const ['egg'],
        ),
      );
      final proposal = preferred.proposals.firstWhere(
        (p) => p.toRecipeId == 'mexican_eggs',
      );
      expect(proposal.decidingPriority, OptimizationPriority.preferences);
      expect(proposal.after.preferredIngredientCount, 1);
    },
  );

  test('reutiliza sobrantes preparados como criterio de prioridad', () {
    final result = optimizeOfflinePlan(
      recipes: recipes,
      ingredients: ingredients,
      planBatches: const {'tuna_salad': 1},
      movements: const [],
      prices: const {},
      presentations: const {},
      budgetMxn: null,
      preferences: UserPreferences(
        priorityOrder: const [OptimizationPriority.leftovers],
      ),
      leftoverRecipeIds: const ['mexican_eggs'],
    );
    final proposal = result.proposals.firstWhere(
      (p) => p.toRecipeId == 'mexican_eggs',
    );
    expect(proposal.decidingPriority, OptimizationPriority.leftovers);
    expect(proposal.after.leftoverMatchCount, 1);
  });
}
