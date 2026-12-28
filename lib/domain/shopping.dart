import 'domain.dart';
import 'validation.dart';

Map<String, Decimal> totals(Map<Recipe, int> batches) {
  final result = <String, Decimal>{};
  for (final entry in batches.entries) {
    if (entry.value < 0) throw ArgumentError.value(entry.value);
    if (entry.value == 0) continue;
    for (final item in entry.key.ingredients) {
      final amount = item.quantity.amount * Decimal.fromInt(entry.value);
      result.update(
        item.ingredientId,
        (old) => old + amount,
        ifAbsent: () => amount,
      );
    }
  }
  return result;
}

Decimal netRequiredAmount({
  required Decimal requiredAmount,
  required Decimal availableAmount,
}) {
  if (requiredAmount.isNegative) {
    throw ArgumentError.value(
      requiredAmount.toString(),
      'required_amount',
      'must be >= 0',
    );
  }
  if (availableAmount.isNegative) {
    throw ArgumentError.value(
      availableAmount.toString(),
      'available_amount',
      'must be >= 0',
    );
  }
  final difference = requiredAmount - availableAmount;
  return difference.isNegative ? Decimal.fromInt(0) : difference;
}

Decimal purchaseQuantityFor({
  required Decimal netAmount,
  PurchasePresentation? presentation,
}) {
  if (netAmount.isNegative) {
    throw ArgumentError.value(
      netAmount.toString(),
      'net_amount',
      'must be >= 0',
    );
  }
  if (netAmount.isZero || presentation == null || !presentation.isPackage) {
    return netAmount;
  }
  final packageAmount = presentation.packageAmount!;
  final packages = netAmount.ceilDivide(packageAmount);
  return packageAmount * Decimal.fromInt(packages);
}

final class ShoppingLine {
  ShoppingLine({
    required this.ingredientId,
    required this.unit,
    required this.requiredAmount,
    required this.availableAmount,
    required this.netAmount,
    this.unitPriceMxn,
    this.presentation,
  }) {
    validateStableId(ingredientId, field: 'ingredient_id');
    if (requiredAmount.isNegative || availableAmount.isNegative) {
      throw ArgumentError('Shopping amounts must be >= 0');
    }
    final expected = netRequiredAmount(
      requiredAmount: requiredAmount,
      availableAmount: availableAmount,
    );
    if (netAmount != expected) {
      throw ArgumentError('net_amount must equal max(0, required - available)');
    }
    if (unitPriceMxn != null && !unitPriceMxn!.isPositive) {
      throw ArgumentError.value(
        unitPriceMxn.toString(),
        'unit_price_mxn',
        'must be positive',
      );
    }
    final selected = presentation;
    if (selected != null) {
      if (selected.ingredientId != ingredientId) {
        throw ArgumentError.value(
          selected.ingredientId,
          'presentation.ingredient_id',
          'must match shopping line ingredient',
        );
      }
      final packagePrice = selected.packagePriceMxn;
      if (packagePrice != null && !packagePrice.isPositive) {
        throw ArgumentError.value(
          packagePrice.toString(),
          'package_price_mxn',
          'must be positive',
        );
      }
    }
  }

  final String ingredientId;
  final CanonicalUnit unit;
  final Decimal requiredAmount;
  final Decimal availableAmount;
  final Decimal netAmount;
  final Decimal? unitPriceMxn;
  final PurchasePresentation? presentation;

  bool get isCovered => netAmount.isZero;
  bool get usesPackage => (presentation?.isPackage ?? false) && !isCovered;

  int get packageCount =>
      usesPackage ? netAmount.ceilDivide(presentation!.packageAmount!) : 0;

  Decimal get purchaseAmount {
    if (isCovered) {
      return Decimal.fromInt(0);
    }
    if (usesPackage) {
      return presentation!.packageAmount! * Decimal.fromInt(packageCount);
    }
    return netAmount;
  }

  Decimal get surplusAmount => purchaseAmount - netAmount;

  bool get isMissingPrice {
    if (isCovered) {
      return false;
    }
    if (usesPackage) {
      return presentation!.packagePriceMxn == null;
    }
    return unitPriceMxn == null;
  }

  Decimal? get subtotalMxn {
    if (isCovered) {
      return Decimal.fromInt(0);
    }
    if (usesPackage) {
      final packagePrice = presentation!.packagePriceMxn;
      if (packagePrice == null) {
        return null;
      }
      return packagePrice * Decimal.fromInt(packageCount);
    }
    final price = unitPriceMxn;
    if (price == null) {
      return null;
    }
    return netAmount * price;
  }
}

enum BudgetStatus {
  unknown('unknown'),
  withinBudget('within_budget'),
  exceeded('exceeded');

  const BudgetStatus(this.code);

  final String code;
}

final class ShoppingSummary {
  ShoppingSummary({
    required Iterable<ShoppingLine> lines,
    required this.knownTotalMxn,
    required this.isTotalPartial,
    required this.budgetMxn,
    required this.budgetStatus,
  }) : lines = List.unmodifiable(lines);

  final List<ShoppingLine> lines;
  final Decimal knownTotalMxn;
  final bool isTotalPartial;
  final Decimal? budgetMxn;
  final BudgetStatus budgetStatus;

  Iterable<ShoppingLine> get pendingLines =>
      lines.where((line) => !line.isCovered);
}

List<ShoppingLine> buildShoppingLines({
  required Map<String, Decimal> requiredAmounts,
  required Map<String, CanonicalUnit> units,
  required Map<String, Decimal> availableAmounts,
  required Map<String, IngredientPrice> prices,
  Map<String, PurchasePresentation> presentations = const {},
}) {
  for (final entry in availableAmounts.entries) {
    if (entry.value.isNegative) {
      throw ArgumentError.value(
        entry.value.toString(),
        'available_amounts',
        'negative stock for ${entry.key}',
      );
    }
  }
  final ids = requiredAmounts.keys.toList()..sort();
  final lines = <ShoppingLine>[];
  for (final id in ids) {
    final requiredAmount = requiredAmounts[id]!;
    if (requiredAmount.isNegative) {
      throw ArgumentError.value(
        requiredAmount.toString(),
        'required_amounts',
        'negative requirement for $id',
      );
    }
    final unit = units[id];
    if (unit == null) {
      throw ArgumentError('Unknown unit for ingredient $id');
    }
    final availableAmount = availableAmounts[id] ?? Decimal.fromInt(0);
    final net = netRequiredAmount(
      requiredAmount: requiredAmount,
      availableAmount: availableAmount,
    );
    lines.add(
      ShoppingLine(
        ingredientId: id,
        unit: unit,
        requiredAmount: requiredAmount,
        availableAmount: availableAmount,
        netAmount: net,
        unitPriceMxn: prices[id]?.unitPriceMxn,
        presentation: presentations[id],
      ),
    );
  }
  return lines;
}

ShoppingSummary summarizeShopping(
  Iterable<ShoppingLine> lines, {
  Decimal? budgetMxn,
}) {
  if (budgetMxn != null && budgetMxn.isNegative) {
    throw ArgumentError.value(
      budgetMxn.toString(),
      'budget_mxn',
      'must be >= 0',
    );
  }
  final lineList = List<ShoppingLine>.unmodifiable(lines);
  var knownTotal = Decimal.fromInt(0);
  var partial = false;
  for (final line in lineList) {
    if (line.isCovered) {
      continue;
    }
    final subtotal = line.subtotalMxn;
    if (subtotal == null) {
      partial = true;
      continue;
    }
    knownTotal = knownTotal + subtotal;
  }
  var status = BudgetStatus.unknown;
  if (!partial && budgetMxn != null) {
    status = knownTotal <= budgetMxn
        ? BudgetStatus.withinBudget
        : BudgetStatus.exceeded;
  }
  return ShoppingSummary(
    lines: lineList,
    knownTotalMxn: knownTotal,
    isTotalPartial: partial,
    budgetMxn: budgetMxn,
    budgetStatus: status,
  );
}
