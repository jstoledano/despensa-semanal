import 'package:drift/drift.dart';

final class LocalDatabase implements QueryExecutorUser {
  LocalDatabase(this._executor);

  static const int currentSchemaVersion = 2;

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
