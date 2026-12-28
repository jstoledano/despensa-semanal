import 'package:despensa_optimizer/despensa_optimizer.dart';

import 'decimal.dart';
import 'ingredient.dart';
import 'purchase_presentation.dart';
import 'recipe.dart';
import 'shopping.dart';
import 'user_data.dart';
import 'user_preferences.dart';

OptimizationResult optimizeOfflinePlan({
  required Map<String, Recipe> recipes,
  required Map<String, Ingredient> ingredients,
  required Map<String, int> planBatches,
  required Iterable<InventoryMovement> movements,
  required Map<String, IngredientPrice> prices,
  required Map<String, PurchasePresentation> presentations,
  required Decimal? budgetMxn,
  required UserPreferences preferences,
  Iterable<String> leftoverRecipeIds = const [],
  PlanOptimizer? optimizer,
}) {
  final units = {
    for (final ingredient in ingredients.values)
      ingredient.id: ingredient.canonicalUnit,
  };
  final balances = inventoryBalances(movements);
  final leftovers = leftoverRecipeIds.toSet();
  final knownPlan = <String, int>{
    for (final entry in planBatches.entries)
      if (entry.value > 0 && recipes.containsKey(entry.key))
        entry.key: entry.value,
  };

  PlanMetrics evaluate(Map<String, int> plan) {
    final planByRecipe = <Recipe, int>{};
    for (final entry in plan.entries) {
      final recipe = recipes[entry.key];
      if (recipe == null || entry.value <= 0) {
        continue;
      }
      planByRecipe[recipe] = entry.value;
    }
    final requiredAmounts = totals(planByRecipe);
    final lines = buildShoppingLines(
      requiredAmounts: requiredAmounts,
      units: units,
      availableAmounts: balances,
      prices: prices,
      presentations: presentations,
    );
    final summary = summarizeShopping(lines, budgetMxn: budgetMxn);
    final missingPriceCount = lines
        .where((line) => !line.isCovered && line.isMissingPrice)
        .length;
    final ingredientsToBuy = lines.where((line) => !line.isCovered).length;
    final inventoryUsed = lines
        .where((line) => line.availableAmount.isPositive)
        .length;
    final inventoryCovered = lines
        .where((line) => line.isCovered && line.requiredAmount.isPositive)
        .length;
    var leftoverMatches = 0;
    var totalBatches = 0;
    for (final entry in planByRecipe.entries) {
      totalBatches += entry.value;
      if (leftovers.contains(entry.key.id)) {
        leftoverMatches += entry.value;
      }
    }
    final preferredCount = requiredAmounts.keys
        .where(preferences.preferredIngredientIds.contains)
        .length;
    final vetoedCount = requiredAmounts.keys
        .where(preferences.vetoedIngredientIds.contains)
        .length;
    int? activeMinutes = 0;
    int? totalMinutes = 0;
    for (final entry in planByRecipe.entries) {
      final recipe = entry.key;
      if (recipe.activeMinutes == null) {
        activeMinutes = null;
      } else if (activeMinutes != null) {
        activeMinutes += recipe.activeMinutes! * entry.value;
      }
      if (recipe.totalMinutes == null) {
        totalMinutes = null;
      } else if (totalMinutes != null) {
        totalMinutes += recipe.totalMinutes! * entry.value;
      }
    }
    return PlanMetrics(
      costMxn: OptimizerDecimal.parse(summary.knownTotalMxn.toString()),
      isCostPartial: summary.isTotalPartial,
      missingPriceCount: missingPriceCount,
      ingredientsToBuyCount: ingredientsToBuy,
      inventoryUsedCount: inventoryUsed,
      inventoryCoveredCount: inventoryCovered,
      leftoverMatchCount: leftoverMatches,
      preferredIngredientCount: preferredCount,
      vetoedIngredientCount: vetoedCount,
      varietyCount: planByRecipe.length,
      repetitionCount: totalBatches - planByRecipe.length,
      activeMinutes: activeMinutes,
      totalMinutes: totalMinutes,
      totalBatches: totalBatches,
    );
  }

  final options = [
    for (final recipe in recipes.values)
      OptimizerRecipeOption(
        recipeId: recipe.id,
        ingredientIds: recipe.ingredients.map((item) => item.ingredientId),
      ),
  ];
  final engine = optimizer ?? PlanOptimizer();
  return engine.optimize(
    currentPlan: knownPlan,
    options: options,
    evaluate: evaluate,
    priorityOrder: preferences.priorityOrder,
    vetoedIngredientIds: preferences.vetoedIngredientIds,
  );
}
