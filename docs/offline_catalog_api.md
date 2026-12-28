# API de almacenamiento local y catálogo offline

Base para la persistencia local del MVP (SQLite mediante drift, sin generador
de código). El dominio y la validación siguen en `lib/domain/` y
`lib/data/catalog/seed_catalog.dart`.

## Arranque

`main()` construye `DespensaSemanalApp(loader: loadOfflineCatalog)`. En la
primera apertura, `loadOfflineCatalog()` carga y valida los assets con
`loadCatalog()`, los guarda atómicamente y los vuelve a leer desde SQLite. En
aperturas posteriores restaura el catálogo almacenado sin leer los assets.

## Clases públicas

### `LocalDatabase` (`lib/data/local/local_database.dart`)

Envuelve un `QueryExecutor` de drift y aplica migraciones versionadas.

- `LocalDatabase(QueryExecutor executor)`: acepta `driftDatabase(name: ...)`
  en producción, o `NativeDatabase.memory()`/`NativeDatabase(file)` en
  pruebas.
- `currentSchemaVersion`: versión actual del esquema (1).
- `open()`: abre y migra la base (idempotente).
- `beforeOpen(...)`: activa `PRAGMA foreign_keys = ON` y aplica migraciones
  incrementales por versión.
- `select(sql, [parameters])`: consulta SQL parametrizada con la conexión
  abierta.
- `execute(sql, [parameters])`: ejecuta SQL parametrizado.
- `transaction(action)`: transacción atómica de drift; revierte si `action`
  falla.
- `close()`: cierra la conexión.

### `CatalogRepository` (`lib/data/local/catalog_repository.dart`)

Lectura y escritura tipada del catálogo sobre `LocalDatabase`.

- `readMetadata()`: devuelve `CatalogMetadata?` (`schemaVersion`,
  `catalogVersion`) o `null` si aún no hay catálogo.
- `listIngredients()`: ingredientes en orden de catálogo.
- `listRecipes()`: recetas con sus ingredientes y cantidades decimales exactas.
- `readStoredCatalog()`: reconstruye y valida un `SeedCatalog` desde SQLite;
  lanza `StateError` si no hay catálogo.
- `replaceCatalog(SeedCatalog catalog)`: borra e inserta todo el catálogo
  dentro de una transacción.
- `loadOrSeedCatalog(loader)`: restaura el catálogo si existe; si no, ejecuta
  `loader`, valida, guarda y devuelve la lectura almacenada.

### `loadOfflineCatalog` (`lib/data/local/offline_catalog.dart`)

Carga de inicio de producción: abre la base `despensa_semanal`, ejecuta
`loadOrSeedCatalog(loadCatalog)` y cierra la conexión.

## Esquema SQLite (v1)

Tablas consultables:

- `ingredients(id, name, category, canonical_unit, aliases_json, tags_json, position)`
- `recipes(id, name, instructions, base_servings, source, yield_quantity,
  yield_unit, active_minutes, total_minutes, difficulty, techniques_json,
  equipment_json, tags_json, storage_suggestion, position)`
- `recipe_ingredients(recipe_id, ingredient_id, quantity, unit, position)`;
  claves foráneas a `recipes`/`ingredients`, cantidad decimal como texto.
- `catalog_metadata(id = 1, schema_version, catalog_version)`.

Las migraciones futuras se agregan en `_migrateTo` incrementando
`currentSchemaVersion`.

## Pruebas

`test/data/local_catalog_test.dart` cubre carga inicial transaccional, tablas
consultables, lectura offline, reapertura de archivo SQLite, reversión ante
fallo, validación fallida sin filas parciales y round-trip de campos
opcionales/decimales.

## Próximos pasos sugeridos

- Persistir planes, lotes, inventario y precios personales en tablas
  adicionales con migraciones incrementales.
- Mantener `loadOfflineCatalog` como punto de entrada y valorar un proveedor de
  estado Riverpod cuando la interfaz lo requiera.
- Incorporar sincronización opcional de catálogo remoto con reemplazo
  transaccional sobre el mismo repositorio.
