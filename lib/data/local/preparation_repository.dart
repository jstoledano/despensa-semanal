import 'package:despensa_semanal/data/local/local_database.dart';
import 'package:despensa_semanal/data/local/preparation_store.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:drift/drift.dart';

final class PreparationRepository implements PreparationStore {
  PreparationRepository(this._database);

  final LocalDatabase _database;

  @override
  Future<PreparationSnapshot> readPreparation() async {
    final batches = (await _database.select(
      'SELECT id, recipe_id, cooked_at, initial_portions, location, '
      'source_batch_id, source_portions FROM prepared_batches ORDER BY id',
    )).map(_batchFromRow).toList();
    final movements = (await _database.select(
      'SELECT id, batch_id, kind, quantity, date, from_location, to_location '
      'FROM batch_movements ORDER BY id',
    )).map(_movementFromRow).toList();
    final assignments = (await _database.select(
      'SELECT id, batch_id, date, meal_label, portions, diners, status '
      'FROM meal_assignments ORDER BY id',
    )).map(_assignmentFromRow).toList();
    validatePreparationLedger(
      batches: batches,
      movements: movements,
      assignments: assignments,
    );
    return PreparationSnapshot(
      batches: batches,
      movements: movements,
      assignments: assignments,
    );
  }

  @override
  Future<PreparedBatch> cookFromPlan({
    required Recipe recipe,
    required int batches,
    required DateTime cookedAt,
    required BatchLocation location,
  }) {
    return _database.transaction(
      (executor) => _cook(
        executor,
        recipe: recipe,
        batches: batches,
        cookedAt: cookedAt,
        location: location,
        decrementPlan: true,
      ),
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
    return _database.transaction(
      (executor) => _cook(
        executor,
        recipe: recipe,
        batches: batches,
        cookedAt: cookedAt,
        location: location,
        decrementPlan: false,
        sourceBatchId: sourceBatchId,
        sourcePortions: sourcePortions,
      ),
    );
  }

  Future<PreparedBatch> _cook(
    QueryExecutor executor, {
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

    int? planRemaining;
    if (decrementPlan) {
      final planRows = await executor.runSelect(
        'SELECT batches FROM plan_items WHERE recipe_id = ?',
        [recipe.id],
      );
      if (planRows.isEmpty) {
        throw StateError('La receta ${recipe.name} no está en el plan.');
      }
      final planned = _readInt(
        planRows.single['batches'],
        'plan_items.batches',
      );
      if (planned < batches) {
        throw StateError(
          'El plan solo tiene $planned lote(s) de ${recipe.name}.',
        );
      }
      planRemaining = planned - batches;
    }

    for (final entry in amounts.entries) {
      final movementRows = await executor.runSelect(
        'SELECT id, ingredient_id, kind, quantity '
        'FROM inventory_movements WHERE ingredient_id = ? ORDER BY id',
        [entry.key],
      );
      var balance = Decimal.fromInt(0);
      for (final row in movementRows) {
        balance = applyInventoryMovement(balance, _storedMovementFromRow(row));
      }
      if (balance < entry.value) {
        throw StateError(
          'Existencias insuficientes de ${entry.key} para cocinar.',
        );
      }
    }

    final existingBatches = await _readBatchesFrom(executor);
    final existingMovements = await _readMovementsFrom(executor);
    final existingAssignments = await _readAssignmentsFrom(executor);
    validatePreparationLedger(
      batches: existingBatches,
      movements: existingMovements,
      assignments: existingAssignments,
    );

    if (sourceBatchId != null) {
      final source = existingBatches.where((item) => item.id == sourceBatchId);
      if (source.isEmpty) {
        throw StateError('Lote de origen no encontrado: $sourceBatchId');
      }
      final available = batchAvailablePortions(
        batchId: sourceBatchId,
        movements: existingMovements.where(
          (item) => item.batchId == sourceBatchId,
        ),
        assignments: existingAssignments.where(
          (item) => item.batchId == sourceBatchId,
        ),
      );
      if (sourcePortions! > available) {
        throw StateError(
          'Porciones disponibles insuficientes del lote $sourceBatchId.',
        );
      }
    }

    if (decrementPlan) {
      final remaining = planRemaining!;
      if (remaining > 0) {
        await executor.runCustom(
          'UPDATE plan_items SET batches = ? WHERE recipe_id = ?',
          [remaining, recipe.id],
        );
      } else {
        await executor.runCustom('DELETE FROM plan_items WHERE recipe_id = ?', [
          recipe.id,
        ]);
      }
    }

    for (final entry in amounts.entries) {
      await executor.runCustom(
        'INSERT INTO inventory_movements (ingredient_id, kind, quantity) '
        'VALUES (?, ?, ?)',
        [
          entry.key,
          InventoryMovementKind.consumption.code,
          (-entry.value).toJson(),
        ],
      );
    }

    await executor.runCustom(
      'INSERT INTO prepared_batches '
      '(recipe_id, cooked_at, initial_portions, location, '
      'source_batch_id, source_portions) VALUES (?, ?, ?, ?, ?, ?)',
      [
        recipe.id,
        formatIsoDate(cookedDate),
        initialPortions.toJson(),
        location.code,
        sourceBatchId,
        sourcePortions?.toJson(),
      ],
    );
    final insertedRows = await executor.runSelect(
      'SELECT last_insert_rowid() AS id',
      const [],
    );
    final batchId = _readInt(insertedRows.single['id'], 'batch_id');

    await executor.runCustom(
      'INSERT INTO batch_movements '
      '(batch_id, kind, quantity, date, from_location, to_location) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        batchId,
        BatchMovementKind.production.code,
        initialPortions.toJson(),
        formatIsoDate(cookedDate),
        null,
        null,
      ],
    );
    if (sourceBatchId != null) {
      await executor.runCustom(
        'INSERT INTO batch_movements '
        '(batch_id, kind, quantity, date, from_location, to_location) '
        'VALUES (?, ?, ?, ?, ?, ?)',
        [
          sourceBatchId,
          BatchMovementKind.reuse.code,
          sourcePortions!.toJson(),
          formatIsoDate(cookedDate),
          null,
          null,
        ],
      );
    }

    validatePreparationLedger(
      batches: await _readBatchesFrom(executor),
      movements: await _readMovementsFrom(executor),
      assignments: await _readAssignmentsFrom(executor),
    );
    return PreparedBatch(
      id: batchId,
      recipeId: recipe.id,
      cookedAt: cookedDate,
      initialPortions: initialPortions,
      location: location,
      sourceBatchId: sourceBatchId,
      sourcePortions: sourcePortions,
    );
  }

  @override
  Future<MealAssignment> assignPortions({
    required int batchId,
    required DateTime date,
    String? mealLabel,
    required Decimal portions,
    int? diners,
  }) {
    return _database.transaction((executor) async {
      final batches = await _readBatchesFrom(executor);
      final movements = await _readMovementsFrom(executor);
      final assignments = await _readAssignmentsFrom(executor);
      _requireBatch(batches, batchId);
      final candidate = MealAssignment(
        batchId: batchId,
        date: date,
        mealLabel: mealLabel,
        portions: portions,
        diners: diners,
      );
      final available = batchAvailablePortions(
        batchId: batchId,
        movements: movements.where((item) => item.batchId == batchId),
        assignments: assignments.where((item) => item.batchId == batchId),
      );
      if (candidate.portions > available) {
        throw StateError(
          'Porciones disponibles insuficientes del lote $batchId.',
        );
      }
      await executor.runCustom(
        'INSERT INTO meal_assignments '
        '(batch_id, date, meal_label, portions, diners, status) '
        'VALUES (?, ?, ?, ?, ?, ?)',
        [
          batchId,
          formatIsoDate(candidate.date),
          candidate.mealLabel,
          candidate.portions.toJson(),
          candidate.diners,
          candidate.status.code,
        ],
      );
      final rows = await executor.runSelect(
        'SELECT last_insert_rowid() AS id',
        const [],
      );
      return candidate.withId(_readInt(rows.single['id'], 'assignment_id'));
    });
  }

  @override
  Future<MealAssignment> updateAssignment({
    required int assignmentId,
    required DateTime date,
    String? mealLabel,
  }) {
    return _database.transaction((executor) async {
      final assignments = await _readAssignmentsFrom(executor);
      final current = _requireAssignment(assignments, assignmentId);
      if (current.status != AssignmentStatus.active) {
        throw StateError('Solo se pueden editar asignaciones activas.');
      }
      final updated = current.copyWith(
        date: date,
        mealLabel: mealLabel,
        clearMealLabel: mealLabel == null,
      );
      await executor.runCustom(
        'UPDATE meal_assignments SET date = ?, meal_label = ? WHERE id = ?',
        [formatIsoDate(updated.date), updated.mealLabel, assignmentId],
      );
      return updated;
    });
  }

  @override
  Future<MealAssignment> consumeAssignment({
    required int assignmentId,
    required DateTime date,
  }) {
    return _database.transaction((executor) async {
      final batches = await _readBatchesFrom(executor);
      final movements = await _readMovementsFrom(executor);
      final assignments = await _readAssignmentsFrom(executor);
      final current = _requireAssignment(assignments, assignmentId);
      if (current.status != AssignmentStatus.active) {
        throw StateError('La asignación ya no está activa.');
      }
      final physical = batchPhysicalOnHand(
        current.batchId,
        movements.where((item) => item.batchId == current.batchId),
      );
      if (physical < current.portions) {
        throw StateError(
          'Saldo físico insuficiente para consumir la asignación.',
        );
      }
      await executor.runCustom(
        'INSERT INTO batch_movements '
        '(batch_id, kind, quantity, date, from_location, to_location) '
        'VALUES (?, ?, ?, ?, ?, ?)',
        [
          current.batchId,
          BatchMovementKind.consume.code,
          current.portions.toJson(),
          formatIsoDate(date),
          null,
          null,
        ],
      );
      await executor.runCustom(
        'UPDATE meal_assignments SET status = ? WHERE id = ?',
        [AssignmentStatus.consumed.code, assignmentId],
      );
      final updated = current.copyWith(status: AssignmentStatus.consumed);
      validatePreparationLedger(
        batches: batches,
        movements: await _readMovementsFrom(executor),
        assignments: [
          for (final item in assignments)
            if (item.id == assignmentId) updated else item,
        ],
      );
      return updated;
    });
  }

  @override
  Future<MealAssignment> cancelAssignment(int assignmentId) {
    return _database.transaction((executor) async {
      final assignments = await _readAssignmentsFrom(executor);
      final current = _requireAssignment(assignments, assignmentId);
      if (current.status != AssignmentStatus.active) {
        throw StateError('La asignación ya no está activa.');
      }
      await executor.runCustom(
        'UPDATE meal_assignments SET status = ? WHERE id = ?',
        [AssignmentStatus.cancelled.code, assignmentId],
      );
      return current.copyWith(status: AssignmentStatus.cancelled);
    });
  }

  @override
  Future<BatchMovement> consumePortions({
    required int batchId,
    required Decimal portions,
    required DateTime date,
  }) {
    return _database.transaction(
      (executor) => _recordConsumeOrWaste(
        executor,
        batchId: batchId,
        portions: portions,
        date: date,
        kind: BatchMovementKind.consume,
      ),
    );
  }

  @override
  Future<BatchMovement> wastePortions({
    required int batchId,
    required Decimal portions,
    required DateTime date,
  }) {
    return _database.transaction(
      (executor) => _recordConsumeOrWaste(
        executor,
        batchId: batchId,
        portions: portions,
        date: date,
        kind: BatchMovementKind.waste,
      ),
    );
  }

  Future<BatchMovement> _recordConsumeOrWaste(
    QueryExecutor executor, {
    required int batchId,
    required Decimal portions,
    required DateTime date,
    required BatchMovementKind kind,
  }) async {
    final batches = await _readBatchesFrom(executor);
    final movements = await _readMovementsFrom(executor);
    final assignments = await _readAssignmentsFrom(executor);
    _requireBatch(batches, batchId);
    final movement = BatchMovement(
      batchId: batchId,
      kind: kind,
      quantity: portions,
      date: date,
    );
    final available = batchAvailablePortions(
      batchId: batchId,
      movements: movements.where((item) => item.batchId == batchId),
      assignments: assignments.where((item) => item.batchId == batchId),
    );
    if (movement.quantity > available) {
      throw StateError(
        'Porciones disponibles insuficientes del lote $batchId.',
      );
    }
    await executor.runCustom(
      'INSERT INTO batch_movements '
      '(batch_id, kind, quantity, date, from_location, to_location) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        batchId,
        kind.code,
        movement.quantity.toJson(),
        formatIsoDate(movement.date),
        null,
        null,
      ],
    );
    final rows = await executor.runSelect(
      'SELECT last_insert_rowid() AS id',
      const [],
    );
    final stored = movement.withId(_readInt(rows.single['id'], 'movement_id'));
    validatePreparationLedger(
      batches: batches,
      movements: [...movements, stored],
      assignments: assignments,
    );
    return stored;
  }

  @override
  Future<BatchMovement> transferBatch({
    required int batchId,
    required BatchLocation toLocation,
    required DateTime date,
  }) {
    return _database.transaction((executor) async {
      final batches = await _readBatchesFrom(executor);
      final movements = await _readMovementsFrom(executor);
      final batch = _requireBatch(batches, batchId);
      final physical = batchPhysicalOnHand(
        batchId,
        movements.where((item) => item.batchId == batchId),
      );
      if (!physical.isPositive) {
        throw StateError('El lote no tiene porciones para trasladar.');
      }
      final movement = BatchMovement(
        batchId: batchId,
        kind: BatchMovementKind.transfer,
        quantity: physical,
        date: date,
        fromLocation: batch.location,
        toLocation: toLocation,
      );
      await executor.runCustom(
        'UPDATE prepared_batches SET location = ? WHERE id = ?',
        [toLocation.code, batchId],
      );
      await executor.runCustom(
        'INSERT INTO batch_movements '
        '(batch_id, kind, quantity, date, from_location, to_location) '
        'VALUES (?, ?, ?, ?, ?, ?)',
        [
          batchId,
          movement.kind.code,
          movement.quantity.toJson(),
          formatIsoDate(movement.date),
          movement.fromLocation!.code,
          movement.toLocation!.code,
        ],
      );
      final rows = await executor.runSelect(
        'SELECT last_insert_rowid() AS id',
        const [],
      );
      return movement.withId(_readInt(rows.single['id'], 'movement_id'));
    });
  }

  Future<List<PreparedBatch>> _readBatchesFrom(QueryExecutor executor) async {
    final rows = await executor.runSelect(
      'SELECT id, recipe_id, cooked_at, initial_portions, location, '
      'source_batch_id, source_portions FROM prepared_batches ORDER BY id',
      const [],
    );
    return rows.map(_batchFromRow).toList();
  }

  Future<List<BatchMovement>> _readMovementsFrom(QueryExecutor executor) async {
    final rows = await executor.runSelect(
      'SELECT id, batch_id, kind, quantity, date, from_location, to_location '
      'FROM batch_movements ORDER BY id',
      const [],
    );
    return rows.map(_movementFromRow).toList();
  }

  Future<List<MealAssignment>> _readAssignmentsFrom(
    QueryExecutor executor,
  ) async {
    final rows = await executor.runSelect(
      'SELECT id, batch_id, date, meal_label, portions, diners, status '
      'FROM meal_assignments ORDER BY id',
      const [],
    );
    return rows.map(_assignmentFromRow).toList();
  }
}

PreparedBatch _requireBatch(Iterable<PreparedBatch> batches, int batchId) {
  for (final batch in batches) {
    if (batch.id == batchId) {
      return batch;
    }
  }
  throw StateError('Lote no encontrado: $batchId');
}

MealAssignment _requireAssignment(
  Iterable<MealAssignment> assignments,
  int assignmentId,
) {
  for (final assignment in assignments) {
    if (assignment.id == assignmentId) {
      return assignment;
    }
  }
  throw StateError('Asignación no encontrada: $assignmentId');
}

PreparedBatch _batchFromRow(Map<String, Object?> row) {
  try {
    return PreparedBatch(
      id: _readInt(row['id'], 'prepared_batches.id'),
      recipeId: _readString(row['recipe_id'], 'prepared_batches.recipe_id'),
      cookedAt: parseIsoDate(
        _readString(row['cooked_at'], 'prepared_batches.cooked_at'),
      ),
      initialPortions: _parseDecimal(
        row['initial_portions'],
        'prepared_batches.initial_portions',
      ),
      location: BatchLocation.fromCode(
        _readString(row['location'], 'prepared_batches.location'),
      ),
      sourceBatchId: _readOptionalInt(
        row['source_batch_id'],
        'prepared_batches.source_batch_id',
      ),
      sourcePortions: row['source_portions'] == null
          ? null
          : _parseDecimal(
              row['source_portions'],
              'prepared_batches.source_portions',
            ),
    );
  } on ArgumentError catch (error) {
    throw FormatException('Invalid stored batch: ${error.message}');
  }
}

BatchMovement _movementFromRow(Map<String, Object?> row) {
  try {
    final fromText = _readOptionalString(
      row['from_location'],
      'batch_movements.from_location',
    );
    final toText = _readOptionalString(
      row['to_location'],
      'batch_movements.to_location',
    );
    return BatchMovement(
      id: _readInt(row['id'], 'batch_movements.id'),
      batchId: _readInt(row['batch_id'], 'batch_movements.batch_id'),
      kind: BatchMovementKind.fromCode(
        _readString(row['kind'], 'batch_movements.kind'),
      ),
      quantity: _parseDecimal(row['quantity'], 'batch_movements.quantity'),
      date: parseIsoDate(_readString(row['date'], 'batch_movements.date')),
      fromLocation: fromText == null ? null : BatchLocation.fromCode(fromText),
      toLocation: toText == null ? null : BatchLocation.fromCode(toText),
    );
  } on ArgumentError catch (error) {
    throw FormatException('Invalid stored batch movement: ${error.message}');
  }
}

MealAssignment _assignmentFromRow(Map<String, Object?> row) {
  try {
    return MealAssignment(
      id: _readInt(row['id'], 'meal_assignments.id'),
      batchId: _readInt(row['batch_id'], 'meal_assignments.batch_id'),
      date: parseIsoDate(_readString(row['date'], 'meal_assignments.date')),
      mealLabel: _readOptionalString(
        row['meal_label'],
        'meal_assignments.meal_label',
      ),
      portions: _parseDecimal(row['portions'], 'meal_assignments.portions'),
      diners: _readOptionalInt(row['diners'], 'meal_assignments.diners'),
      status: AssignmentStatus.fromCode(
        _readString(row['status'], 'meal_assignments.status'),
      ),
    );
  } on ArgumentError catch (error) {
    throw FormatException('Invalid stored assignment: ${error.message}');
  }
}

InventoryMovement _storedMovementFromRow(Map<String, Object?> row) {
  final kindText = _readString(row['kind'], 'inventory_movements.kind');
  final delta = _parseDecimal(row['quantity'], 'inventory_movements.quantity');
  final kind = InventoryMovementKind.fromCode(kindText);
  final quantity = switch (kind) {
    InventoryMovementKind.entry => delta,
    InventoryMovementKind.consumption => -delta,
    InventoryMovementKind.waste => -delta,
    InventoryMovementKind.adjustment => delta,
  };
  return InventoryMovement(
    id: _readInt(row['id'], 'inventory_movements.id'),
    ingredientId: _readString(
      row['ingredient_id'],
      'inventory_movements.ingredient_id',
    ),
    kind: kind,
    quantity: quantity,
  );
}

String _readString(Object? value, String field) {
  if (value is! String) {
    throw FormatException('Stored field "$field" must be a string');
  }
  return value;
}

String? _readOptionalString(Object? value, String field) {
  if (value == null) {
    return null;
  }
  return _readString(value, field);
}

int _readInt(Object? value, String field) {
  if (value is! int) {
    throw FormatException('Stored field "$field" must be an integer');
  }
  return value;
}

int? _readOptionalInt(Object? value, String field) {
  if (value == null) {
    return null;
  }
  return _readInt(value, field);
}

Decimal _parseDecimal(Object? value, String field) {
  if (value is! String) {
    throw FormatException('Stored field "$field" must be decimal text');
  }
  try {
    return Decimal.parse(value);
  } on FormatException catch (error) {
    throw FormatException('Stored field "$field" is invalid: $error');
  }
}
