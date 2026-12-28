import 'package:drift/drift.dart';

final class LocalDatabase implements QueryExecutorUser {
  LocalDatabase(this._executor);

  static const int currentSchemaVersion = 7;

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
      case 7:
        await _createSchemaV7(executor);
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

  Future<void> _createSchemaV7(QueryExecutor executor) async {
    await executor.runCustom('''
      CREATE TABLE IF NOT EXISTS documentary_metadata (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        schema_version INTEGER NOT NULL CHECK (schema_version > 0),
        catalog_version INTEGER NOT NULL CHECK (catalog_version > 0),
        entity_count INTEGER NOT NULL CHECK (entity_count > 0),
        source_inventory_schema TEXT NOT NULL,
        source_id TEXT NOT NULL
      )
    ''');
    await executor.runCustom('''
      CREATE TABLE IF NOT EXISTS documentary_entities (
        entity_id TEXT PRIMARY KEY NOT NULL,
        kind TEXT NOT NULL
          CHECK (kind IN ('dish', 'ingredient', 'preparation', 'beverage')),
        name TEXT NOT NULL,
        app_kind TEXT
          CHECK (app_kind IS NULL OR app_kind IN ('ingredient', 'recipe')),
        review_status TEXT NOT NULL
          CHECK (
            review_status IN ('approved', 'pending_review', 'documentary_only')
          ),
        search_text TEXT NOT NULL,
        app_ids_json TEXT NOT NULL,
        source_labels_json TEXT NOT NULL,
        aliases_json TEXT NOT NULL,
        source_variants_json TEXT NOT NULL,
        pages_physical_json TEXT NOT NULL,
        pages_printed_json TEXT NOT NULL,
        pending_json TEXT NOT NULL,
        ambiguity_ids_json TEXT NOT NULL,
        occurrence_refs_json TEXT NOT NULL,
        component_occurrence_refs_json TEXT NOT NULL,
        position INTEGER NOT NULL CHECK (position >= 0),
        CHECK ((app_kind IS NULL) = (app_ids_json = '[]'))
      )
    ''');
    await executor.runCustom('''
      CREATE INDEX IF NOT EXISTS documentary_entities_kind_index
      ON documentary_entities (kind, review_status)
    ''');
    await executor.runCustom('''
      CREATE INDEX IF NOT EXISTS documentary_entities_app_kind_index
      ON documentary_entities (app_kind)
    ''');
    await executor.runCustom('''
      CREATE TABLE IF NOT EXISTS documentary_entity_pages (
        entity_id TEXT NOT NULL
          REFERENCES documentary_entities(entity_id) ON DELETE CASCADE,
        page_physical INTEGER NOT NULL CHECK (page_physical > 0),
        page_printed INTEGER NOT NULL CHECK (page_printed > 0),
        position INTEGER NOT NULL CHECK (position >= 0),
        PRIMARY KEY (entity_id, position)
      )
    ''');
    await executor.runCustom('''
      CREATE INDEX IF NOT EXISTS documentary_entity_pages_page_index
      ON documentary_entity_pages (page_physical)
    ''');
    await executor.runCustom('''
      CREATE TABLE IF NOT EXISTS documentary_quantities (
        entity_id TEXT NOT NULL
          REFERENCES documentary_entities(entity_id) ON DELETE CASCADE,
        position INTEGER NOT NULL CHECK (position >= 0),
        kind TEXT NOT NULL CHECK (kind IN ('exact', 'to_taste', 'missing')),
        raw TEXT,
        amount_fraction TEXT,
        unit TEXT,
        shared_component INTEGER NOT NULL DEFAULT 0
          CHECK (shared_component IN (0, 1)),
        pages_physical_json TEXT NOT NULL,
        PRIMARY KEY (entity_id, position)
      )
    ''');
    await executor.runCustom('''
      CREATE TABLE IF NOT EXISTS documentary_recipe_variants (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entity_id TEXT NOT NULL
          REFERENCES documentary_entities(entity_id) ON DELETE CASCADE,
        position INTEGER NOT NULL CHECK (position >= 0),
        title TEXT NOT NULL,
        source_title TEXT NOT NULL,
        app_recipe_id TEXT,
        status TEXT NOT NULL
          CHECK (status IN ('approved', 'operational', 'pending')),
        example_json TEXT,
        pending_json TEXT NOT NULL,
        UNIQUE (entity_id, position)
      )
    ''');
    await executor.runCustom('''
      CREATE INDEX IF NOT EXISTS documentary_recipe_variants_app_recipe_index
      ON documentary_recipe_variants (app_recipe_id)
    ''');
    await executor.runCustom('''
      CREATE TABLE IF NOT EXISTS documentary_variant_blocks (
        variant_id INTEGER NOT NULL
          REFERENCES documentary_recipe_variants(id) ON DELETE CASCADE,
        position INTEGER NOT NULL CHECK (position >= 0),
        menu_number INTEGER,
        meal_slot TEXT,
        page_physical INTEGER NOT NULL CHECK (page_physical > 0),
        page_printed INTEGER NOT NULL CHECK (page_printed > 0),
        title_occurrence_id TEXT NOT NULL,
        occurrence_ids_json TEXT NOT NULL,
        PRIMARY KEY (variant_id, position)
      )
    ''');
    await executor.runCustom('''
      CREATE TABLE IF NOT EXISTS documentary_variant_items (
        variant_id INTEGER NOT NULL
          REFERENCES documentary_recipe_variants(id) ON DELETE CASCADE,
        position INTEGER NOT NULL CHECK (position >= 0),
        entity_id TEXT NOT NULL,
        label TEXT NOT NULL,
        app_ingredient_id TEXT,
        kind TEXT NOT NULL CHECK (kind IN ('exact', 'to_taste', 'missing')),
        raw TEXT,
        amount_fraction TEXT,
        unit TEXT,
        page_physical INTEGER NOT NULL CHECK (page_physical > 0),
        occurrence_id TEXT NOT NULL,
        PRIMARY KEY (variant_id, position)
      )
    ''');
    await executor.runCustom('''
      CREATE INDEX IF NOT EXISTS documentary_variant_items_ingredient_index
      ON documentary_variant_items (app_ingredient_id)
    ''');
    await executor.runCustom('''
      CREATE INDEX IF NOT EXISTS documentary_variant_items_entity_index
      ON documentary_variant_items (entity_id)
    ''');
    await executor.runCustom('''
      CREATE TABLE IF NOT EXISTS documentary_examples (
        example_id TEXT PRIMARY KEY NOT NULL,
        page_physical INTEGER NOT NULL CHECK (page_physical > 0),
        page_printed INTEGER NOT NULL CHECK (page_printed > 0),
        meal_slot TEXT,
        kind TEXT,
        dish_entity_id TEXT,
        dish_occurrence_id TEXT,
        app_recipe_id TEXT,
        position INTEGER NOT NULL CHECK (position >= 0)
      )
    ''');
    await executor.runCustom('''
      CREATE TABLE IF NOT EXISTS documentary_example_items (
        example_id TEXT NOT NULL
          REFERENCES documentary_examples(example_id) ON DELETE CASCADE,
        position INTEGER NOT NULL CHECK (position >= 0),
        entity_id TEXT NOT NULL,
        label TEXT NOT NULL,
        app_ingredient_id TEXT,
        kind TEXT NOT NULL CHECK (kind IN ('exact', 'to_taste', 'missing')),
        raw TEXT,
        amount_fraction TEXT,
        unit TEXT,
        page_physical INTEGER NOT NULL CHECK (page_physical > 0),
        occurrence_id TEXT NOT NULL,
        PRIMARY KEY (example_id, position)
      )
    ''');
    await executor.runCustom('''
      CREATE INDEX IF NOT EXISTS documentary_example_items_ingredient_index
      ON documentary_example_items (app_ingredient_id)
    ''');
    await executor.runCustom('''
      CREATE TABLE IF NOT EXISTS documentary_ambiguities (
        ambiguity_id TEXT PRIMARY KEY NOT NULL,
        topic TEXT NOT NULL,
        description TEXT NOT NULL,
        pages_physical_json TEXT NOT NULL,
        pages_printed_json TEXT NOT NULL,
        occurrence_refs_json TEXT NOT NULL,
        position INTEGER NOT NULL CHECK (position >= 0)
      )
    ''');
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
