import 'dart:convert';

import 'package:despensa_optimizer/despensa_optimizer.dart';
import 'package:despensa_semanal/data/local/local_database.dart';
import 'package:despensa_semanal/data/local/user_data_store.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/domain/shopping.dart';
import 'package:despensa_semanal/domain/validation.dart';
import 'package:drift/drift.dart';

final class UserDataRepository implements UserDataStore {
  UserDataRepository(this._database);

  final LocalDatabase _database;

  @override
  Future<List<RecipePlanItem>> readPlan() async {
    final rows = await _database.select(
      'SELECT recipe_id, batches FROM plan_items ORDER BY position',
    );
    return [
      for (final row in rows)
        RecipePlanItem(
          recipeId: _readString(row['recipe_id'], 'plan_items.recipe_id'),
          batches: _readInt(row['batches'], 'plan_items.batches'),
        ),
    ];
  }

  @override
  Future<void> replacePlan(Iterable<RecipePlanItem> items) {
    final planItems = List<RecipePlanItem>.from(items);
    final seen = <String>{};
    for (final item in planItems) {
      if (!seen.add(item.recipeId)) {
        throw ArgumentError.value(item.recipeId, 'plan', 'duplicate recipe_id');
      }
    }
    return _database.transaction((executor) async {
      await executor.runCustom('DELETE FROM plan_items');
      for (var index = 0; index < planItems.length; index++) {
        final item = planItems[index];
        await executor.runInsert(
          'INSERT INTO plan_items (recipe_id, batches, position) '
          'VALUES (?, ?, ?)',
          [item.recipeId, item.batches, index],
        );
      }
    });
  }

  @override
  Future<List<InventoryMovement>> readMovements() async {
    final rows = await _database.select(
      'SELECT id, ingredient_id, kind, quantity '
      'FROM inventory_movements ORDER BY id',
    );
    return [for (final row in rows) _movementFromRow(row)];
  }

  @override
  Future<InventoryMovement> addMovement(InventoryMovement movement) {
    return _database.transaction((executor) async {
      final current = await _balanceFor(executor, movement.ingredientId);
      applyInventoryMovement(current, movement);
      await executor.runInsert(
        'INSERT INTO inventory_movements (ingredient_id, kind, quantity) '
        'VALUES (?, ?, ?)',
        [movement.ingredientId, movement.kind.code, movement.delta.toJson()],
      );
      final idRows = await executor.runSelect(
        'SELECT last_insert_rowid() AS id',
        const [],
      );
      return movement.withId(_readInt(idRows.single['id'], 'movement_id'));
    });
  }

  @override
  Future<InventoryMovement?> registerPurchase({
    required String ingredientId,
    required Decimal requiredAmount,
  }) {
    return _database.transaction((executor) async {
      final available = await _balanceFor(executor, ingredientId);
      final net = netRequiredAmount(
        requiredAmount: requiredAmount,
        availableAmount: available,
      );
      if (net.isZero) {
        return null;
      }
      final presentation = await _presentationFor(executor, ingredientId);
      final purchaseQuantity = purchaseQuantityFor(
        netAmount: net,
        presentation: presentation,
      );
      final movement = InventoryMovement(
        ingredientId: ingredientId,
        kind: InventoryMovementKind.entry,
        quantity: purchaseQuantity,
      );
      applyInventoryMovement(available, movement);
      await executor.runInsert(
        'INSERT INTO inventory_movements (ingredient_id, kind, quantity) '
        'VALUES (?, ?, ?)',
        [ingredientId, movement.kind.code, movement.delta.toJson()],
      );
      await executor.runCustom(
        'DELETE FROM shopping_marks WHERE ingredient_id = ?',
        [ingredientId],
      );
      final idRows = await executor.runSelect(
        'SELECT last_insert_rowid() AS id',
        const [],
      );
      return movement.withId(_readInt(idRows.single['id'], 'movement_id'));
    });
  }

  @override
  Future<Set<String>> readShoppingMarks() async {
    final rows = await _database.select(
      'SELECT ingredient_id FROM shopping_marks ORDER BY ingredient_id',
    );
    return {
      for (final row in rows)
        _readString(row['ingredient_id'], 'shopping_marks.ingredient_id'),
    };
  }

  @override
  Future<void> setShoppingMark(
    String ingredientId, {
    required bool marked,
  }) async {
    validateStableId(ingredientId, field: 'ingredient_id');
    if (marked) {
      await _database.execute(
        'INSERT OR IGNORE INTO shopping_marks (ingredient_id) VALUES (?)',
        [ingredientId],
      );
    } else {
      await _database.execute(
        'DELETE FROM shopping_marks WHERE ingredient_id = ?',
        [ingredientId],
      );
    }
  }

  @override
  Future<List<IngredientPrice>> readPrices() async {
    final rows = await _database.select(
      'SELECT ingredient_id, brand, unit_price_mxn '
      'FROM prices ORDER BY ingredient_id',
    );
    return [
      for (final row in rows)
        IngredientPrice(
          ingredientId: _readString(
            row['ingredient_id'],
            'prices.ingredient_id',
          ),
          brand: _readString(row['brand'], 'prices.brand'),
          unitPriceMxn: _parseDecimal(
            row['unit_price_mxn'],
            'prices.unit_price_mxn',
          ),
        ),
    ];
  }

  @override
  Future<void> savePrice(IngredientPrice price) async {
    await _database.execute(
      'INSERT OR REPLACE INTO prices '
      '(ingredient_id, brand, unit_price_mxn) VALUES (?, ?, ?)',
      [price.ingredientId, price.brand, price.unitPriceMxn.toJson()],
    );
  }

  @override
  Future<void> deletePrice(String ingredientId) async {
    validateStableId(ingredientId, field: 'ingredient_id');
    await _database.execute('DELETE FROM prices WHERE ingredient_id = ?', [
      ingredientId,
    ]);
  }

  @override
  Future<List<PurchasePresentation>> readPurchasePresentations() async {
    final rows = await _database.select(
      'SELECT ingredient_id, sale_mode, package_amount, package_price_mxn '
      'FROM purchase_presentations ORDER BY ingredient_id',
    );
    return [for (final row in rows) _presentationFromRow(row)];
  }

  @override
  Future<void> savePurchasePresentation(
    PurchasePresentation presentation,
  ) async {
    await _database.execute(
      'INSERT OR REPLACE INTO purchase_presentations '
      '(ingredient_id, sale_mode, package_amount, package_price_mxn) '
      'VALUES (?, ?, ?, ?)',
      [
        presentation.ingredientId,
        presentation.mode.code,
        presentation.packageAmount?.toJson(),
        presentation.packagePriceMxn?.toJson(),
      ],
    );
  }

  @override
  Future<Decimal?> readBudgetMxn() async {
    final rows = await _database.select(
      'SELECT budget_mxn FROM preferences WHERE id = 1',
    );
    if (rows.isEmpty || rows.single['budget_mxn'] == null) {
      return null;
    }
    return _parseDecimal(rows.single['budget_mxn'], 'preferences.budget_mxn');
  }

  @override
  Future<void> saveBudgetMxn(Decimal? budgetMxn) async {
    if (budgetMxn != null && budgetMxn.isNegative) {
      throw ArgumentError.value(
        budgetMxn.toString(),
        'budget_mxn',
        'must be >= 0',
      );
    }
    await _database.transaction((executor) async {
      await executor.runCustom('INSERT OR IGNORE INTO preferences (id) VALUES (1)');
      await executor.runCustom(
        'UPDATE preferences SET budget_mxn = ? WHERE id = 1',
        [budgetMxn?.toJson()],
      );
    });
  }

  @override
  Future<UserPreferences> readPreferences() async {
    final rows = await _database.select(
      'SELECT priorities_json, preferred_ingredients_json, '
      'vetoed_ingredients_json, default_diners FROM preferences WHERE id = 1',
    );
    if (rows.isEmpty) {
      return UserPreferences();
    }
    final row = rows.single;
    try {
      final priorityCodes = _readJsonStringList(
        row['priorities_json'],
        'preferences.priorities_json',
      );
      final dinersValue = row['default_diners'];
      return UserPreferences(
        priorityOrder: [
          for (final code in priorityCodes)
            OptimizationPriority.fromCode(code),
        ],
        preferredIngredientIds: _readJsonStringList(
          row['preferred_ingredients_json'],
          'preferences.preferred_ingredients_json',
        ),
        vetoedIngredientIds: _readJsonStringList(
          row['vetoed_ingredients_json'],
          'preferences.vetoed_ingredients_json',
        ),
        defaultDiners: dinersValue == null
            ? null
            : _readInt(dinersValue, 'preferences.default_diners'),
      );
    } on FormatException catch (error) {
      throw FormatException('Invalid stored preferences: ${error.message}');
    } on ArgumentError catch (error) {
      throw FormatException('Invalid stored preferences: ${error.message}');
    }
  }

  @override
  Future<void> savePreferences(UserPreferences preferences) async {
    await _database.transaction((executor) async {
      await executor.runCustom('INSERT OR IGNORE INTO preferences (id) VALUES (1)');
      await executor.runCustom(
        'UPDATE preferences SET priorities_json = ?, '
        'preferred_ingredients_json = ?, vetoed_ingredients_json = ?, '
        'default_diners = ? WHERE id = 1',
        [
          jsonEncode([for (final p in preferences.priorityOrder) p.code]),
          jsonEncode(preferences.preferredIngredientIds.toList()..sort()),
          jsonEncode(preferences.vetoedIngredientIds.toList()..sort()),
          preferences.defaultDiners,
        ],
      );
    });
  }

  @override
  Future<List<RecipeVariant>> readVariants() async {
    final variantRows = await _database.select(
      'SELECT id, base_recipe_id, name FROM recipe_variants '
      'ORDER BY position, id',
    );
    if (variantRows.isEmpty) {
      return const [];
    }
    final replacementRows = await _database.select(
      'SELECT variant_id, source_ingredient_id, target_ingredient_id, '
      'quantity, unit FROM recipe_variant_replacements '
      'ORDER BY variant_id, position',
    );
    final replacementsByVariant = <String, List<RecipeReplacement>>{};
    for (final row in replacementRows) {
      final variantId = _readString(
        row['variant_id'],
        'recipe_variant_replacements.variant_id',
      );
      replacementsByVariant
          .putIfAbsent(variantId, () => [])
          .add(_replacementFromRow(row));
    }
    final variants = <RecipeVariant>[];
    for (final row in variantRows) {
      final id = _readString(row['id'], 'recipe_variants.id');
      try {
        variants.add(
          RecipeVariant(
            id: id,
            baseRecipeId: _readString(
              row['base_recipe_id'],
              'recipe_variants.base_recipe_id',
            ),
            name: _readString(row['name'], 'recipe_variants.name'),
            replacements: replacementsByVariant[id] ?? const [],
          ),
        );
      } on ArgumentError catch (error) {
        throw FormatException('Invalid stored variant "$id": ${error.message}');
      }
    }
    return variants;
  }

  @override
  Future<void> saveVariant(RecipeVariant variant) {
    return _database.transaction((executor) async {
      final existing = await executor.runSelect(
        'SELECT position FROM recipe_variants WHERE id = ?',
        [variant.id],
      );
      if (existing.isEmpty) {
        final positionRows = await executor.runSelect(
          'SELECT COALESCE(MAX(position), -1) + 1 AS next_position '
          'FROM recipe_variants',
          const [],
        );
        await executor.runCustom(
          'INSERT INTO recipe_variants (id, base_recipe_id, name, position) '
          'VALUES (?, ?, ?, ?)',
          [
            variant.id,
            variant.baseRecipeId,
            variant.name,
            _readInt(
              positionRows.single['next_position'],
              'recipe_variants.position',
            ),
          ],
        );
      } else {
        final position = _readInt(
          existing.single['position'],
          'recipe_variants.position',
        );
        await executor.runCustom(
          'DELETE FROM recipe_variant_replacements WHERE variant_id = ?',
          [variant.id],
        );
        await executor.runCustom(
          'UPDATE recipe_variants SET base_recipe_id = ?, name = ?, '
          'position = ? WHERE id = ?',
          [variant.baseRecipeId, variant.name, position, variant.id],
        );
      }
      for (var index = 0; index < variant.replacements.length; index++) {
        final replacement = variant.replacements[index];
        await executor.runCustom(
          'INSERT INTO recipe_variant_replacements '
          '(variant_id, source_ingredient_id, target_ingredient_id, '
          'quantity, unit, position) VALUES (?, ?, ?, ?, ?, ?)',
          [
            variant.id,
            replacement.sourceIngredientId,
            replacement.targetIngredientId,
            replacement.quantity.amount.toJson(),
            replacement.quantity.unit.code,
            index,
          ],
        );
      }
    });
  }

  @override
  Future<void> deleteVariant(String variantId) {
    validateStableId(variantId, field: 'variant_id');
    return _database.transaction((executor) async {
      await executor.runCustom(
        'DELETE FROM recipe_variant_replacements WHERE variant_id = ?',
        [variantId],
      );
      await executor.runCustom('DELETE FROM recipe_variants WHERE id = ?', [
        variantId,
      ]);
    });
  }

  Future<PurchasePresentation?> _presentationFor(
    QueryExecutor executor,
    String ingredientId,
  ) async {
    final rows = await executor.runSelect(
      'SELECT ingredient_id, sale_mode, package_amount, package_price_mxn '
      'FROM purchase_presentations WHERE ingredient_id = ?',
      [ingredientId],
    );
    if (rows.isEmpty) {
      return null;
    }
    return _presentationFromRow(rows.single);
  }

  Future<Decimal> _balanceFor(
    QueryExecutor executor,
    String ingredientId,
  ) async {
    final rows = await executor.runSelect(
      'SELECT id, ingredient_id, kind, quantity '
      'FROM inventory_movements WHERE ingredient_id = ? ORDER BY id',
      [ingredientId],
    );
    var balance = Decimal.fromInt(0);
    for (final row in rows) {
      balance = applyInventoryMovement(balance, _movementFromRow(row));
    }
    return balance;
  }
}

InventoryMovement _movementFromRow(Map<String, Object?> row) {
  final kindText = _readString(row['kind'], 'inventory_movements.kind');
  final delta = _parseDecimal(row['quantity'], 'inventory_movements.quantity');
  try {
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
  } on FormatException catch (error) {
    throw FormatException('Invalid stored movement: ${error.message}');
  } on ArgumentError catch (error) {
    throw FormatException('Invalid stored movement: ${error.message}');
  }
}

PurchasePresentation _presentationFromRow(Map<String, Object?> row) {
  try {
    final amount = row['package_amount'];
    final price = row['package_price_mxn'];
    return PurchasePresentation(
      ingredientId: _readString(
        row['ingredient_id'],
        'purchase_presentations.ingredient_id',
      ),
      mode: PurchaseSaleMode.fromCode(
        _readString(row['sale_mode'], 'purchase_presentations.sale_mode'),
      ),
      packageAmount: amount == null
          ? null
          : _parseDecimal(amount, 'purchase_presentations.package_amount'),
      packagePriceMxn: price == null
          ? null
          : _parseDecimal(price, 'purchase_presentations.package_price_mxn'),
    );
  } on FormatException catch (error) {
    throw FormatException('Invalid stored presentation: ${error.message}');
  } on ArgumentError catch (error) {
    throw FormatException('Invalid stored presentation: ${error.message}');
  }
}

RecipeReplacement _replacementFromRow(Map<String, Object?> row) {
  try {
    return RecipeReplacement(
      sourceIngredientId: _readString(
        row['source_ingredient_id'],
        'recipe_variant_replacements.source_ingredient_id',
      ),
      targetIngredientId: _readString(
        row['target_ingredient_id'],
        'recipe_variant_replacements.target_ingredient_id',
      ),
      quantity: Quantity(
        amount: _parseDecimal(
          row['quantity'],
          'recipe_variant_replacements.quantity',
        ),
        unit: CanonicalUnit.fromCode(
          _readString(row['unit'], 'recipe_variant_replacements.unit'),
        ),
      ),
    );
  } on ArgumentError catch (error) {
    throw FormatException('Invalid stored replacement: ${error.message}');
  }
}

String _readString(Object? value, String field) {
  if (value is! String) {
    throw FormatException('Stored field "$field" must be a string');
  }
  return value;
}

int _readInt(Object? value, String field) {
  if (value is! int) {
    throw FormatException('Stored field "$field" must be an integer');
  }
  return value;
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

List<String> _readJsonStringList(Object? value, String field) {
  if (value is! String) {
    throw FormatException('Stored field "$field" must be JSON text');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(value);
  } on FormatException catch (error) {
    throw FormatException('Stored field "$field" is invalid JSON: $error');
  }
  if (decoded is! List) {
    throw FormatException('Stored field "$field" must be a JSON list');
  }
  return [
    for (final item in decoded)
      if (item is String)
        item
      else
        throw FormatException(
          'Stored field "$field" must contain only strings',
        ),
  ];
}
