enum OptimizationPriority {
  cost('cost'),
  activeTime('active_time'),
  totalTime('total_time'),
  ingredientsToBuy('ingredients_to_buy'),
  inventoryUse('inventory_use'),
  leftovers('leftovers'),
  variety('variety'),
  preferences('preferences');

  const OptimizationPriority(this.code);

  final String code;

  static OptimizationPriority fromCode(String code) {
    for (final priority in values) {
      if (priority.code == code) {
        return priority;
      }
    }
    throw FormatException('Unknown optimization priority: $code');
  }

  static List<OptimizationPriority> normalizeOrder(
    Iterable<OptimizationPriority> requested,
  ) {
    final result = <OptimizationPriority>[];
    for (final priority in requested) {
      if (!result.contains(priority)) {
        result.add(priority);
      }
    }
    for (final priority in defaultOptimizationPriorities) {
      if (!result.contains(priority)) {
        result.add(priority);
      }
    }
    return List.unmodifiable(result);
  }
}

const List<OptimizationPriority> defaultOptimizationPriorities = [
  OptimizationPriority.cost,
  OptimizationPriority.activeTime,
  OptimizationPriority.totalTime,
  OptimizationPriority.ingredientsToBuy,
  OptimizationPriority.inventoryUse,
  OptimizationPriority.leftovers,
  OptimizationPriority.variety,
  OptimizationPriority.preferences,
];
