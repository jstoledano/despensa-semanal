import 'canonical_unit.dart';
import 'decimal.dart';
import 'recipe.dart';
import 'validation.dart';

DateTime dateOnly(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);

String formatIsoDate(DateTime value) {
  final date = dateOnly(value);
  final year = date.year.toString().padLeft(4, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

DateTime parseIsoDate(String source) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(source);
  if (match == null) {
    throw FormatException('Invalid date: $source', source);
  }
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final parsed = DateTime.utc(year, month, day);
  if (parsed.year != year || parsed.month != month || parsed.day != day) {
    throw FormatException('Invalid date: $source', source);
  }
  return parsed;
}

enum BatchLocation {
  fridge('fridge', 'Refrigerador'),
  freezer('freezer', 'Congelador'),
  other('other', 'Otro');

  const BatchLocation(this.code, this.label);

  final String code;
  final String label;

  static BatchLocation fromCode(String code) {
    for (final location in values) {
      if (location.code == code) {
        return location;
      }
    }
    throw FormatException('Unknown batch location: $code');
  }
}

enum BatchMovementKind {
  production('production', 'Producción'),
  adjustment('adjustment', 'Ajuste'),
  consume('consume', 'Consumo'),
  waste('waste', 'Merma'),
  reuse('reuse', 'Uso en otra preparación'),
  transfer('transfer', 'Traslado');

  const BatchMovementKind(this.code, this.label);

  final String code;
  final String label;

  static BatchMovementKind fromCode(String code) {
    for (final kind in values) {
      if (kind.code == code) {
        return kind;
      }
    }
    throw FormatException('Unknown batch movement kind: $code');
  }
}

enum AssignmentStatus {
  active('active', 'Reservada'),
  consumed('consumed', 'Consumida'),
  cancelled('cancelled', 'Cancelada');

  const AssignmentStatus(this.code, this.label);

  final String code;
  final String label;

  static AssignmentStatus fromCode(String code) {
    for (final status in values) {
      if (status.code == code) {
        return status;
      }
    }
    throw FormatException('Unknown assignment status: $code');
  }
}

final class PreparedBatch {
  PreparedBatch({
    this.id,
    required this.recipeId,
    required DateTime cookedAt,
    required Decimal initialPortions,
    required this.location,
    this.sourceBatchId,
    this.sourcePortions,
  }) : initialPortions = initialPortions,
       cookedAt = dateOnly(cookedAt) {
    if (id != null && id! <= 0) {
      throw ArgumentError.value(id, 'id', 'must be positive');
    }
    validateStableId(recipeId, field: 'recipe_id');
    if (!initialPortions.isPositive) {
      throw ArgumentError.value(
        initialPortions.toString(),
        'initial_portions',
        'must be positive',
      );
    }
    final sourceId = sourceBatchId;
    final sourceAmount = sourcePortions;
    if ((sourceId == null) != (sourceAmount == null)) {
      throw ArgumentError(
        'source_batch_id and source_portions must be provided together',
      );
    }
    if (sourceId != null) {
      if (sourceId <= 0) {
        throw ArgumentError.value(
          sourceId,
          'source_batch_id',
          'must be positive',
        );
      }
      if (sourceId == id) {
        throw ArgumentError.value(
          sourceId,
          'source_batch_id',
          'must not reference itself',
        );
      }
      if (!sourceAmount!.isPositive) {
        throw ArgumentError.value(
          sourceAmount.toString(),
          'source_portions',
          'must be positive',
        );
      }
    }
  }

  final int? id;
  final String recipeId;
  final DateTime cookedAt;
  final Decimal initialPortions;
  final BatchLocation location;
  final int? sourceBatchId;
  final Decimal? sourcePortions;

  PreparedBatch withId(int batchId) => PreparedBatch(
    id: batchId,
    recipeId: recipeId,
    cookedAt: cookedAt,
    initialPortions: initialPortions,
    location: location,
    sourceBatchId: sourceBatchId,
    sourcePortions: sourcePortions,
  );

  PreparedBatch copyWith({BatchLocation? location}) => PreparedBatch(
    id: id,
    recipeId: recipeId,
    cookedAt: cookedAt,
    initialPortions: initialPortions,
    location: location ?? this.location,
    sourceBatchId: sourceBatchId,
    sourcePortions: sourcePortions,
  );

  @override
  bool operator ==(Object other) =>
      other is PreparedBatch &&
      other.id == id &&
      other.recipeId == recipeId &&
      other.cookedAt == cookedAt &&
      other.initialPortions == initialPortions &&
      other.location == location &&
      other.sourceBatchId == sourceBatchId &&
      other.sourcePortions == sourcePortions;

  @override
  int get hashCode => Object.hash(
    id,
    recipeId,
    cookedAt,
    initialPortions,
    location,
    sourceBatchId,
    sourcePortions,
  );
}

final class BatchMovement {
  BatchMovement({
    this.id,
    required this.batchId,
    required this.kind,
    required Decimal quantity,
    required DateTime date,
    this.fromLocation,
    this.toLocation,
  }) : quantity = quantity,
       date = dateOnly(date) {
    if (batchId <= 0) {
      throw ArgumentError.value(batchId, 'batch_id', 'must be positive');
    }
    switch (kind) {
      case BatchMovementKind.production:
      case BatchMovementKind.consume:
      case BatchMovementKind.waste:
      case BatchMovementKind.reuse:
        if (!quantity.isPositive) {
          throw ArgumentError.value(
            quantity.toString(),
            'quantity',
            'must be positive for ${kind.code}',
          );
        }
      case BatchMovementKind.adjustment:
        if (quantity.isZero) {
          throw ArgumentError.value(
            quantity.toString(),
            'quantity',
            'must not be zero for adjustment',
          );
        }
      case BatchMovementKind.transfer:
        if (!quantity.isPositive) {
          throw ArgumentError.value(
            quantity.toString(),
            'quantity',
            'must be positive for transfer',
          );
        }
        final from = fromLocation;
        final to = toLocation;
        if (from == null || to == null) {
          throw ArgumentError(
            'transfer requires from_location and to_location',
          );
        }
        if (from == to) {
          throw ArgumentError('transfer must change location');
        }
    }
    if (kind != BatchMovementKind.transfer &&
        (fromLocation != null || toLocation != null)) {
      throw ArgumentError('locations are only valid for transfer movements');
    }
  }

  final int? id;
  final int batchId;
  final BatchMovementKind kind;
  final Decimal quantity;
  final DateTime date;
  final BatchLocation? fromLocation;
  final BatchLocation? toLocation;

  Decimal get delta => switch (kind) {
    BatchMovementKind.production => quantity,
    BatchMovementKind.consume => -quantity,
    BatchMovementKind.waste => -quantity,
    BatchMovementKind.reuse => -quantity,
    BatchMovementKind.adjustment => quantity,
    BatchMovementKind.transfer => Decimal.fromInt(0),
  };

  BatchMovement withId(int movementId) => BatchMovement(
    id: movementId,
    batchId: batchId,
    kind: kind,
    quantity: quantity,
    date: date,
    fromLocation: fromLocation,
    toLocation: toLocation,
  );

  @override
  bool operator ==(Object other) =>
      other is BatchMovement &&
      other.id == id &&
      other.batchId == batchId &&
      other.kind == kind &&
      other.quantity == quantity &&
      other.date == date &&
      other.fromLocation == fromLocation &&
      other.toLocation == toLocation;

  @override
  int get hashCode =>
      Object.hash(id, batchId, kind, quantity, date, fromLocation, toLocation);
}

final class MealAssignment {
  MealAssignment({
    this.id,
    required this.batchId,
    required DateTime date,
    this.mealLabel,
    required Decimal portions,
    this.diners,
    this.status = AssignmentStatus.active,
  }) : date = dateOnly(date),
       portions = portions {
    if (id != null && id! <= 0) {
      throw ArgumentError.value(id, 'id', 'must be positive');
    }
    if (batchId <= 0) {
      throw ArgumentError.value(batchId, 'batch_id', 'must be positive');
    }
    if (!portions.isPositive) {
      throw ArgumentError.value(
        portions.toString(),
        'portions',
        'must be positive',
      );
    }
    final label = mealLabel;
    if (label != null) {
      validateNonEmptyText(label, field: 'meal_label');
    }
    final dinersValue = diners;
    if (dinersValue != null && dinersValue <= 0) {
      throw ArgumentError.value(dinersValue, 'diners', 'must be positive');
    }
  }

  final int? id;
  final int batchId;
  final DateTime date;
  final String? mealLabel;
  final Decimal portions;
  final int? diners;
  final AssignmentStatus status;

  MealAssignment withId(int assignmentId) => MealAssignment(
    id: assignmentId,
    batchId: batchId,
    date: date,
    mealLabel: mealLabel,
    portions: portions,
    diners: diners,
    status: status,
  );

  MealAssignment copyWith({
    DateTime? date,
    String? mealLabel,
    bool clearMealLabel = false,
    int? diners,
    AssignmentStatus? status,
  }) => MealAssignment(
    id: id,
    batchId: batchId,
    date: date ?? this.date,
    mealLabel: clearMealLabel ? null : mealLabel ?? this.mealLabel,
    portions: portions,
    diners: diners ?? this.diners,
    status: status ?? this.status,
  );

  @override
  bool operator ==(Object other) =>
      other is MealAssignment &&
      other.id == id &&
      other.batchId == batchId &&
      other.date == date &&
      other.mealLabel == mealLabel &&
      other.portions == portions &&
      other.diners == diners &&
      other.status == status;

  @override
  int get hashCode =>
      Object.hash(id, batchId, date, mealLabel, portions, diners, status);
}

Decimal applyBatchMovement(Decimal current, BatchMovement movement) {
  if (current.isNegative) {
    throw ArgumentError.value(current.toString(), 'current', 'must be >= 0');
  }
  final next = current + movement.delta;
  if (next.isNegative) {
    throw StateError(
      'Movement would leave negative portions for batch ${movement.batchId}',
    );
  }
  return next;
}

Decimal batchPhysicalOnHand(int batchId, Iterable<BatchMovement> movements) {
  var balance = Decimal.fromInt(0);
  for (final movement in movements) {
    if (movement.batchId != batchId) {
      continue;
    }
    balance = applyBatchMovement(balance, movement);
  }
  return balance;
}

Decimal batchReservedPortions(
  int batchId,
  Iterable<MealAssignment> assignments,
) {
  var reserved = Decimal.fromInt(0);
  for (final assignment in assignments) {
    if (assignment.batchId == batchId &&
        assignment.status == AssignmentStatus.active) {
      reserved = reserved + assignment.portions;
    }
  }
  return reserved;
}

Decimal batchAvailablePortions({
  required int batchId,
  required Iterable<BatchMovement> movements,
  required Iterable<MealAssignment> assignments,
}) {
  final physical = batchPhysicalOnHand(batchId, movements);
  final reserved = batchReservedPortions(batchId, assignments);
  final available = physical - reserved;
  if (available.isNegative) {
    throw StateError('Reserved portions exceed stock for batch $batchId');
  }
  return available;
}

Map<int, Decimal> batchPhysicalBalances(Iterable<BatchMovement> movements) {
  final balances = <int, Decimal>{};
  for (final movement in movements) {
    final current = balances[movement.batchId] ?? Decimal.fromInt(0);
    balances[movement.batchId] = applyBatchMovement(current, movement);
  }
  return Map.unmodifiable(balances);
}

Map<int, Decimal> batchReservedBalances(Iterable<MealAssignment> assignments) {
  final reserved = <int, Decimal>{};
  for (final assignment in assignments) {
    if (assignment.status != AssignmentStatus.active) {
      continue;
    }
    reserved.update(
      assignment.batchId,
      (current) => current + assignment.portions,
      ifAbsent: () => assignment.portions,
    );
  }
  return Map.unmodifiable(reserved);
}

void validatePreparationLedger({
  required Iterable<PreparedBatch> batches,
  required Iterable<BatchMovement> movements,
  required Iterable<MealAssignment> assignments,
}) {
  final batchById = <int, PreparedBatch>{};
  for (final batch in batches) {
    final id = batch.id;
    if (id == null) {
      throw StateError('Stored batch is missing an id');
    }
    if (batchById.containsKey(id)) {
      throw StateError('Duplicate batch id: $id');
    }
    batchById[id] = batch;
  }
  validateAcyclicLineage(batchById.values);

  final movementList = List<BatchMovement>.of(movements);
  final seenMovementIds = <int>{};
  for (final movement in movementList) {
    if (!batchById.containsKey(movement.batchId)) {
      throw StateError('Unknown batch for movement: ${movement.batchId}');
    }
    final id = movement.id;
    if (id != null && !seenMovementIds.add(id)) {
      throw StateError('Duplicate batch movement id: $id');
    }
  }
  final physical = batchPhysicalBalances(movementList);

  final reserved = <int, Decimal>{};
  for (final assignment in assignments) {
    if (!batchById.containsKey(assignment.batchId)) {
      throw StateError('Unknown batch for assignment: ${assignment.batchId}');
    }
    if (assignment.status != AssignmentStatus.active) {
      continue;
    }
    reserved.update(
      assignment.batchId,
      (current) => current + assignment.portions,
      ifAbsent: () => assignment.portions,
    );
  }
  for (final entry in reserved.entries) {
    final onHand = physical[entry.key] ?? Decimal.fromInt(0);
    if (entry.value > onHand) {
      throw StateError('Reserved portions exceed stock for batch ${entry.key}');
    }
  }
}

void validateAcyclicLineage(Iterable<PreparedBatch> batches) {
  final byId = <int, PreparedBatch>{};
  for (final batch in batches) {
    if (batch.id != null) {
      byId[batch.id!] = batch;
    }
  }
  for (final batch in batches) {
    final visited = <int>{};
    var current = batch;
    while (true) {
      final id = current.id;
      if (id != null && !visited.add(id)) {
        throw StateError('Circular preparation reuse detected at batch $id');
      }
      final sourceId = current.sourceBatchId;
      if (sourceId == null) {
        break;
      }
      final source = byId[sourceId];
      if (source == null) {
        throw StateError('Unknown source batch: $sourceId');
      }
      current = source;
    }
  }
}

List<PreparedBatch> batchLineage(Iterable<PreparedBatch> batches, int batchId) {
  final byId = {
    for (final batch in batches)
      if (batch.id != null) batch.id!: batch,
  };
  final start = byId[batchId];
  if (start == null) {
    throw ArgumentError.value(batchId, 'batch_id', 'unknown batch');
  }
  final result = <PreparedBatch>[];
  final visited = <int>{};
  var current = start;
  while (true) {
    final id = current.id!;
    if (!visited.add(id)) {
      throw StateError('Circular preparation reuse detected at batch $id');
    }
    result.add(current);
    final sourceId = current.sourceBatchId;
    if (sourceId == null) {
      break;
    }
    final source = byId[sourceId];
    if (source == null) {
      throw StateError('Unknown source batch: $sourceId');
    }
    current = source;
  }
  return List.unmodifiable(result);
}

Map<String, Decimal> requiredRecipeAmounts(Recipe recipe, Decimal multiplier) {
  if (!multiplier.isPositive) {
    throw ArgumentError.value(
      multiplier.toString(),
      'multiplier',
      'must be positive',
    );
  }
  return {
    for (final item in recipe.ingredients)
      item.ingredientId: item.quantity.amount * multiplier,
  };
}

Map<String, CanonicalUnit> recipeIngredientUnits(Recipe recipe) => {
  for (final item in recipe.ingredients) item.ingredientId: item.quantity.unit,
};

Decimal initialPortionsForRecipe(Recipe recipe, int recipeBatches) {
  if (recipeBatches <= 0) {
    throw ArgumentError.value(recipeBatches, 'batches', 'must be positive');
  }
  return Decimal.fromInt(recipe.baseServings * recipeBatches);
}
