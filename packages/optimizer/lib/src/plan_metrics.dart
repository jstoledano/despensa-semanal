import 'optimizer_decimal.dart';

/// Explicit, unit-labelled metrics used to compare a plan against an alternative.
///
/// Cost is MXN over actually purchasable amounts. When [isCostPartial] is true
/// the engine never ranks plans by cost to avoid misleading comparisons.
final class PlanMetrics {
  PlanMetrics({
    required this.costMxn,
    required this.isCostPartial,
    required this.missingPriceCount,
    required this.ingredientsToBuyCount,
    required this.inventoryUsedCount,
    required this.inventoryCoveredCount,
    required this.leftoverMatchCount,
    required this.preferredIngredientCount,
    required this.vetoedIngredientCount,
    required this.varietyCount,
    required this.repetitionCount,
    required this.activeMinutes,
    required this.totalMinutes,
    required this.totalBatches,
  }) {
    if (costMxn.isNegative) {
      throw ArgumentError.value(
        costMxn.toString(),
        'cost_mxn',
        'must be >= 0',
      );
    }
    if (missingPriceCount < 0 ||
        ingredientsToBuyCount < 0 ||
        inventoryUsedCount < 0 ||
        inventoryCoveredCount < 0 ||
        leftoverMatchCount < 0 ||
        preferredIngredientCount < 0 ||
        vetoedIngredientCount < 0 ||
        varietyCount < 0 ||
        repetitionCount < 0 ||
        totalBatches < 0) {
      throw ArgumentError('Plan metric counts must be >= 0');
    }
    if (activeMinutes != null && activeMinutes! < 0) {
      throw ArgumentError.value(
        activeMinutes,
        'active_minutes',
        'must be >= 0',
      );
    }
    if (totalMinutes != null && totalMinutes! < 0) {
      throw ArgumentError.value(totalMinutes, 'total_minutes', 'must be >= 0');
    }
  }

  final OptimizerDecimal costMxn;
  final bool isCostPartial;
  final int missingPriceCount;
  final int ingredientsToBuyCount;
  final int inventoryUsedCount;
  final int inventoryCoveredCount;
  final int leftoverMatchCount;
  final int preferredIngredientCount;
  final int vetoedIngredientCount;
  final int varietyCount;
  final int repetitionCount;
  final int? activeMinutes;
  final int? totalMinutes;
  final int totalBatches;
}
