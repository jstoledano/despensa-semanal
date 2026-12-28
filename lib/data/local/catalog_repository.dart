import 'dart:convert';

import 'package:despensa_semanal/data/catalog/catalog_bundle.dart';
import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/data/local/local_database.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:drift/drift.dart' show QueryExecutor;

final class CatalogMetadata {
  const CatalogMetadata({
    required this.schemaVersion,
    required this.catalogVersion,
  });

  final int schemaVersion;
  final int catalogVersion;
}

final class DocumentaryMetadata {
  const DocumentaryMetadata({
    required this.schemaVersion,
    required this.catalogVersion,
    required this.entityCount,
    required this.sourceInventorySchema,
    required this.sourceId,
  });

  final int schemaVersion;
  final int catalogVersion;
  final int entityCount;
  final String sourceInventorySchema;
  final String sourceId;
}

final class CatalogRepository {
  CatalogRepository(this._database);

  final LocalDatabase _database;

  Future<CatalogMetadata?> readMetadata() async {
    final rows = await _database.select(
      'SELECT schema_version, catalog_version '
      'FROM catalog_metadata WHERE id = 1',
    );
    if (rows.isEmpty) {
      return null;
    }
    final row = rows.single;
    return CatalogMetadata(
      schemaVersion: _readInt(row['schema_version'], 'schema_version'),
      catalogVersion: _readInt(row['catalog_version'], 'catalog_version'),
    );
  }

  Future<List<Ingredient>> listIngredients() async {
    final rows = await _database.select(
      'SELECT id, name, category, canonical_unit, aliases_json, tags_json '
      'FROM ingredients ORDER BY position',
    );
    return [for (final row in rows) _ingredientFromRow(row)];
  }

  Future<List<Recipe>> listRecipes() async {
    final recipeRows = await _database.select(
      'SELECT id, name, instructions, base_servings, source, yield_quantity, '
      'yield_unit, active_minutes, total_minutes, difficulty, '
      'techniques_json, equipment_json, tags_json, storage_suggestion '
      'FROM recipes ORDER BY position',
    );
    final ingredientRows = await _database.select(
      'SELECT recipe_id, ingredient_id, quantity, unit '
      'FROM recipe_ingredients ORDER BY recipe_id, position',
    );
    final ingredientsByRecipe = <String, List<Map<String, Object?>>>{};
    for (final row in ingredientRows) {
      final recipeId = _readString(
        row['recipe_id'],
        'recipe_ingredients.recipe_id',
      );
      ingredientsByRecipe.putIfAbsent(recipeId, () => []).add(row);
    }
    return [
      for (final row in recipeRows)
        _recipeFromRow(
          row,
          ingredientsByRecipe[_readString(row['id'], 'recipes.id')] ?? const [],
        ),
    ];
  }

  Future<SeedCatalog> readStoredCatalog() async {
    final metadata = await readMetadata();
    if (metadata == null) {
      throw StateError('No catalog has been stored yet.');
    }
    final ingredients = await listIngredients();
    final recipes = await listRecipes();
    return SeedCatalog(
      ingredientCatalog: IngredientCatalog(
        schemaVersion: metadata.schemaVersion,
        catalogVersion: metadata.catalogVersion,
        ingredients: ingredients,
      ),
      recipeCatalog: RecipeCatalog(
        schemaVersion: metadata.schemaVersion,
        catalogVersion: metadata.catalogVersion,
        recipes: recipes,
      ),
    );
  }

  Future<DocumentaryMetadata?> readDocumentaryMetadata() async {
    final rows = await _database.select(
      'SELECT schema_version, catalog_version, entity_count, '
      'source_inventory_schema, source_id '
      'FROM documentary_metadata WHERE id = 1',
    );
    if (rows.isEmpty) {
      return null;
    }
    final row = rows.single;
    return DocumentaryMetadata(
      schemaVersion: _readInt(row['schema_version'], 'schema_version'),
      catalogVersion: _readInt(
        row['catalog_version'],
        'documentary_metadata.catalog_version',
      ),
      entityCount: _readInt(row['entity_count'], 'entity_count'),
      sourceInventorySchema: _readString(
        row['source_inventory_schema'],
        'documentary_metadata.source_inventory_schema',
      ),
      sourceId: _readString(row['source_id'], 'documentary_metadata.source_id'),
    );
  }

  Future<DocumentaryCatalog> readStoredDocumentaryCatalog() async {
    final metadata = await readDocumentaryMetadata();
    if (metadata == null) {
      throw StateError('No documentary catalog has been stored yet.');
    }
    final entities = await _listDocumentaryEntities();
    if (entities.length != metadata.entityCount) {
      throw FormatException(
        'Stored documentary entity_count ${metadata.entityCount} does not '
        'match ${entities.length} entities',
      );
    }
    return DocumentaryCatalog(
      schemaVersion: metadata.schemaVersion,
      catalogVersion: metadata.catalogVersion,
      sourceInventorySchema: metadata.sourceInventorySchema,
      sourceId: metadata.sourceId,
      entities: entities,
      examples: await _listDocumentaryExamples(),
      ambiguities: await _listDocumentaryAmbiguities(),
    );
  }

  Future<DocumentaryEntity?> findDocumentaryEntity(String entityId) async {
    final rows = await _database.select(
      '$_documentaryEntitySelect WHERE entity_id = ?',
      [entityId],
    );
    if (rows.isEmpty) {
      return null;
    }
    final entities = await _readDocumentaryEntities(rows);
    return entities.single;
  }

  Future<List<DocumentaryEntity>> listDocumentaryEntities({
    DocumentaryEntityKind? kind,
    DocumentaryReviewStatus? reviewStatus,
  }) async {
    final conditions = <String>[];
    final parameters = <Object?>[];
    if (kind != null) {
      conditions.add('kind = ?');
      parameters.add(kind.code);
    }
    if (reviewStatus != null) {
      conditions.add('review_status = ?');
      parameters.add(reviewStatus.code);
    }
    final rows = await _database.select(
      '$_documentaryEntitySelect '
      '${conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')} '}'
      'ORDER BY position',
      parameters,
    );
    return _readDocumentaryEntities(rows);
  }

  Future<List<DocumentaryEntity>> searchDocumentaryEntities(
    String query, {
    DocumentaryEntityKind? kind,
    DocumentaryReviewStatus? reviewStatus,
  }) async {
    final conditions = <String>[];
    final parameters = <Object?>[];
    if (kind != null) {
      conditions.add('kind = ?');
      parameters.add(kind.code);
    }
    if (reviewStatus != null) {
      conditions.add('review_status = ?');
      parameters.add(reviewStatus.code);
    }
    for (final term in foldDocumentarySearchText(
      query,
    ).split(RegExp(r'\s+')).where((term) => term.isNotEmpty)) {
      conditions.add("search_text LIKE ? ESCAPE '\\'");
      parameters.add('%${_escapeLikePattern(term)}%');
    }
    final rows = await _database.select(
      '$_documentaryEntitySelect '
      '${conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')} '}'
      'ORDER BY position',
      parameters,
    );
    return _readDocumentaryEntities(rows);
  }

  Future<List<DocumentaryEntity>> documentaryEntitiesForApp(
    String appId,
  ) async {
    final rows = await _database.select(
      '$_documentaryEntitySelect WHERE app_kind IS NOT NULL '
      'ORDER BY position',
    );
    final entities = await _readDocumentaryEntities(rows);
    return [
      for (final entity in entities)
        if (entity.appIds.contains(appId)) entity,
    ];
  }

  Future<void> replaceCatalog(SeedCatalog catalog) {
    return _database.transaction((executor) async {
      await _deleteDocumentaryRows(executor);
      await _deleteCatalogRows(executor);
      await _writeCatalogRows(executor, catalog);
    });
  }

  Future<void> replaceBundledCatalog(BundledCatalog bundle) {
    return _database.transaction((executor) async {
      await _deleteDocumentaryRows(executor);
      await _deleteCatalogRows(executor);
      await _writeCatalogRows(executor, bundle.catalog);
      await _writeDocumentaryRows(executor, bundle.documentary);
    });
  }

  Future<void> _deleteCatalogRows(QueryExecutor executor) async {
    await executor.runCustom('DELETE FROM recipe_ingredients');
    await executor.runCustom('DELETE FROM recipes');
    await executor.runCustom('DELETE FROM ingredients');
    await executor.runCustom('DELETE FROM catalog_metadata');
  }

  Future<void> _deleteDocumentaryRows(QueryExecutor executor) async {
    await executor.runCustom('DELETE FROM documentary_example_items');
    await executor.runCustom('DELETE FROM documentary_examples');
    await executor.runCustom('DELETE FROM documentary_variant_items');
    await executor.runCustom('DELETE FROM documentary_variant_blocks');
    await executor.runCustom('DELETE FROM documentary_recipe_variants');
    await executor.runCustom('DELETE FROM documentary_quantities');
    await executor.runCustom('DELETE FROM documentary_entity_pages');
    await executor.runCustom('DELETE FROM documentary_entities');
    await executor.runCustom('DELETE FROM documentary_ambiguities');
    await executor.runCustom('DELETE FROM documentary_metadata');
  }

  Future<void> _writeCatalogRows(
    QueryExecutor executor,
    SeedCatalog catalog,
  ) async {
      for (var index = 0; index < catalog.ingredients.length; index++) {
        final ingredient = catalog.ingredients[index];
        await executor.runInsert(
          'INSERT INTO ingredients ('
          'id, name, category, canonical_unit, aliases_json, tags_json, '
          'position'
          ') VALUES (?, ?, ?, ?, ?, ?, ?)',
          [
            ingredient.id,
            ingredient.name,
            ingredient.category,
            ingredient.canonicalUnit.code,
            jsonEncode(ingredient.aliases),
            jsonEncode(ingredient.tags),
            index,
          ],
        );
      }

      for (var index = 0; index < catalog.recipes.length; index++) {
        final recipe = catalog.recipes[index];
        await executor.runInsert(
          'INSERT INTO recipes ('
          'id, name, instructions, base_servings, source, yield_quantity, '
          'yield_unit, active_minutes, total_minutes, difficulty, '
          'techniques_json, equipment_json, tags_json, storage_suggestion, '
          'position'
          ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            recipe.id,
            recipe.name,
            recipe.instructions,
            recipe.baseServings,
            recipe.source,
            recipe.yieldQuantity?.toJson(),
            recipe.yieldUnit?.code,
            recipe.activeMinutes,
            recipe.totalMinutes,
            recipe.difficulty,
            jsonEncode(recipe.techniques),
            jsonEncode(recipe.equipment),
            jsonEncode(recipe.tags),
            recipe.storageSuggestion,
            index,
          ],
        );
        for (
          var ingredientIndex = 0;
          ingredientIndex < recipe.ingredients.length;
          ingredientIndex++
        ) {
          final item = recipe.ingredients[ingredientIndex];
          await executor.runInsert(
            'INSERT INTO recipe_ingredients ('
            'recipe_id, ingredient_id, quantity, unit, position'
            ') VALUES (?, ?, ?, ?, ?)',
            [
              recipe.id,
              item.ingredientId,
              item.quantity.amount.toJson(),
              item.quantity.unit.code,
              ingredientIndex,
            ],
          );
        }
      }

      await executor.runInsert(
        'INSERT INTO catalog_metadata ('
        'id, schema_version, catalog_version'
        ') VALUES (1, ?, ?)',
        [catalog.schemaVersion, catalog.catalogVersion],
      );
  }

  Future<void> _writeDocumentaryRows(
    QueryExecutor executor,
    DocumentaryCatalog documentary,
  ) async {
    for (var index = 0; index < documentary.ambiguities.length; index++) {
      final ambiguity = documentary.ambiguities[index];
      await executor.runInsert(
        'INSERT INTO documentary_ambiguities ('
        'ambiguity_id, topic, description, pages_physical_json, '
        'pages_printed_json, occurrence_refs_json, position'
        ') VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          ambiguity.id,
          ambiguity.topic,
          ambiguity.description,
          jsonEncode(ambiguity.pagesPhysical),
          jsonEncode(ambiguity.pagesPrinted),
          jsonEncode(ambiguity.occurrenceRefs),
          index,
        ],
      );
    }
    for (var index = 0; index < documentary.entities.length; index++) {
      await _writeDocumentaryEntity(executor, documentary.entities[index], index);
    }
    await _writeDocumentaryExamples(executor, documentary.examples);
    await executor.runInsert(
      'INSERT INTO documentary_metadata ('
      'id, schema_version, catalog_version, entity_count, '
      'source_inventory_schema, source_id'
      ') VALUES (1, ?, ?, ?, ?, ?)',
      [
        documentary.schemaVersion,
        documentary.catalogVersion,
        documentary.entityCount,
        documentary.sourceInventorySchema,
        documentary.sourceId,
      ],
    );
  }

  Future<void> _writeDocumentaryEntity(
    QueryExecutor executor,
    DocumentaryEntity entity,
    int position,
  ) async {
    if (entity.pagesPhysical.length != entity.pagesPrinted.length) {
      throw FormatException(
        'Documentary entity "${entity.entityId}" has mismatched pages',
      );
    }
    final appKind = entity.appKind;
    final searchTerms = <String>[
      entity.entityId,
      entity.name,
      ...entity.sourceLabels,
      ...entity.aliases,
      ...entity.sourceVariants,
      ...entity.appIds,
      for (final variant in entity.recipeVariants) ...[
        variant.title,
        variant.sourceTitle,
        for (final item in variant.items) item.label,
      ],
    ];
    final searchText = foldDocumentarySearchText(searchTerms.join('\n'));
    await executor.runInsert(
      'INSERT INTO documentary_entities ('
      'entity_id, kind, name, app_kind, review_status, search_text, '
      'app_ids_json, source_labels_json, aliases_json, source_variants_json, '
      'pages_physical_json, pages_printed_json, pending_json, '
      'ambiguity_ids_json, occurrence_refs_json, '
      'component_occurrence_refs_json, position'
      ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        entity.entityId,
        entity.kind.code,
        entity.name,
        appKind?.code,
        entity.reviewStatus.code,
        searchText,
        jsonEncode(entity.appIds),
        jsonEncode(entity.sourceLabels),
        jsonEncode(entity.aliases),
        jsonEncode(entity.sourceVariants),
        jsonEncode(entity.pagesPhysical),
        jsonEncode(entity.pagesPrinted),
        jsonEncode(entity.pending),
        jsonEncode(entity.ambiguityIds),
        jsonEncode(entity.occurrenceRefs),
        jsonEncode(entity.componentOccurrenceRefs),
        position,
      ],
    );
    for (var index = 0; index < entity.pagesPhysical.length; index++) {
      await executor.runInsert(
        'INSERT INTO documentary_entity_pages ('
        'entity_id, page_physical, page_printed, position'
        ') VALUES (?, ?, ?, ?)',
        [
          entity.entityId,
          entity.pagesPhysical[index],
          entity.pagesPrinted[index],
          index,
        ],
      );
    }
    for (var index = 0; index < entity.quantities.length; index++) {
      final quantity = entity.quantities[index];
      await executor.runInsert(
        'INSERT INTO documentary_quantities ('
        'entity_id, position, kind, raw, amount_fraction, unit, '
        'shared_component, pages_physical_json'
        ') VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [
          entity.entityId,
          index,
          quantity.kind.code,
          quantity.raw,
          quantity.amountFraction,
          quantity.unit,
          quantity.sharedComponent ? 1 : 0,
          jsonEncode(quantity.pagesPhysical),
        ],
      );
    }
    for (
      var variantIndex = 0;
      variantIndex < entity.recipeVariants.length;
      variantIndex++
    ) {
      final variant = entity.recipeVariants[variantIndex];
      final example = variant.example;
      final variantId = await executor.runInsert(
        'INSERT INTO documentary_recipe_variants ('
        'entity_id, position, title, source_title, app_recipe_id, status, '
        'example_json, pending_json'
        ') VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [
          entity.entityId,
          variantIndex,
          variant.title,
          variant.sourceTitle,
          variant.appRecipeId,
          variant.status.code,
          example == null
              ? null
              : jsonEncode({
                  'example_id': example.exampleId,
                  'dish_occurrence_id': example.dishOccurrenceId,
                  'page_physical': example.pagePhysical,
                  'page_printed': example.pagePrinted,
                  'meal_slot': example.mealSlot,
                }),
          jsonEncode(variant.pending),
        ],
      );
      for (
        var blockIndex = 0;
        blockIndex < variant.blocks.length;
        blockIndex++
      ) {
        final block = variant.blocks[blockIndex];
        await executor.runInsert(
          'INSERT INTO documentary_variant_blocks ('
          'variant_id, position, menu_number, meal_slot, page_physical, '
          'page_printed, title_occurrence_id, occurrence_ids_json'
          ') VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
          [
            variantId,
            blockIndex,
            block.menuNumber,
            block.mealSlot,
            block.pagePhysical,
            block.pagePrinted,
            block.titleOccurrenceId,
            jsonEncode(block.occurrenceIds),
          ],
        );
      }
      for (var itemIndex = 0; itemIndex < variant.items.length; itemIndex++) {
        final item = variant.items[itemIndex];
        await executor.runInsert(
          'INSERT INTO documentary_variant_items ('
          'variant_id, position, entity_id, label, app_ingredient_id, kind, '
          'raw, amount_fraction, unit, page_physical, occurrence_id'
          ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            variantId,
            itemIndex,
            item.entityId,
            item.label,
            item.appIngredientId,
            item.kind.code,
            item.raw,
            item.amountFraction,
            item.unit,
            item.pagePhysical,
            item.occurrenceId,
          ],
        );
      }
    }
  }

  Future<void> _writeDocumentaryExamples(
    QueryExecutor executor,
    List<DocumentaryExample> examples,
  ) async {
    for (var index = 0; index < examples.length; index++) {
      final example = examples[index];
      await executor.runInsert(
        'INSERT INTO documentary_examples ('
        'example_id, page_physical, page_printed, meal_slot, kind, '
        'dish_entity_id, dish_occurrence_id, app_recipe_id, position'
        ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          example.id,
          example.pagePhysical,
          example.pagePrinted,
          example.mealSlot,
          example.kind,
          example.dishEntityId,
          example.dishOccurrenceId,
          example.appRecipeId,
          index,
        ],
      );
      for (
        var itemIndex = 0;
        itemIndex < example.items.length;
        itemIndex++
      ) {
        final item = example.items[itemIndex];
        await executor.runInsert(
          'INSERT INTO documentary_example_items ('
          'example_id, position, entity_id, label, app_ingredient_id, kind, '
          'raw, amount_fraction, unit, page_physical, occurrence_id'
          ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            example.id,
            itemIndex,
            item.entityId,
            item.label,
            item.appIngredientId,
            item.kind.code,
            item.raw,
            item.amountFraction,
            item.unit,
            item.pagePhysical,
            item.occurrenceId,
          ],
        );
      }
    }
  }

  Future<List<DocumentaryEntity>> _listDocumentaryEntities() async {
    final rows = await _database.select(
      '$_documentaryEntitySelect ORDER BY position',
    );
    return _readDocumentaryEntities(rows);
  }

  Future<List<DocumentaryEntity>> _readDocumentaryEntities(
    List<Map<String, Object?>> rows,
  ) async {
    if (rows.isEmpty) {
      return const [];
    }
    final entityIds = <String>[];
    for (final row in rows) {
      entityIds.add(
        _readString(row['entity_id'], 'documentary_entities.entity_id'),
      );
    }
    final pagesByEntity = <String, List<Map<String, Object?>>>{};
    final quantitiesByEntity = <String, List<Map<String, Object?>>>{};
    final variantsByEntity = <String, List<Map<String, Object?>>>{};
    final variantIds = <int>[];
    for (final chunk in _chunks(entityIds, 300)) {
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final pageRows = await _database.select(
        'SELECT entity_id, page_physical, page_printed '
        'FROM documentary_entity_pages '
        'WHERE entity_id IN ($placeholders) '
        'ORDER BY entity_id, position',
        chunk,
      );
      for (final row in pageRows) {
        pagesByEntity
            .putIfAbsent(
              _readString(
                row['entity_id'],
                'documentary_entity_pages.entity_id',
              ),
              () => [],
            )
            .add(row);
      }
      final quantityRows = await _database.select(
        'SELECT entity_id, kind, raw, amount_fraction, unit, shared_component, '
        'pages_physical_json '
        'FROM documentary_quantities '
        'WHERE entity_id IN ($placeholders) '
        'ORDER BY entity_id, position',
        chunk,
      );
      for (final row in quantityRows) {
        quantitiesByEntity
            .putIfAbsent(
              _readString(
                row['entity_id'],
                'documentary_quantities.entity_id',
              ),
              () => [],
            )
            .add(row);
      }
      final variantRows = await _database.select(
        'SELECT id, entity_id, title, source_title, app_recipe_id, status, '
        'example_json, pending_json '
        'FROM documentary_recipe_variants '
        'WHERE entity_id IN ($placeholders) '
        'ORDER BY entity_id, position',
        chunk,
      );
      for (final row in variantRows) {
        variantsByEntity
            .putIfAbsent(
              _readString(
                row['entity_id'],
                'documentary_recipe_variants.entity_id',
              ),
              () => [],
            )
            .add(row);
        variantIds.add(
          _readInt(row['id'], 'documentary_recipe_variants.id'),
        );
      }
    }
    final blocksByVariant = <int, List<Map<String, Object?>>>{};
    final itemsByVariant = <int, List<Map<String, Object?>>>{};
    for (final chunk in _chunks(variantIds, 300)) {
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final blockRows = await _database.select(
        'SELECT variant_id, menu_number, meal_slot, page_physical, '
        'page_printed, title_occurrence_id, occurrence_ids_json '
        'FROM documentary_variant_blocks '
        'WHERE variant_id IN ($placeholders) '
        'ORDER BY variant_id, position',
        chunk,
      );
      for (final row in blockRows) {
        blocksByVariant
            .putIfAbsent(
              _readInt(
                row['variant_id'],
                'documentary_variant_blocks.variant_id',
              ),
              () => [],
            )
            .add(row);
      }
      final itemRows = await _database.select(
        'SELECT variant_id, entity_id, label, app_ingredient_id, kind, raw, '
        'amount_fraction, unit, page_physical, occurrence_id '
        'FROM documentary_variant_items '
        'WHERE variant_id IN ($placeholders) '
        'ORDER BY variant_id, position',
        chunk,
      );
      for (final row in itemRows) {
        itemsByVariant
            .putIfAbsent(
              _readInt(
                row['variant_id'],
                'documentary_variant_items.variant_id',
              ),
              () => [],
            )
            .add(row);
      }
    }
    final result = <DocumentaryEntity>[];
    for (final row in rows) {
      final entityId = _readString(
        row['entity_id'],
        'documentary_entities.entity_id',
      );
      try {
        final appKindCode = _readOptionalString(
          row['app_kind'],
          'documentary_entities.app_kind',
        );
        final pageRows = pagesByEntity[entityId] ?? const [];
        final pagesPhysical = pageRows.isEmpty
            ? _decodeIntList(
                row['pages_physical_json'],
                'documentary_entities.pages_physical_json',
              )
            : [
                for (final page in pageRows)
                  _readInt(
                    page['page_physical'],
                    'documentary_entity_pages.page_physical',
                  ),
              ];
        final pagesPrinted = pageRows.isEmpty
            ? _decodeIntList(
                row['pages_printed_json'],
                'documentary_entities.pages_printed_json',
              )
            : [
                for (final page in pageRows)
                  _readInt(
                    page['page_printed'],
                    'documentary_entity_pages.page_printed',
                  ),
              ];
        result.add(
          DocumentaryEntity(
            entityId: entityId,
            kind: DocumentaryEntityKind.fromCode(
              _readString(row['kind'], 'documentary_entities.kind'),
            ),
            name: _readString(row['name'], 'documentary_entities.name'),
            sourceLabels: _decodeStringList(
              row['source_labels_json'],
              'documentary_entities.source_labels_json',
            ),
            aliases: _decodeStringList(
              row['aliases_json'],
              'documentary_entities.aliases_json',
            ),
            sourceVariants: _decodeStringList(
              row['source_variants_json'],
              'documentary_entities.source_variants_json',
            ),
            appKind: appKindCode == null
                ? null
                : DocumentaryAppKind.fromCode(appKindCode),
            appIds: _decodeStringList(
              row['app_ids_json'],
              'documentary_entities.app_ids_json',
            ),
            reviewStatus: DocumentaryReviewStatus.fromCode(
              _readString(
                row['review_status'],
                'documentary_entities.review_status',
              ),
            ),
            pagesPhysical: pagesPhysical,
            pagesPrinted: pagesPrinted,
            quantities: [
              for (final quantity in quantitiesByEntity[entityId] ?? const [])
                DocumentaryQuantity(
                  kind: DocumentaryQuantityKind.fromCode(
                    _readString(
                      quantity['kind'],
                      'documentary_quantities.kind',
                    ),
                  ),
                  raw: _readOptionalString(
                    quantity['raw'],
                    'documentary_quantities.raw',
                  ),
                  amountFraction: _readOptionalString(
                    quantity['amount_fraction'],
                    'documentary_quantities.amount_fraction',
                  ),
                  unit: _readOptionalString(
                    quantity['unit'],
                    'documentary_quantities.unit',
                  ),
                  sharedComponent:
                      _readInt(
                        quantity['shared_component'],
                        'documentary_quantities.shared_component',
                      ) ==
                      1,
                  pagesPhysical: _decodeIntList(
                    quantity['pages_physical_json'],
                    'documentary_quantities.pages_physical_json',
                  ),
                ),
            ],
            pending: _decodeStringList(
              row['pending_json'],
              'documentary_entities.pending_json',
            ),
            ambiguityIds: _decodeStringList(
              row['ambiguity_ids_json'],
              'documentary_entities.ambiguity_ids_json',
            ),
            occurrenceRefs: _decodeStringList(
              row['occurrence_refs_json'],
              'documentary_entities.occurrence_refs_json',
            ),
            componentOccurrenceRefs: _decodeStringList(
              row['component_occurrence_refs_json'],
              'documentary_entities.component_occurrence_refs_json',
            ),
            recipeVariants: [
              for (final variant in variantsByEntity[entityId] ?? const [])
                _documentaryVariantFromRows(
                  variant,
                  blocksByVariant[_readInt(
                        variant['id'],
                        'documentary_recipe_variants.id',
                      )] ??
                      const [],
                  itemsByVariant[_readInt(
                        variant['id'],
                        'documentary_recipe_variants.id',
                      )] ??
                      const [],
                ),
            ],
          ),
        );
      } on FormatException catch (error) {
        throw FormatException(
          'Invalid stored documentary entity "$entityId": ${error.message}',
        );
      } on ArgumentError catch (error) {
        throw FormatException(
          'Invalid stored documentary entity "$entityId": ${error.message}',
        );
      }
    }
    return result;
  }

  Future<List<DocumentaryExample>> _listDocumentaryExamples() async {
    final exampleRows = await _database.select(
      'SELECT example_id, page_physical, page_printed, meal_slot, kind, '
      'dish_entity_id, dish_occurrence_id, app_recipe_id '
      'FROM documentary_examples ORDER BY position',
    );
    final itemRows = await _database.select(
      'SELECT example_id, entity_id, label, app_ingredient_id, kind, raw, '
      'amount_fraction, unit, page_physical, occurrence_id '
      'FROM documentary_example_items ORDER BY example_id, position',
    );
    final itemsByExample = <String, List<Map<String, Object?>>>{};
    for (final row in itemRows) {
      itemsByExample
          .putIfAbsent(
            _readString(
              row['example_id'],
              'documentary_example_items.example_id',
            ),
            () => [],
          )
          .add(row);
    }
    final result = <DocumentaryExample>[];
    for (final row in exampleRows) {
      final exampleId = _readString(
        row['example_id'],
        'documentary_examples.example_id',
      );
      try {
        result.add(
          DocumentaryExample(
            id: exampleId,
            pagePhysical: _readInt(
              row['page_physical'],
              'documentary_examples.page_physical',
            ),
            pagePrinted: _readInt(
              row['page_printed'],
              'documentary_examples.page_printed',
            ),
            mealSlot: _readOptionalString(
              row['meal_slot'],
              'documentary_examples.meal_slot',
            ),
            kind: _readOptionalString(
              row['kind'],
              'documentary_examples.kind',
            ),
            dishEntityId: _readOptionalString(
              row['dish_entity_id'],
              'documentary_examples.dish_entity_id',
            ),
            dishOccurrenceId: _readOptionalString(
              row['dish_occurrence_id'],
              'documentary_examples.dish_occurrence_id',
            ),
            appRecipeId: _readOptionalString(
              row['app_recipe_id'],
              'documentary_examples.app_recipe_id',
            ),
            items: [
              for (final item in itemsByExample[exampleId] ?? const [])
                DocumentaryExampleItem(
                  entityId: _readString(
                    item['entity_id'],
                    'documentary_example_items.entity_id',
                  ),
                  label: _readString(
                    item['label'],
                    'documentary_example_items.label',
                  ),
                  appIngredientId: _readOptionalString(
                    item['app_ingredient_id'],
                    'documentary_example_items.app_ingredient_id',
                  ),
                  kind: DocumentaryQuantityKind.fromCode(
                    _readString(
                      item['kind'],
                      'documentary_example_items.kind',
                    ),
                  ),
                  raw: _readOptionalString(
                    item['raw'],
                    'documentary_example_items.raw',
                  ),
                  amountFraction: _readOptionalString(
                    item['amount_fraction'],
                    'documentary_example_items.amount_fraction',
                  ),
                  unit: _readOptionalString(
                    item['unit'],
                    'documentary_example_items.unit',
                  ),
                  pagePhysical: _readInt(
                    item['page_physical'],
                    'documentary_example_items.page_physical',
                  ),
                  occurrenceId: _readString(
                    item['occurrence_id'],
                    'documentary_example_items.occurrence_id',
                  ),
                ),
            ],
          ),
        );
      } on FormatException catch (error) {
        throw FormatException(
          'Invalid stored documentary example "$exampleId": ${error.message}',
        );
      } on ArgumentError catch (error) {
        throw FormatException(
          'Invalid stored documentary example "$exampleId": ${error.message}',
        );
      }
    }
    return result;
  }

  Future<List<DocumentaryAmbiguity>> _listDocumentaryAmbiguities() async {
    final rows = await _database.select(
      'SELECT ambiguity_id, topic, description, pages_physical_json, '
      'pages_printed_json, occurrence_refs_json '
      'FROM documentary_ambiguities ORDER BY position',
    );
    final result = <DocumentaryAmbiguity>[];
    for (final row in rows) {
      final ambiguityId = _readString(
        row['ambiguity_id'],
        'documentary_ambiguities.ambiguity_id',
      );
      try {
        result.add(
          DocumentaryAmbiguity(
            id: ambiguityId,
            topic: _readString(
              row['topic'],
              'documentary_ambiguities.topic',
            ),
            description: _readString(
              row['description'],
              'documentary_ambiguities.description',
            ),
            pagesPhysical: _decodeIntList(
              row['pages_physical_json'],
              'documentary_ambiguities.pages_physical_json',
            ),
            pagesPrinted: _decodeIntList(
              row['pages_printed_json'],
              'documentary_ambiguities.pages_printed_json',
            ),
            occurrenceRefs: _decodeStringList(
              row['occurrence_refs_json'],
              'documentary_ambiguities.occurrence_refs_json',
            ),
          ),
        );
      } on FormatException catch (error) {
        throw FormatException(
          'Invalid stored documentary ambiguity "$ambiguityId": '
          '${error.message}',
        );
      } on ArgumentError catch (error) {
        throw FormatException(
          'Invalid stored documentary ambiguity "$ambiguityId": '
          '${error.message}',
        );
      }
    }
    return result;
  }

  Future<SeedCatalog> loadOrSeedBundledCatalog(
    Future<BundledCatalog> Function() loadBundledCatalog, {
    required int bundledCatalogVersion,
  }) async {
    final metadata = await readMetadata();
    final documentaryMetadata = await readDocumentaryMetadata();
    final storedVersion = metadata?.catalogVersion;
    final documentaryIsCurrent =
        metadata != null &&
        documentaryMetadata != null &&
        documentaryMetadata.catalogVersion == metadata.catalogVersion &&
        documentaryMetadata.entityCount > 0;
    if (storedVersion != null &&
        storedVersion >= bundledCatalogVersion &&
        documentaryIsCurrent) {
      try {
        final catalog = await readStoredCatalog();
        await readStoredDocumentaryCatalog();
        return catalog;
      } on FormatException {
        // Fall through to rebuild the stored index from the bundle.
      } on StateError {
        // Fall through to rebuild the stored index from the bundle.
      }
    }
    if (storedVersion != null && storedVersion > bundledCatalogVersion) {
      return readStoredCatalog();
    }
    final bundle = await loadBundledCatalog();
    if (bundle.catalog.catalogVersion < bundledCatalogVersion) {
      throw FormatException(
        'Bundled catalog version ${bundle.catalog.catalogVersion} is older '
        'than expected $bundledCatalogVersion',
      );
    }
    if (bundle.catalog.catalogVersion < (storedVersion ?? 0)) {
      throw StateError(
        'Refusing to downgrade catalog from $storedVersion to '
        '${bundle.catalog.catalogVersion}',
      );
    }
    await replaceBundledCatalog(bundle);
    return readStoredCatalog();
  }

  Future<SeedCatalog> loadOrSeedCatalog(
    Future<SeedCatalog> Function() loadBundledCatalog,
  ) async {
    final metadata = await readMetadata();
    if (metadata != null) {
      return readStoredCatalog();
    }
    final catalog = await loadBundledCatalog();
    await replaceCatalog(catalog);
    return readStoredCatalog();
  }
}

const String _documentaryEntitySelect =
    'SELECT entity_id, kind, name, app_kind, review_status, app_ids_json, '
    'source_labels_json, aliases_json, source_variants_json, '
    'pages_physical_json, pages_printed_json, pending_json, '
    'ambiguity_ids_json, occurrence_refs_json, '
    'component_occurrence_refs_json '
    'FROM documentary_entities ';

String _escapeLikePattern(String value) {
  return value
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');
}

Iterable<List<T>> _chunks<T>(List<T> values, int size) sync* {
  for (var start = 0; start < values.length; start += size) {
    final end = start + size < values.length ? start + size : values.length;
    yield values.sublist(start, end);
  }
}

DocumentaryRecipeVariant _documentaryVariantFromRows(
  Map<String, Object?> row,
  List<Map<String, Object?>> blockRows,
  List<Map<String, Object?>> itemRows,
) {
  final exampleSource = _readOptionalString(
    row['example_json'],
    'documentary_recipe_variants.example_json',
  );
  DocumentaryVariantExample? example;
  if (exampleSource != null) {
    final Object? decoded;
    try {
      decoded = jsonDecode(exampleSource);
    } on FormatException catch (error) {
      throw FormatException(
        'documentary_recipe_variants.example_json is not valid JSON: $error',
      );
    }
    if (decoded is! Map) {
      throw const FormatException(
        'documentary_recipe_variants.example_json must be a JSON object',
      );
    }
    example = DocumentaryVariantExample.fromJson(
      Map<String, Object?>.from(decoded),
    );
  }
  return DocumentaryRecipeVariant(
    title: _readString(
      row['title'],
      'documentary_recipe_variants.title',
    ),
    sourceTitle: _readString(
      row['source_title'],
      'documentary_recipe_variants.source_title',
    ),
    appRecipeId: _readOptionalString(
      row['app_recipe_id'],
      'documentary_recipe_variants.app_recipe_id',
    ),
    status: DocumentaryVariantStatus.fromCode(
      _readString(row['status'], 'documentary_recipe_variants.status'),
    ),
    blocks: [
      for (final block in blockRows)
        DocumentaryVariantBlock(
          menuNumber: _readOptionalInt(
            block['menu_number'],
            'documentary_variant_blocks.menu_number',
          ),
          mealSlot: _readOptionalString(
            block['meal_slot'],
            'documentary_variant_blocks.meal_slot',
          ),
          pagePhysical: _readInt(
            block['page_physical'],
            'documentary_variant_blocks.page_physical',
          ),
          pagePrinted: _readInt(
            block['page_printed'],
            'documentary_variant_blocks.page_printed',
          ),
          titleOccurrenceId: _readString(
            block['title_occurrence_id'],
            'documentary_variant_blocks.title_occurrence_id',
          ),
          occurrenceIds: _decodeStringList(
            block['occurrence_ids_json'],
            'documentary_variant_blocks.occurrence_ids_json',
          ),
        ),
    ],
    items: [
      for (final item in itemRows)
        DocumentaryVariantItem(
          entityId: _readString(
            item['entity_id'],
            'documentary_variant_items.entity_id',
          ),
          label: _readString(
            item['label'],
            'documentary_variant_items.label',
          ),
          appIngredientId: _readOptionalString(
            item['app_ingredient_id'],
            'documentary_variant_items.app_ingredient_id',
          ),
          kind: DocumentaryQuantityKind.fromCode(
            _readString(item['kind'], 'documentary_variant_items.kind'),
          ),
          raw: _readOptionalString(
            item['raw'],
            'documentary_variant_items.raw',
          ),
          amountFraction: _readOptionalString(
            item['amount_fraction'],
            'documentary_variant_items.amount_fraction',
          ),
          unit: _readOptionalString(
            item['unit'],
            'documentary_variant_items.unit',
          ),
          pagePhysical: _readInt(
            item['page_physical'],
            'documentary_variant_items.page_physical',
          ),
          occurrenceId: _readString(
            item['occurrence_id'],
            'documentary_variant_items.occurrence_id',
          ),
        ),
    ],
    example: example,
    pending: _decodeStringList(
      row['pending_json'],
      'documentary_recipe_variants.pending_json',
    ),
  );
}

List<int> _decodeIntList(Object? value, String field) {
  if (value is! String) {
    throw FormatException('Stored field "$field" must be JSON text');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(value);
  } on FormatException catch (error) {
    throw FormatException('Stored field "$field" is not valid JSON: $error');
  }
  if (decoded is! List<Object?>) {
    throw FormatException('Stored field "$field" must be a JSON list');
  }
  final result = <int>[];
  for (final item in decoded) {
    if (item is! int) {
      throw FormatException('Stored field "$field" must contain integers');
    }
    result.add(item);
  }
  return result;
}

Ingredient _ingredientFromRow(Map<String, Object?> row) {
  final id = _readString(row['id'], 'ingredients.id');
  try {
    return Ingredient.fromJson({
      'id': id,
      'name': _readString(row['name'], 'ingredients.name'),
      'category': _readString(row['category'], 'ingredients.category'),
      'canonical_unit': _readString(
        row['canonical_unit'],
        'ingredients.canonical_unit',
      ),
      'aliases': _decodeStringList(
        row['aliases_json'],
        'ingredients.aliases_json',
      ),
      'tags': _decodeStringList(row['tags_json'], 'ingredients.tags_json'),
    });
  } on FormatException catch (error) {
    throw FormatException('Invalid stored ingredient "$id": ${error.message}');
  } on ArgumentError catch (error) {
    throw FormatException('Invalid stored ingredient "$id": ${error.message}');
  }
}

Recipe _recipeFromRow(
  Map<String, Object?> row,
  List<Map<String, Object?>> ingredientRows,
) {
  final id = _readString(row['id'], 'recipes.id');
  try {
    final yieldQuantity = _readOptionalString(
      row['yield_quantity'],
      'recipes.yield_quantity',
    );
    final yieldUnit = _readOptionalString(
      row['yield_unit'],
      'recipes.yield_unit',
    );
    final activeMinutes = _readOptionalInt(
      row['active_minutes'],
      'recipes.active_minutes',
    );
    final totalMinutes = _readOptionalInt(
      row['total_minutes'],
      'recipes.total_minutes',
    );
    final difficulty = _readOptionalString(
      row['difficulty'],
      'recipes.difficulty',
    );
    final storageSuggestion = _readOptionalString(
      row['storage_suggestion'],
      'recipes.storage_suggestion',
    );
    return Recipe.fromJson({
      'id': id,
      'name': _readString(row['name'], 'recipes.name'),
      'instructions': _readString(row['instructions'], 'recipes.instructions'),
      'base_servings': _readInt(row['base_servings'], 'recipes.base_servings'),
      'source': _readString(row['source'], 'recipes.source'),
      'ingredients': [
        for (final ingredientRow in ingredientRows)
          {
            'ingredient_id': _readString(
              ingredientRow['ingredient_id'],
              'recipe_ingredients.ingredient_id',
            ),
            'quantity': _readString(
              ingredientRow['quantity'],
              'recipe_ingredients.quantity',
            ),
            'unit': _readString(
              ingredientRow['unit'],
              'recipe_ingredients.unit',
            ),
          },
      ],
      'yield_quantity': ?yieldQuantity,
      'yield_unit': ?yieldUnit,
      'active_minutes': ?activeMinutes,
      'total_minutes': ?totalMinutes,
      'difficulty': ?difficulty,
      'techniques': _decodeStringList(
        row['techniques_json'],
        'recipes.techniques_json',
      ),
      'equipment': _decodeStringList(
        row['equipment_json'],
        'recipes.equipment_json',
      ),
      'tags': _decodeStringList(row['tags_json'], 'recipes.tags_json'),
      'storage_suggestion': ?storageSuggestion,
    });
  } on FormatException catch (error) {
    throw FormatException('Invalid stored recipe "$id": ${error.message}');
  } on ArgumentError catch (error) {
    throw FormatException('Invalid stored recipe "$id": ${error.message}');
  }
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

List<String> _decodeStringList(Object? value, String field) {
  if (value is! String) {
    throw FormatException('Stored field "$field" must be JSON text');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(value);
  } on FormatException catch (error) {
    throw FormatException('Stored field "$field" is not valid JSON: $error');
  }
  if (decoded is! List<Object?>) {
    throw FormatException('Stored field "$field" must be a JSON list');
  }
  final result = <String>[];
  for (final item in decoded) {
    if (item is! String) {
      throw FormatException('Stored field "$field" must contain strings');
    }
    result.add(item);
  }
  return result;
}
