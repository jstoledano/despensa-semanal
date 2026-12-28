# API de almacenamiento local y catálogo offline

Persistencia local del MVP en SQLite mediante drift, sin generador de código.
El dominio y la validación siguen en `lib/domain/` y
`lib/data/catalog/seed_catalog.dart`. El esquema vigente es **v6**
(`LocalDatabase.currentSchemaVersion = 6`).

## Arranque

`main()` crea una sola instancia de `LocalDatabase` sobre
`driftDatabase(name: 'despensa_semanal')` y la comparte entre:

- `CatalogRepository.loadOrSeedCatalog(loadCatalog)` como loader del catálogo.
- `UserDataRepository` para plan, inventario, precios, compras, variantes,
  presentaciones comerciales y preferencias.
- `PreparationRepository` para lotes preparados, porciones, asignaciones y
  movimientos.

Esos tres puntos de entrada se pasan a `DespensaSemanalApp`; la conexión queda
abierta durante la vida de la aplicación. En la primera apertura,
`loadOrSeedCatalog` carga y valida los assets con `loadCatalog()`, los guarda
atómicamente y los vuelve a leer desde SQLite. En aperturas posteriores
restaura el catálogo almacenado sin leer los assets. La app funciona sin
conexión y el manifiesto release no declara `INTERNET`.

`loadOfflineCatalog()` (`lib/data/local/offline_catalog.dart`) es un helper
aislado que abre su propia base, ejecuta `loadOrSeedCatalog` y la cierra; no es
el camino de arranque de `main()`.

## Catálogo empaquetado v2

Los assets `ingredients.json` y `recipes.json` están en `catalog_version` 2
(136 ingredientes y 36 recetas operativas) y se cargan con los mismos modelos
`SeedCatalog`; el esquema SQLite permanece en v6 sin cambios. El archivo
adicional `assets/data/documentary.json` es un índice documental compacto con
las 306 entidades de la cartera, enlaces a ids de app, cantidades originales,
páginas, ambigüedades y motivos concretos de pendientes. Se declara como
asset en `pubspec.yaml` para consulta en la próxima etapa; el cargador actual
de semillas no lo modifica. Su esquema se documenta en `assets/data/README.md`.

## Clases públicas

### `LocalDatabase` (`lib/data/local/local_database.dart`)

Envuelve un `QueryExecutor` de drift y aplica migraciones versionadas.

- `LocalDatabase(QueryExecutor executor)`: acepta `driftDatabase(name: ...)` en
  producción, o `NativeDatabase.memory()`/`NativeDatabase(file)` en pruebas.
- `currentSchemaVersion`: versión actual del esquema (6).
- `open()`: abre y migra la base (idempotente mediante una única apertura en
  curso; `ensureOpen` de drift serializa la operación).
- `beforeOpen(...)`: activa `PRAGMA foreign_keys = ON`; rechaza bases con
  `user_version` mayor que 6; ejecuta migraciones incrementales desde la
  versión almacenada hasta v6.
- Las migraciones v6 usan `_addColumnIfMissing` consultando
  `PRAGMA table_info(preferences)`, de modo que son idempotentes al actualizar
  desde v5.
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

### `UserDataRepository` (`lib/data/local/user_data_repository.dart`)

Datos personales persistentes en SQLite, separados del catálogo.

- `readPlan()` / `replacePlan(items)`: plan de lotes por receta o variante, en
  transacción y con `recipe_id` único.
- `readMovements()` / `addMovement(...)`: movimientos de inventario con saldo
  validado; los saldos nunca son negativos.
- `registerPurchase(...)`: registra una entrada con la cantidad realmente
  comprada (paquete cerrado redondeado hacia arriba con su excedente, o venta
  exacta), limpia la marca de compra y no duplica si el inventario ya cubre.
- `readShoppingMarks()` / `setShoppingMark(...)`: marcas de compra.
- `readPrices()` / `savePrice(...)` / `deletePrice(...)`: precios personales
  MXN por unidad canónica.
- `readPurchasePresentations()` / `savePurchasePresentation(...)`:
  presentaciones comerciales por ingrediente (`exact` o `package` con cantidad
  canónica y precio MXN opcional).
- `readBudgetMxn()` / `saveBudgetMxn(...)`: presupuesto MXN opcional.
- `readPreferences()` / `savePreferences(...)`: orden de prioridades del
  optimizador, ingredientes preferidos y vetados, y comensales
  predeterminados.
- `readVariants()` / `saveVariant(...)` / `deleteVariant(...)`: variantes de
  receta con reemplazos explícitos.

### `PreparationRepository` (`lib/data/local/preparation_repository.dart`)

Lotes preparados y su libro de movimientos, con validación de saldos y
transacciones atómicas.

- `readPreparation()`: devuelve lotes, movimientos de porciones y asignaciones
  de consumo, validando el libro completo.
- `cookFromPlan(...)`: descuenta el plan, verifica inventario de insumos,
  inserta el lote, sus movimientos y consume ingredientes en una transacción.
- `reuseIntoNewBatch(...)`: reutiliza porciones de un lote de origen como
  insumo, con trazabilidad y sin doble consumo.
- `assignPortions(...)` / `updateAssignment(...)` /
  `consumeAssignment(...)` / `cancelAssignment(...)`: reservas, edición,
  consumo efectivo y cancelación de porciones.
- `consumePortions(...)` / `wastePortions(...)` / `transferBatch(...)`:
  consumo directo, merma y traslado entre ubicaciones (`fridge`, `freezer`,
  `other`).

## Esquema SQLite (v6)

Tablas creadas por migraciones incrementales:

### v1

- `ingredients(id, name, category, canonical_unit, aliases_json, tags_json,
  position)`
- `recipes(id, name, instructions, base_servings, source, yield_quantity,
  yield_unit, active_minutes, total_minutes, difficulty, techniques_json,
  equipment_json, tags_json, storage_suggestion, position)`
- `recipe_ingredients(recipe_id, ingredient_id, quantity, unit, position)`;
  claves foráneas a `recipes`/`ingredients`, cantidad decimal como texto.
- `catalog_metadata(id = 1, schema_version, catalog_version)`.

### v2

- `plan_items(recipe_id, batches, position)`.
- `inventory_movements(id, ingredient_id, kind, quantity)`.
- `prices(ingredient_id, brand, unit_price_mxn)`.
- `shopping_marks(ingredient_id)`.
- `preferences(id = 1, budget_mxn)`.

### v3

- Recrea `inventory_movements` admitiendo `kind` `entry`, `adjustment`,
  `consumption` y `waste` conservando filas previas.
- `prepared_batches(id, recipe_id, cooked_at, initial_portions, location,
  source_batch_id, source_portions)`; `location` en `fridge`, `freezer`,
  `other`; la trazabilidad de origen es opcional o completa.
- `batch_movements(id, batch_id, kind, quantity, date, from_location,
  to_location)`; `kind` en `production`, `adjustment`, `consume`, `waste`,
  `reuse`, `transfer`; los traslados exigen origen y destino.
- `meal_assignments(id, batch_id, date, meal_label, portions, diners, status)`;
  `status` en `active`, `consumed`, `cancelled`.

### v4

- `recipe_variants(id, base_recipe_id, name, position)`.
- `recipe_variant_replacements(variant_id, source_ingredient_id,
  target_ingredient_id, quantity, unit, position)`; clave foránea con borrado
  en cascada.

### v5

- `purchase_presentations(ingredient_id, sale_mode, package_amount,
  package_price_mxn)`; `sale_mode` en `exact` o `package`; en venta exacta la
  cantidad y el precio de paquete son nulos; en paquete la cantidad es
  obligatoria y el precio opcional (sin precio el total es parcial).

### v6

Agrega a `preferences` las columnas con `ALTER TABLE` condicional:

- `priorities_json TEXT NOT NULL DEFAULT '[]'`
- `preferred_ingredients_json TEXT NOT NULL DEFAULT '[]'`
- `vetoed_ingredients_json TEXT NOT NULL DEFAULT '[]'`
- `default_diners INTEGER`

Las filas previas conservan `budget_mxn` y las preferencias se leen con
valores predeterminados al actualizar desde v5.

## Pruebas

- `test/data/local_catalog_test.dart`: carga inicial transaccional, tablas
  consultables, lectura offline, reapertura de archivo SQLite, reversión ante
  fallo, validación fallida sin filas parciales y round-trip de campos
  opcionales/decimales.
- `test/data/user_data_persistence_test.dart`: persistencia de plan,
  inventario, marcas, precios, presupuesto y preferencias tras reapertura;
  migraciones v1→v2 y v5→v6; compras sin duplicar.
- `test/data/purchase_presentation_persistence_test.dart`: presentaciones,
  excedentes, venta exacta y migración v4→v5.
- `test/data/preparation_persistence_test.dart` y
  `test/data/recipe_variant_persistence_test.dart`: lotes, asignaciones,
  sobrantes, variantes y validaciones transaccionales.
- `test/compact_screen_test.dart`: navegación por secciones y diálogos a
  320×568 sin desbordes.

## Próximos pasos sugeridos

- Sincronización opcional de catálogo remoto con validación de esquema,
  versión monotónica e integridad, y reemplazo transaccional sobre el mismo
  repositorio.
- Valorar purga o archivo de movimientos históricos con mediciones reales de
  tamaño y rendimiento en dispositivo.
- Medir rendimiento del optimizador y de la UI en dispositivo físico con
  planes grandes.
