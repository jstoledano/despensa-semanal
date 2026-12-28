import 'package:despensa_semanal/data/local/user_data_store.dart';
import 'package:despensa_semanal/domain/domain.dart';

final class PreparationSnapshot {
  PreparationSnapshot({
    required Iterable<PreparedBatch> batches,
    required Iterable<BatchMovement> movements,
    required Iterable<MealAssignment> assignments,
  }) : batches = List.unmodifiable(batches),
       movements = List.unmodifiable(movements),
       assignments = List.unmodifiable(assignments);

  final List<PreparedBatch> batches;
  final List<BatchMovement> movements;
  final List<MealAssignment> assignments;
}

abstract interface class PreparationStore {
  Future<PreparationSnapshot> readPreparation();

  Future<PreparedBatch> cookFromPlan({
    required Recipe recipe,
    required int batches,
    required DateTime cookedAt,
    required BatchLocation location,
  });

  Future<PreparedBatch> reuseIntoNewBatch({
    required Recipe recipe,
    required int batches,
    required DateTime cookedAt,
    required BatchLocation location,
    required int sourceBatchId,
    required Decimal sourcePortions,
  });

  Future<MealAssignment> assignPortions({
    required int batchId,
    required DateTime date,
    String? mealLabel,
    required Decimal portions,
    int? diners,
  });

  Future<MealAssignment> updateAssignment({
    required int assignmentId,
    required DateTime date,
    String? mealLabel,
  });

  Future<MealAssignment> consumeAssignment({
    required int assignmentId,
    required DateTime date,
  });

  Future<MealAssignment> cancelAssignment(int assignmentId);

  Future<BatchMovement> consumePortions({
    required int batchId,
    required Decimal portions,
    required DateTime date,
  });

  Future<BatchMovement> wastePortions({
    required int batchId,
    required Decimal portions,
    required DateTime date,
  });

  Future<BatchMovement> transferBatch({
    required int batchId,
    required BatchLocation toLocation,
    required DateTime date,
  });
}

final class InMemoryPreparationStore implements PreparationStore {
  InMemoryPreparationStore(this._userStore);

  final UserDataStore _userStore;
  final Map<int, PreparedBatch> _batches = {};
  final List<BatchMovement> _movements = [];
  final Map<int, MealAssignment> _assignments = {};
  int _nextBatchId = 1;
  int _nextMovementId = 1;
  int _nextAssignmentId = 1;

  @override
  Future<PreparationSnapshot> readPreparation() async {
    return PreparationSnapshot(
      batches: _batches.values,
      movements: _movements,
      assignments: _assignments.values,
    );
  }

  @override
  Future<PreparedBatch> cookFromPlan({
    required Recipe recipe,
    required int batches,
    required DateTime cookedAt,
    required BatchLocation location,
  }) {
    return _cook(
      recipe: recipe,
      batches: batches,
      cookedAt: cookedAt,
      location: location,
      decrementPlan: true,
    );
  }

  @override
  Future<PreparedBatch> reuseIntoNewBatch({
    required Recipe recipe,
    required int batches,
    required DateTime cookedAt,
    required BatchLocation location,
    required int sourceBatchId,
    required Decimal sourcePortions,
  }) {
    return _cook(
      recipe: recipe,
      batches: batches,
      cookedAt: cookedAt,
      location: location,
      decrementPlan: false,
      sourceBatchId: sourceBatchId,
      sourcePortions: sourcePortions,
    );
  }

  Future<PreparedBatch> _cook({
    required Recipe recipe,
    required int batches,
    required DateTime cookedAt,
    required BatchLocation location,
    required bool decrementPlan,
    int? sourceBatchId,
    Decimal? sourcePortions,
  }) async {
    final cookedDate = dateOnly(cookedAt);
    final initialPortions = initialPortionsForRecipe(recipe, batches);
    final amounts = requiredRecipeAmounts(recipe, Decimal.fromInt(batches));

    List<RecipePlanItem>? nextPlan;
    if (decrementPlan) {
      final plan = await _userStore.readPlan();
      final current = plan.where((item) => item.recipeId == recipe.id).toList();
      if (current.isEmpty || current.single.batches < batches) {
        throw StateError(
          'El plan no tiene suficientes lotes de ${recipe.name} para cocinar.',
        );
      }
      final remaining = current.single.batches - batches;
      nextPlan = [
        for (final item in plan)
          if (item.recipeId != recipe.id)
            item
          else if (remaining > 0)
            RecipePlanItem(recipeId: item.recipeId, batches: remaining),
      ];
    }

    final inventory = await _userStore.readMovements();
    final balances = inventoryBalances(inventory);
    for (final entry in amounts.entries) {
      final available = balances[entry.key] ?? Decimal.fromInt(0);
      if (available < entry.value) {
        throw StateError(
          'Existencias insuficientes de ${entry.key} para cocinar.',
        );
      }
    }

    if (sourceBatchId != null) {
      _requireBatch(sourceBatchId);
      final available = _available(sourceBatchId);
      if (sourcePortions! > available) {
        throw StateError(
          'Porciones disponibles insuficientes del lote $sourceBatchId.',
        );
      }
    }

    final candidateId = _nextBatchId;
    final candidate = PreparedBatch(
      id: candidateId,
      recipeId: recipe.id,
      cookedAt: cookedDate,
      initialPortions: initialPortions,
      location: location,
      sourceBatchId: sourceBatchId,
      sourcePortions: sourcePortions,
    );
    final production = BatchMovement(
      id: _nextMovementId,
      batchId: candidateId,
      kind: BatchMovementKind.production,
      quantity: initialPortions,
      date: cookedDate,
    );
    final candidateMovements = [..._movements, production];
    if (sourceBatchId != null) {
      candidateMovements.add(
        BatchMovement(
          id: _nextMovementId + 1,
          batchId: sourceBatchId,
          kind: BatchMovementKind.reuse,
          quantity: sourcePortions!,
          date: cookedDate,
        ),
      );
    }
    validatePreparationLedger(
      batches: [..._batches.values, candidate],
      movements: candidateMovements,
      assignments: _assignments.values,
    );

    if (nextPlan != null) {
      await _userStore.replacePlan(nextPlan);
    }
    for (final entry in amounts.entries) {
      await _userStore.addMovement(
        InventoryMovement(
          ingredientId: entry.key,
          kind: InventoryMovementKind.consumption,
          quantity: entry.value,
        ),
      );
    }
    _batches[candidateId] = candidate;
    _nextBatchId++;
    for (final movement in candidateMovements.skip(_movements.length)) {
      _movements.add(movement);
      _nextMovementId++;
    }
    return candidate;
  }

  @override
  Future<MealAssignment> assignPortions({
    required int batchId,
    required DateTime date,
    String? mealLabel,
    required Decimal portions,
    int? diners,
  }) async {
    _requireBatch(batchId);
    final candidate = MealAssignment(
      id: _nextAssignmentId,
      batchId: batchId,
      date: date,
      mealLabel: mealLabel,
      portions: portions,
      diners: diners,
    );
    final available = _available(batchId);
    if (portions > available) {
      throw StateError(
        'Porciones disponibles insuficientes del lote $batchId.',
      );
    }
    _assignments[candidate.id!] = candidate;
    _nextAssignmentId++;
    return candidate;
  }

  @override
  Future<MealAssignment> updateAssignment({
    required int assignmentId,
    required DateTime date,
    String? mealLabel,
  }) async {
    final current = _requireAssignment(assignmentId);
    if (current.status != AssignmentStatus.active) {
      throw StateError('Solo se pueden editar asignaciones activas.');
    }
    final updated = current.copyWith(
      date: date,
      mealLabel: mealLabel,
      clearMealLabel: mealLabel == null,
    );
    _assignments[assignmentId] = updated;
    return updated;
  }

  @override
  Future<MealAssignment> consumeAssignment({
    required int assignmentId,
    required DateTime date,
  }) async {
    final current = _requireAssignment(assignmentId);
    if (current.status != AssignmentStatus.active) {
      throw StateError('La asignación ya no está activa.');
    }
    final physical = batchPhysicalOnHand(
      current.batchId,
      _movements.where((item) => item.batchId == current.batchId),
    );
    if (physical < current.portions) {
      throw StateError(
        'Saldo físico insuficiente para consumir la asignación.',
      );
    }
    _addMovement(
      BatchMovement(
        id: _nextMovementId,
        batchId: current.batchId,
        kind: BatchMovementKind.consume,
        quantity: current.portions,
        date: date,
      ),
    );
    final updated = current.copyWith(status: AssignmentStatus.consumed);
    _assignments[assignmentId] = updated;
    return updated;
  }

  @override
  Future<MealAssignment> cancelAssignment(int assignmentId) async {
    final current = _requireAssignment(assignmentId);
    if (current.status != AssignmentStatus.active) {
      throw StateError('La asignación ya no está activa.');
    }
    final updated = current.copyWith(status: AssignmentStatus.cancelled);
    _assignments[assignmentId] = updated;
    return updated;
  }

  @override
  Future<BatchMovement> consumePortions({
    required int batchId,
    required Decimal portions,
    required DateTime date,
  }) async {
    _requireBatch(batchId);
    final available = _available(batchId);
    if (portions > available) {
      throw StateError(
        'Porciones disponibles insuficientes del lote $batchId.',
      );
    }
    final movement = BatchMovement(
      id: _nextMovementId,
      batchId: batchId,
      kind: BatchMovementKind.consume,
      quantity: portions,
      date: date,
    );
    _addMovement(movement);
    return movement;
  }

  @override
  Future<BatchMovement> wastePortions({
    required int batchId,
    required Decimal portions,
    required DateTime date,
  }) async {
    _requireBatch(batchId);
    final available = _available(batchId);
    if (portions > available) {
      throw StateError(
        'Porciones disponibles insuficientes del lote $batchId.',
      );
    }
    final movement = BatchMovement(
      id: _nextMovementId,
      batchId: batchId,
      kind: BatchMovementKind.waste,
      quantity: portions,
      date: date,
    );
    _addMovement(movement);
    return movement;
  }

  @override
  Future<BatchMovement> transferBatch({
    required int batchId,
    required BatchLocation toLocation,
    required DateTime date,
  }) async {
    final batch = _requireBatch(batchId);
    final physical = batchPhysicalOnHand(
      batchId,
      _movements.where((item) => item.batchId == batchId),
    );
    if (!physical.isPositive) {
      throw StateError('El lote no tiene porciones para trasladar.');
    }
    final movement = BatchMovement(
      id: _nextMovementId,
      batchId: batchId,
      kind: BatchMovementKind.transfer,
      quantity: physical,
      date: date,
      fromLocation: batch.location,
      toLocation: toLocation,
    );
    _batches[batchId] = batch.copyWith(location: toLocation);
    _addMovement(movement);
    return movement;
  }

  void _addMovement(BatchMovement movement) {
    _movements.add(movement);
    _nextMovementId++;
  }

  PreparedBatch _requireBatch(int batchId) {
    final batch = _batches[batchId];
    if (batch == null) {
      throw StateError('Lote no encontrado: $batchId');
    }
    return batch;
  }

  MealAssignment _requireAssignment(int assignmentId) {
    final assignment = _assignments[assignmentId];
    if (assignment == null) {
      throw StateError('Asignación no encontrada: $assignmentId');
    }
    return assignment;
  }

  Decimal _available(int batchId) => batchAvailablePortions(
    batchId: batchId,
    movements: _movements.where((item) => item.batchId == batchId),
    assignments: _assignments.values.where((item) => item.batchId == batchId),
  );
}
