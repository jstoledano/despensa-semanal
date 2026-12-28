import 'canonical_unit.dart';
import 'decimal.dart';
import 'preparation.dart';
import 'recipe.dart';

final class PortionStockRow {
  PortionStockRow({
    required this.batchId,
    required this.recipeId,
    required this.cookedAt,
    required this.location,
    required this.reservedPortions,
    required this.freePortions,
  }) {
    if (batchId <= 0) {
      throw ArgumentError.value(batchId, 'batch_id', 'must be positive');
    }
    if (reservedPortions.isNegative || freePortions.isNegative) {
      throw ArgumentError('Portion stock amounts must be >= 0');
    }
  }

  final int batchId;
  final String recipeId;
  final DateTime cookedAt;
  final BatchLocation location;
  final Decimal reservedPortions;
  final Decimal freePortions;

  Decimal get totalPortions => reservedPortions + freePortions;
  bool get hasReserved => reservedPortions.isPositive;
  bool get hasFree => freePortions.isPositive;
}

final class PortionStockSummary {
  PortionStockSummary({required Iterable<PortionStockRow> rows})
    : rows = List.unmodifiable(rows);

  final List<PortionStockRow> rows;

  bool get isEmpty => rows.isEmpty;

  Decimal get totalReserved {
    var total = Decimal.fromInt(0);
    for (final row in rows) {
      total = total + row.reservedPortions;
    }
    return total;
  }

  Decimal get totalFree {
    var total = Decimal.fromInt(0);
    for (final row in rows) {
      total = total + row.freePortions;
    }
    return total;
  }
}

PortionStockSummary summarizePortionStock({
  required Iterable<PreparedBatch> batches,
  required Iterable<BatchMovement> movements,
  required Iterable<MealAssignment> assignments,
}) {
  final physical = batchPhysicalBalances(movements);
  final reserved = batchReservedBalances(assignments);
  final rows = <PortionStockRow>[];
  for (final batch in batches) {
    final id = batch.id;
    if (id == null) {
      continue;
    }
    final onHand = physical[id] ?? Decimal.fromInt(0);
    if (!onHand.isPositive) {
      continue;
    }
    final reservedPortions = reserved[id] ?? Decimal.fromInt(0);
    if (reservedPortions > onHand) {
      throw StateError('Reserved portions exceed stock for batch $id');
    }
    rows.add(
      PortionStockRow(
        batchId: id,
        recipeId: batch.recipeId,
        cookedAt: batch.cookedAt,
        location: batch.location,
        reservedPortions: reservedPortions,
        freePortions: onHand - reservedPortions,
      ),
    );
  }
  rows.sort((a, b) {
    final byRecipe = a.recipeId.compareTo(b.recipeId);
    if (byRecipe != 0) {
      return byRecipe;
    }
    return a.batchId.compareTo(b.batchId);
  });
  return PortionStockSummary(rows: rows);
}

final class ConsumptionDay {
  ConsumptionDay({
    required DateTime date,
    required Iterable<MealAssignment> assignments,
  }) : date = dateOnly(date),
       assignments = List.unmodifiable(assignments) {
    if (this.assignments.isEmpty) {
      throw ArgumentError.value(
        assignments,
        'assignments',
        'must not be empty',
      );
    }
  }

  final DateTime date;
  final List<MealAssignment> assignments;

  Decimal get totalPortions {
    var total = Decimal.fromInt(0);
    for (final assignment in assignments) {
      total = total + assignment.portions;
    }
    return total;
  }
}

List<ConsumptionDay> upcomingConsumptionDays(
  Iterable<MealAssignment> assignments, {
  required DateTime fromDate,
}) {
  final start = dateOnly(fromDate);
  final active = assignments
      .where(
        (assignment) =>
            assignment.status == AssignmentStatus.active &&
            !assignment.date.isBefore(start),
      )
      .toList();
  active.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    if (byDate != 0) {
      return byDate;
    }
    return (a.id ?? 0).compareTo(b.id ?? 0);
  });
  final days = <ConsumptionDay>[];
  for (final assignment in active) {
    if (days.isNotEmpty && days.last.date == assignment.date) {
      days[days.length - 1] = ConsumptionDay(
        date: assignment.date,
        assignments: [...days.last.assignments, assignment],
      );
    } else {
      days.add(
        ConsumptionDay(date: assignment.date, assignments: [assignment]),
      );
    }
  }
  return List.unmodifiable(days);
}

final class IngredientAvailability {
  IngredientAvailability({
    required this.ingredientId,
    required this.unit,
    required this.requiredAmount,
    required this.availableAmount,
    required this.shortfall,
  }) {
    if (!requiredAmount.isPositive) {
      throw ArgumentError.value(
        requiredAmount.toString(),
        'required_amount',
        'must be positive',
      );
    }
    if (availableAmount.isNegative || shortfall.isNegative) {
      throw ArgumentError('Availability amounts must be >= 0');
    }
  }

  final String ingredientId;
  final CanonicalUnit unit;
  final Decimal requiredAmount;
  final Decimal availableAmount;
  final Decimal shortfall;

  bool get isCovered => shortfall.isZero;
  bool get hasAvailable => availableAmount.isPositive;
}

final class RecipeSuggestion {
  RecipeSuggestion({
    required this.recipeId,
    required this.recipeName,
    required this.baseServings,
    required Iterable<IngredientAvailability> ingredients,
  }) : ingredients = List.unmodifiable(ingredients);

  final String recipeId;
  final String recipeName;
  final int baseServings;
  final List<IngredientAvailability> ingredients;

  List<IngredientAvailability> get availableIngredients => [
    for (final item in ingredients)
      if (item.hasAvailable) item,
  ];

  List<IngredientAvailability> get coveredIngredients => [
    for (final item in ingredients)
      if (item.isCovered) item,
  ];

  List<IngredientAvailability> get missingIngredients => [
    for (final item in ingredients)
      if (!item.isCovered) item,
  ];

  int get availableCount => availableIngredients.length;
  int get missingCount => missingIngredients.length;
  int get coveredCount => coveredIngredients.length;
  int get totalIngredientCount => ingredients.length;
  bool get isFullyCovered => missingCount == 0;
}

List<RecipeSuggestion> suggestRecipesFromInventory({
  required Iterable<Recipe> recipes,
  required Map<String, Decimal> inventoryBalances,
  int? limit,
}) {
  if (limit != null && limit <= 0) {
    throw ArgumentError.value(limit, 'limit', 'must be positive');
  }
  final suggestions = <RecipeSuggestion>[];
  for (final recipe in recipes) {
    final items = <IngredientAvailability>[];
    for (final item in recipe.ingredients) {
      final requiredAmount = item.quantity.amount;
      final availableAmount =
          inventoryBalances[item.ingredientId] ?? Decimal.fromInt(0);
      final difference = requiredAmount - availableAmount;
      final shortfall = difference.isNegative ? Decimal.fromInt(0) : difference;
      items.add(
        IngredientAvailability(
          ingredientId: item.ingredientId,
          unit: item.quantity.unit,
          requiredAmount: requiredAmount,
          availableAmount: availableAmount,
          shortfall: shortfall,
        ),
      );
    }
    final suggestion = RecipeSuggestion(
      recipeId: recipe.id,
      recipeName: recipe.name,
      baseServings: recipe.baseServings,
      ingredients: items,
    );
    if (suggestion.availableCount == 0) {
      continue;
    }
    suggestions.add(suggestion);
  }
  suggestions.sort((a, b) {
    final byMissing = a.missingCount.compareTo(b.missingCount);
    if (byMissing != 0) {
      return byMissing;
    }
    final byAvailable = b.availableCount.compareTo(a.availableCount);
    if (byAvailable != 0) {
      return byAvailable;
    }
    final byTotal = b.totalIngredientCount.compareTo(a.totalIngredientCount);
    if (byTotal != 0) {
      return byTotal;
    }
    final byName = a.recipeName.compareTo(b.recipeName);
    if (byName != 0) {
      return byName;
    }
    return a.recipeId.compareTo(b.recipeId);
  });
  if (limit != null && suggestions.length > limit) {
    return List.unmodifiable(suggestions.take(limit));
  }
  return List.unmodifiable(suggestions);
}

final class LeftoverSuggestion {
  LeftoverSuggestion({
    required this.batchId,
    required this.recipeId,
    required this.freePortions,
    required this.location,
  }) {
    if (!freePortions.isPositive) {
      throw ArgumentError.value(
        freePortions.toString(),
        'free_portions',
        'must be positive',
      );
    }
  }

  final int batchId;
  final String recipeId;
  final Decimal freePortions;
  final BatchLocation location;
}

List<LeftoverSuggestion> suggestLeftoverReuse(PortionStockSummary stock) {
  final suggestions = <LeftoverSuggestion>[];
  for (final row in stock.rows) {
    if (!row.hasFree) {
      continue;
    }
    suggestions.add(
      LeftoverSuggestion(
        batchId: row.batchId,
        recipeId: row.recipeId,
        freePortions: row.freePortions,
        location: row.location,
      ),
    );
  }
  suggestions.sort((a, b) {
    final byRecipe = a.recipeId.compareTo(b.recipeId);
    if (byRecipe != 0) {
      return byRecipe;
    }
    return a.batchId.compareTo(b.batchId);
  });
  return List.unmodifiable(suggestions);
}
