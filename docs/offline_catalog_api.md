# API de almacenamiento local y catálogo offline

Persistencia local del MVP en SQLite mediante drift, sin generador de código.
El dominio y la validación siguen en `lib/domain/` y
`lib/data/catalog/seed_catalog.dart`. El esquema vigente es **v7**
(`LocalDatabase.currentSchemaVersion = 7`).

## Arranque

`main()` crea una sola instancia de `LocalDatabase` sobre
`driftDatabase(name: 'despensa_semanal')` y la comparte entre:

- `CatalogRepository.loadOrSeedBundledCatalog(loadBundledCatalog,
  bundledCatalogVersion: bundledCatalogVersion)` como loader del catálogo y
  del índice documental.
- `UserDataRepository` para plan, inventario, precios, compras, variantes,
  presentaciones comerciales y preferencias.
- `PreparationRepository` para lotes preparados, porciones, asignaciones y
  movimientos.

Esos tres puntos de entrada se pasan a `DespensaSemanalApp`; la conexión queda
abierta durante la vida de la aplicación. En la primera apertura,
`loadOrSeedBundledCatalog` carga y valida los assets con
`loadBundledCatalog()`, los guarda atómicamente y los vuelve a leer desde
SQLite. En aperturas posteriores con catálogo e índice vigentes restaura ambos
desde SQLite sin leer los assets. Si el índice documental falta, está
desactualizado o almacenado de forma incompleta, reconstruye el paquete
empaquetado en una transacción sin tocar los datos personales. La app funciona
sin conexión y el manifiesto release no declara `INTERNET`.

`loadOfflineCatalog()` (`lib/data/local/offline_catalog.dart`) es un helper
aislado que abre su propia base, ejecuta `loadOrSeedBundledCatalog` y la
cierra; no es el camino de arranque de `main()`.

## Catálogo empaquetado v2

Los assets `ingredients.json` y `recipes.json` están en `catalog_version` 2
(136 ingredientes y 36 recetas operativas) y se cargan con los mismos modelos
`SeedCatalog`. El archivo `assets/data/documentary.json` es un índice
documental compacto con las 306 entidades de la cartera, enlaces a ids de app,
cantidades originales, páginas, ambigüedades y motivos concretos de pendientes.
`loadBundledCatalog()` carga los tres JSON y construye un `BundledCatalog`
(`lib/data/catalog/catalog_bundle.dart`), que valida que catálogo e índice
compartan `schema_version` y `catalog_version`, y que todos los ids de app
referenciados existan en `ingredients.json` o `recipes.json`. El esquema SQLite
v7 persiste el catálogo y el índice documental en tablas separadas; el detalle
del JSON se documenta en `assets/data/README.md`.

## Clases públicas

### `LocalDatabase` (`lib/data/local/local_database.dart`)

Envuelve un `QueryExecutor` de drift y aplica migraciones versionadas.

- `LocalDatabase(QueryExecutor executor)`: acepta `driftDatabase(name: ...)` en
  producción, o `NativeDatabase.memory()`/`NativeDatabase(file)` en pruebas.
- `currentSchemaVersion`: versión actual del esquema (7).
- `open()`: abre y migra la base (idempotente mediante una única apertura en
  curso; `ensureOpen` de drift serializa la operación).
- `beforeOpen(...)`: activa `PRAGMA foreign_keys = ON`; rechaza bases con
  `user_version` mayor que 7; ejecuta migraciones incrementales desde la
  versión almacenada hasta v7.
- Las migraciones v6 y v7 son idempotentes: v6 usa `_addColumnIfMissing` sobre
  `PRAGMA table_info(preferences)` y v7 crea tablas e índices con
  `IF NOT EXISTS`, por lo que actualizan sin errores desde v5 o v6.
- `select(sql, [parameters])`: consulta SQL parametrizada con la conexión
  abierta.
- `execute(sql, [parameters])`: ejecuta SQL parametrizado.
- `transaction(action)`: transacción atómica de drift; revierte si `action`
  falla.
- `close()`: cierra la conexión.

### `CatalogRepository` (`lib/data/local/catalog_repository.dart`)

Lectura y escritura tipada del catálogo y del índice documental sobre
`LocalDatabase`.

Catálogo:

- `readMetadata()`: devuelve `CatalogMetadata?` (`schemaVersion`,
  `catalogVersion`) o `null` si aún no hay catálogo.
- `listIngredients()`: ingredientes en orden de catálogo.
- `listRecipes()`: recetas con sus ingredientes y cantidades decimales exactas.
- `readStoredCatalog()`: reconstruye y valida un `SeedCatalog` desde SQLite;
  lanza `StateError` si no hay catálogo.
- `replaceCatalog(SeedCatalog catalog)`: borra el índice documental y el
  catálogo previos, e inserta el nuevo catálogo dentro de una transacción.
- `replaceBundledCatalog(BundledCatalog bundle)`: borra e inserta catálogo e
  índice documental completos en una sola transacción; ante cualquier fallo
  revierte y conserva ambos estados previos y los datos personales.
- `loadOrSeedBundledCatalog(loader, {required bundledCatalogVersion})`:
  restaura catálogo e índice desde SQLite si el catálogo almacenado es igual o
  más nuevo que la versión esperada y el índice está completo y válido. Si
  falta, está desactualizado o no supera la validación de lectura, ejecuta
  `loader`, rechaza versiones empaquetadas anteriores a la esperada o
  degradaciones, reemplaza atómicamente el paquete y devuelve el catálogo
  almacenado.
- `loadOrSeedCatalog(loader)`: restaura el catálogo si existe; si no, ejecuta
  `loader`, valida, guarda y devuelve la lectura almacenada. Uso de semillas
  sin índice documental (pruebas y compatibilidad); deja el índice vacío.

Consulta documental pública (`lib/domain/documentary.dart`, exportado por
`domain.dart`):

- `readDocumentaryMetadata()`: devuelve `DocumentaryMetadata?` (`schemaVersion`,
  `catalogVersion`, `entityCount`, `sourceInventorySchema`, `sourceId`) o
  `null` si no hay índice almacenado.
- `readStoredDocumentaryCatalog()`: reconstruye y valida el
  `DocumentaryCatalog` completo (entidades, ejemplos y ambigüedades) desde
  SQLite, verificando que el número de entidades coincida con
  `entity_count`. Lanza `StateError` si no hay índice y `FormatException` si
  los datos almacenados son inválidos.
- `findDocumentaryEntity(String entityId)`: devuelve la `DocumentaryEntity?`
  correspondiente o `null` si el id no existe.
- `listDocumentaryEntities({kind, reviewStatus})`: lista entidades en orden de
  posición del catálogo, filtradas opcionalmente por `DocumentaryEntityKind`
  (`dish`, `ingredient`, `preparation`, `beverage`) y
  `DocumentaryReviewStatus` (`approved`, `pending_review`,
  `documentary_only`).
- `searchDocumentaryEntities(query, {kind, reviewStatus})`: búsqueda textual
  con plegado de mayúsculas y acentos mediante `foldDocumentarySearchText`.
  Divide la consulta en términos por espacios y exige que todos aparezcan
  (AND) sobre el texto indexado de la entidad (id, nombre, etiquetas,
  alias, variantes e ids de app); escapa `%`, `_` y `\` en `LIKE` y permite
  los mismos filtros de tipo y revisión.
- `documentaryEntitiesForApp(String appId)`: entidades enlazadas al id de app
  indicado (`ingredient` o `recipe`) según `appIds`.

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

## Esquema SQLite (v7)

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

### v7

Agrega las tablas del índice documental con `CREATE TABLE/INDEX IF NOT EXISTS`,
sin modificar tablas de datos personales ni de catálogo operativo:

- `documentary_metadata(id = 1, schema_version, catalog_version, entity_count,
  source_inventory_schema, source_id)`.
- `documentary_entities(entity_id, kind, name, app_kind, review_status,
  search_text, app_ids_json, source_labels_json, aliases_json,
  source_variants_json, pages_physical_json, pages_printed_json, pending_json,
  ambiguity_ids_json, occurrence_refs_json, component_occurrence_refs_json,
  position)`; `kind` en `dish`, `ingredient`, `preparation`, `beverage`;
  `app_kind` nulo o `ingredient`/`recipe`; `review_status` en `approved`,
  `pending_review`, `documentary_only`; `app_kind IS NULL` equivale a
  `app_ids_json = '[]'`. Índices por `(kind, review_status)` y `app_kind`.
- `documentary_entity_pages(entity_id, page_physical, page_printed, position)`;
  clave foránea a `documentary_entities` con borrado en cascada e índice por
  página física.
- `documentary_quantities(entity_id, position, kind, raw, amount_fraction, unit,
  shared_component, pages_physical_json)`; `kind` en `exact`, `to_taste`,
  `missing`; `shared_component` en `0`/`1`; clave foránea en cascada.
- `documentary_recipe_variants(id, entity_id, position, title, source_title,
  app_recipe_id, status, example_json, pending_json)`; `status` en `approved`,
  `operational`, `pending`; clave foránea en cascada, unicidad por
  `(entity_id, position)` e índice por `app_recipe_id`.
- `documentary_variant_blocks(variant_id, position, menu_number, meal_slot,
  page_physical, page_printed, title_occurrence_id, occurrence_ids_json)`;
  referencia a `documentary_recipe_variants` en cascada.
- `documentary_variant_items(variant_id, position, entity_id, label,
  app_ingredient_id, kind, raw, amount_fraction, unit, page_physical,
  occurrence_id)`; referencia al lote de variante en cascada e índices por
  `app_ingredient_id` y `entity_id`.
- `documentary_examples(example_id, page_physical, page_printed, meal_slot,
  kind, dish_entity_id, dish_occurrence_id, app_recipe_id, position)`.
- `documentary_example_items(example_id, position, entity_id, label,
  app_ingredient_id, kind, raw, amount_fraction, unit, page_physical,
  occurrence_id)`; referencia a `documentary_examples` en cascada e índice por
  `app_ingredient_id`.
- `documentary_ambiguities(ambiguity_id, topic, description,
  pages_physical_json, pages_printed_json, occurrence_refs_json, position)`.

## Pruebas

- `test/data/offline_catalog_v7_test.dart`: arranque real con
  `loadOrSeedBundledCatalog(loadBundledCatalog)`, escritura y relectura completa
  de las 306 fichas v2, API pública de filtros/búsqueda/enlaces de app,
  migración schema 6/seed 1 → v7 con plan, lotes, variantes, preferencias,
  inventario y precios de prueba (reapertura y lectura offline), recuperación de
  índice incompleto, rollback de reemplazos fallidos y carga inicial inválida sin
  filas parciales.
- `test/data/local_catalog_test.dart`: carga inicial transaccional, tablas
  consultables, lectura offline, reapertura de archivo SQLite, reversión ante
  fallo, validación fallida sin filas parciales y round-trip de campos
  opcionales/decimales.
- `test/data/user_data_persistence_test.dart`: persistencia de plan,
  inventario, marcas, precios, presupuesto y preferencias tras reapertura;
  migraciones v1→v2 y v5→v7; compras sin duplicar.
- `test/data/purchase_presentation_persistence_test.dart`: presentaciones,
  excedentes, venta exacta y migración v4→v7.
- `test/data/preparation_persistence_test.dart` y
  `test/data/recipe_variant_persistence_test.dart`: lotes, asignaciones,
  sobrantes, variantes, validaciones transaccionales y migración v3→v7.
- `test/data/documentary_catalog_test.dart` y
  `test/data/seed_bundle_test.dart`: validación del índice de 306 entidades,
  referencias de app, assets empaquetados y sus recuentos v2.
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
