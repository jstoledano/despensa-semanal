import 'package:drift/drift.dart';

final class LocalDatabase implements QueryExecutorUser {
  LocalDatabase(this._executor);

  static const int currentSchemaVersion = 6;

  final QueryExecutor _executor;
  Future<void>? _opening;

  @override
  int get schemaVersion => currentSchemaVersion;

  Future<void> open() {
    return _opening ??= _executor.ensureOpen(this).then((_) {});
  }

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {
    await executor.ensureOpen(this);
    await executor.runCustom('PRAGMA foreign_keys = ON');
    final previousVersion = details.versionBefore;
    if (previousVersion != null && previousVersion > schemaVersion) {
      throw StateError(
        'Stored schema version $previousVersion is newer than supported '
        'version $schemaVersion',
      );
    }
    final firstMigration = previousVersion == null ? 1 : previousVersion + 1;
    for (var version = firstMigration; version <= schemaVersion; version++) {
      await _migrateTo(version, executor);
    }
  }

  Future<void> _migrateTo(int version, QueryExecutor executor) async {
    switch (version) {
      case 1:
        await _createSchemaV1(executor);
      case 2:
        await _createSchemaV2(executor);
      case 3:
        await _createSchemaV3(executor);
      case 4:
        await _createSchemaV4(executor);
      case 5:
        await _createSchemaV5(executor);
      case 6:
        await _createSchemaV6(executor);
      default:
        throw StateError('Missing migration for schema version $version');
    }
  }

  Future<void> _createSchemaV1(QueryExecutor executor) async {
    await executor.runCustom('''
      CREATE TABLE ingredients (
        id TEXT PRIMARY KEY NOT NULL,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        canonical_unit TEXT NOT NULL
          CHECK (canonical_unit IN ('g', 'ml', 'piece')),
        aliases_json TEXT NOT NULL DEFAULT '[]',
        tags_json TEXT NOT NULL DEFAULT '[]',
        position INTEGER NOT NULL CHECK (position >= 0)
      )
    ''');
    await executor.runCustom('''
      CREATE TABLE recipes (
        id TEXT PRIMARY KEY NOT NULL,
        name TEXT NOT NULL,
        instructions TEXT NOT NULL,
        base_servings INTEGER NOT NULL CHECK (base_servings > 0),
        source TEXT NOT NULL,
        yield_quantity TEXT,
        yield_unit TEXT
          CHECK (yield_unit IS NULL OR yield_unit IN ('g', 'ml', 'piece')),
        active_minutes INTEGER
          CHECK (active_minutes IS NULL OR active_minutes >= 0),
        total_minutes INTEGER
          CHECK (total_minutes IS NULL OR total_minutes >= 0),
        difficulty TEXT,
        techniques_json TEXT NOT NULL DEFAULT '[]',
        equipment_json TEXT NOT NULL DEFAULT '[]',
        tags_json TEXT NOT NULL DEFAULT '[]',
        storage_suggestion TEXT,
        position INTEGER NOT NULL CHECK (position >= 0),
        CHECK ((yield_quantity IS NULL) = (yield_unit IS NULL)),
        CHECK (
          total_minutes IS NULL OR active_minutes IS NULL OR
          total_minutes >= active_minutes
        )
      )
    ''');
    await executor.runCustom('''
      CREATE TABLE recipe_ingredients (
        recipe_id TEXT NOT NULL REFERENCES recipes(id) ON DELETE CASCADE,
        ingredient_id TEXT NOT NULL REFERENCES ingredients(id),
        quantity TEXT NOT NULL,
        unit TEXT NOT NULL CHECK (unit IN ('g', 'ml', 'piece')),
        position INTEGER NOT NULL CHECK (position >= 0),
        PRIMARY KEY (recipe_id, ingredient_id),
        UNIQUE (recipe_id, position)
      )
    ''');
    await executor.runCustom('''
      CREATE INDEX recipe_ingredients_ingredient_id_index
      ON recipe_ingredients (ingredient_id)
    ''');
    await executor.runCustom('''
      CREATE TABLE catalog_metadata (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        schema_version INTEGER NOT NULL CHECK (schema_version > 0),
        catalog_version INTEGER NOT NULL CHECK (catalog_version > 0)
      )
    ''');
  }

  Future<void> _createSchemaV2(QueryExecutor executor) async {
    await executor.runCustom('''
      CREATE TABLE plan_items (
        recipe_id TEXT PRIMARY KEY NOT NULL,
        batches INTEGER NOT NULL CHECK (batches > 0),
        position INTEGER NOT NULL CHECK (position >= 0)
      )
    ''');
    await executor.runCustom('''
      CREATE TABLE inventory_movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ingredient_id TEXT NOT NULL,
        kind TEXT NOT NULL CHECK (kind IN ('entry', 'adjustment', 'waste')),
        quantity TEXT NOT NULL
      )
    ''');
    await executor.runCustom('''
      CREATE INDEX inventory_movements_ingredient_id_index
      ON inventory_movements (ingredient_id)
    ''');
    await executor.runCustom('''
      CREATE TABLE prices (
        ingredient_id TEXT PRIMARY KEY NOT NULL,
        brand TEXT NOT NULL,
        unit_price_mxn TEXT NOT NULL
      )
    ''');
    await executor.runCustom('''
      CREATE TABLE shopping_marks (
        ingredient_id TEXT PRIMARY KEY NOT NULL
      )
    ''');
    await executor.runCustom('''
      CREATE TABLE preferences (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        budget_mxn TEXT
      )
    ''');
  }

  Future<void> _createSchemaV3(QueryExecutor executor) async {
    await executor.runCustom('''
      CREATE TABLE inventory_movements_v3 (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ingredient_id TEXT NOT NULL,
        kind TEXT NOT NULL
          CHECK (kind IN ('entry', 'adjustment', 'consumption', 'waste')),
        quantity TEXT NOT NULL
      )
    ''');
    await executor.runCustom('''
      INSERT INTO inventory_movements_v3 (id, ingredient_id, kind, quantity)
      SELECT id, ingredient_id, kind, quantity FROM inventory_movements
    ''');
    await executor.runCustom('DROP TABLE inventory_movements');
    await executor.runCustom(
      'ALTER TABLE inventory_movements_v3 RENAME TO inventory_movements',
    );
    await executor.runCustom('''
      CREATE INDEX inventory_movements_ingredient_id_index
      ON inventory_movements (ingredient_id)
    ''');
    await executor.runCustom('''
      CREATE TABLE prepared_batches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        recipe_id TEXT NOT NULL,
        cooked_at TEXT NOT NULL,
        initial_portions TEXT NOT NULL,
        location TEXT NOT NULL
          CHECK (location IN ('fridge', 'freezer', 'other')),
        source_batch_id INTEGER REFERENCES prepared_batches(id),
        source_portions TEXT,
        CHECK (
          (source_batch_id IS NULL) = (source_portions IS NULL)
        )
      )
    ''');
    await executor.runCustom('''
      CREATE INDEX prepared_batches_recipe_id_index
      ON prepared_batches (recipe_id)
    ''');
    await executor.runCustom('''
      CREATE TABLE batch_movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        batch_id INTEGER NOT NULL REFERENCES prepared_batches(id),
        kind TEXT NOT NULL CHECK (
          kind IN (
            'production', 'adjustment', 'consume', 'waste', 'reuse',
            'transfer'
          )
        ),
        quantity TEXT NOT NULL,
        date TEXT NOT NULL,
        from_location TEXT
          CHECK (from_location IS NULL OR
            from_location IN ('fridge', 'freezer', 'other')),
        to_location TEXT
          CHECK (to_location IS NULL OR
            to_location IN ('fridge', 'freezer', 'other')),
        CHECK (
          (kind = 'transfer') = (
            from_location IS NOT NULL AND to_location IS NOT NULL
          )
        )
      )
    ''');
    await executor.runCustom('''
      CREATE INDEX batch_movements_batch_id_index
      ON batch_movements (batch_id)
    ''');
    await executor.runCustom('''
      CREATE TABLE meal_assignments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        batch_id INTEGER NOT NULL REFERENCES prepared_batches(id),
        date TEXT NOT NULL,
        meal_label TEXT,
        portions TEXT NOT NULL,
        diners INTEGER CHECK (diners IS NULL OR diners > 0),
        status TEXT NOT NULL
          CHECK (status IN ('active', 'consumed', 'cancelled'))
      )
    ''');
    await executor.runCustom('''
      CREATE INDEX meal_assignments_batch_id_index
      ON meal_assignments (batch_id)
    ''');
  }

  Future<void> _createSchemaV4(QueryExecutor executor) async {
    await executor.runCustom('''
      CREATE TABLE recipe_variants (
        id TEXT PRIMARY KEY NOT NULL,
        base_recipe_id TEXT NOT NULL,
        name TEXT NOT NULL,
        position INTEGER NOT NULL CHECK (position >= 0)
      )
    ''');
    await executor.runCustom('''
      CREATE INDEX recipe_variants_base_recipe_id_index
      ON recipe_variants (base_recipe_id)
    ''');
    await executor.runCustom('''
      CREATE TABLE recipe_variant_replacements (
        variant_id TEXT NOT NULL
          REFERENCES recipe_variants(id) ON DELETE CASCADE,
        source_ingredient_id TEXT NOT NULL,
        target_ingredient_id TEXT NOT NULL,
        quantity TEXT NOT NULL,
        unit TEXT NOT NULL CHECK (unit IN ('g', 'ml', 'piece')),
        position INTEGER NOT NULL CHECK (position >= 0),
        PRIMARY KEY (variant_id, source_ingredient_id),
        UNIQUE (variant_id, position)
      )
    ''');
  }

  Future<void> _createSchemaV5(QueryExecutor executor) async {
    await executor.runCustom('''
      CREATE TABLE purchase_presentations (
        ingredient_id TEXT PRIMARY KEY NOT NULL,
        sale_mode TEXT NOT NULL CHECK (sale_mode IN ('exact', 'package')),
        package_amount TEXT,
        package_price_mxn TEXT,
        CHECK (
          (sale_mode = 'exact' AND package_amount IS NULL
            AND package_price_mxn IS NULL)
          OR (sale_mode = 'package' AND package_amount IS NOT NULL)
        )
      )
    ''');
  }

  Future<void> _createSchemaV6(QueryExecutor executor) async {
    await _addColumnIfMissing(
      executor,
      table: 'preferences',
      column: 'priorities_json',
      definition: "TEXT NOT NULL DEFAULT '[]'",
    );
    await _addColumnIfMissing(
      executor,
      table: 'preferences',
      column: 'preferred_ingredients_json',
      definition: "TEXT NOT NULL DEFAULT '[]'",
    );
    await _addColumnIfMissing(
      executor,
      table: 'preferences',
      column: 'vetoed_ingredients_json',
      definition: "TEXT NOT NULL DEFAULT '[]'",
    );
    await _addColumnIfMissing(
      executor,
      table: 'preferences',
      column: 'default_diners',
      definition: 'INTEGER',
    );
  }

  Future<void> _addColumnIfMissing(
    QueryExecutor executor, {
    required String table,
    required String column,
    required String definition,
  }) async {
    final columns = await executor.runSelect(
      'PRAGMA table_info($table)',
      const [],
    );
    if (columns.any((row) => row['name'] == column)) {
      return;
    }
    await executor.runCustom(
      'ALTER TABLE $table ADD COLUMN $column $definition',
    );
  }

  Future<List<Map<String, Object?>>> select(
    String statement, [
    List<Object?> parameters = const [],
  ]) async {
    await open();
    return _executor.runSelect(statement, parameters);
  }

  Future<void> execute(
    String statement, [
    List<Object?> parameters = const [],
  ]) async {
    await open();
    await _executor.runCustom(statement, parameters);
  }

  Future<T> transaction<T>(
    Future<T> Function(QueryExecutor executor) action,
  ) async {
    await open();
    final transaction = _executor.beginTransaction();
    await transaction.ensureOpen(this);
    try {
      final result = await action(transaction);
      await transaction.send();
      return result;
    } catch (_) {
      await transaction.rollback();
      rethrow;
    }
  }

  Future<void> close() => _executor.close();
}
