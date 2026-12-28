import 'decimal.dart';
import 'validation.dart';

final class RecipePlanItem {
  RecipePlanItem({required this.recipeId, required this.batches}) {
    validateStableId(recipeId, field: 'recipe_id');
    if (batches <= 0) {
      throw ArgumentError.value(batches, 'batches', 'must be positive');
    }
  }

  final String recipeId;
  final int batches;

  @override
  bool operator ==(Object other) =>
      other is RecipePlanItem &&
      other.recipeId == recipeId &&
      other.batches == batches;

  @override
  int get hashCode => Object.hash(recipeId, batches);
}

final class InventoryMovement {
  InventoryMovement({
    this.id,
    required this.ingredientId,
    required this.kind,
    required Decimal quantity,
  }) : quantity = quantity {
    validateStableId(ingredientId, field: 'ingredient_id');
    switch (kind) {
      case InventoryMovementKind.entry:
      case InventoryMovementKind.consumption:
      case InventoryMovementKind.waste:
        if (!quantity.isPositive) {
          throw ArgumentError.value(
            quantity.toString(),
            'quantity',
            'must be positive for ${kind.code}',
          );
        }
      case InventoryMovementKind.adjustment:
        if (quantity.isZero) {
          throw ArgumentError.value(
            quantity.toString(),
            'quantity',
            'must not be zero for adjustment',
          );
        }
    }
  }

  final int? id;
  final String ingredientId;
  final InventoryMovementKind kind;
  final Decimal quantity;

  Decimal get delta => switch (kind) {
    InventoryMovementKind.entry => quantity,
    InventoryMovementKind.consumption => -quantity,
    InventoryMovementKind.waste => -quantity,
    InventoryMovementKind.adjustment => quantity,
  };

  InventoryMovement withId(int movementId) => InventoryMovement(
    id: movementId,
    ingredientId: ingredientId,
    kind: kind,
    quantity: quantity,
  );

  @override
  bool operator ==(Object other) =>
      other is InventoryMovement &&
      other.id == id &&
      other.ingredientId == ingredientId &&
      other.kind == kind &&
      other.quantity == quantity;

  @override
  int get hashCode => Object.hash(id, ingredientId, kind, quantity);
}

enum InventoryMovementKind {
  entry('entry', 'Entrada'),
  adjustment('adjustment', 'Ajuste'),
  consumption('consumption', 'Consumo'),
  waste('waste', 'Merma');

  const InventoryMovementKind(this.code, this.label);

  final String code;
  final String label;

  static InventoryMovementKind fromCode(String code) {
    for (final kind in values) {
      if (kind.code == code) {
        return kind;
      }
    }
    throw FormatException('Unknown inventory movement kind: $code');
  }
}

Decimal applyInventoryMovement(Decimal current, InventoryMovement movement) {
  if (current.isNegative) {
    throw ArgumentError.value(current.toString(), 'current', 'must be >= 0');
  }
  final next = current + movement.delta;
  if (next.isNegative) {
    throw StateError(
      'Movement would leave negative stock for ${movement.ingredientId}',
    );
  }
  return next;
}

Decimal inventoryBalanceFor(
  String ingredientId,
  Iterable<InventoryMovement> movements,
) {
  var balance = Decimal.fromInt(0);
  for (final movement in movements) {
    if (movement.ingredientId != ingredientId) {
      continue;
    }
    balance = applyInventoryMovement(balance, movement);
  }
  return balance;
}

Map<String, Decimal> inventoryBalances(Iterable<InventoryMovement> movements) {
  final balances = <String, Decimal>{};
  for (final movement in movements) {
    final current = balances[movement.ingredientId] ?? Decimal.fromInt(0);
    balances[movement.ingredientId] = applyInventoryMovement(current, movement);
  }
  return Map.unmodifiable(balances);
}

final class IngredientPrice {
  IngredientPrice({
    required this.ingredientId,
    required this.brand,
    required this.unitPriceMxn,
  }) {
    validateStableId(ingredientId, field: 'ingredient_id');
    validateNonEmptyText(brand, field: 'brand');
    if (!unitPriceMxn.isPositive) {
      throw ArgumentError.value(
        unitPriceMxn.toString(),
        'unit_price_mxn',
        'must be positive',
      );
    }
  }

  final String ingredientId;
  final String brand;
  final Decimal unitPriceMxn;

  @override
  bool operator ==(Object other) =>
      other is IngredientPrice &&
      other.ingredientId == ingredientId &&
      other.brand == brand &&
      other.unitPriceMxn == unitPriceMxn;

  @override
  int get hashCode => Object.hash(ingredientId, brand, unitPriceMxn);
}
