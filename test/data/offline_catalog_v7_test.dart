import 'dart:io';

import 'package:despensa_optimizer/despensa_optimizer.dart';
import 'package:despensa_semanal/data/catalog/bundled_catalog.dart';
import 'package:despensa_semanal/data/catalog/catalog_bundle.dart';
import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/data/local/catalog_repository.dart';
import 'package:despensa_semanal/data/local/local_database.dart';
import 'package:despensa_semanal/data/local/preparation_repository.dart';
import 'package:despensa_semanal/data/local/user_data_repository.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const List<String> _documentaryTables = [
  'documentary_example_items',
  'documentary_examples',
  'documentary_variant_items',
  'documentary_variant_blocks',
  'documentary_recipe_variants',
  'documentary_quantities',
  'documentary_entity_pages',
  'documentary_entities',
  'documentary_ambiguities',
  'documentary_metadata',
];

SeedCatalog _seedV1FromFixtures() => SeedCatalog.fromJsonStrings(
  ingredientsSource: File(
    'test/fixtures/catalog_v1/ingredients.json',
  ).readAsStringSync(),
  recipesSource: File(
    'test/fixtures/catalog_v1/recipes.json',
  ).readAsStringSync(),
);

Map<String, Object?> _quantitySignature(DocumentaryQuantity quantity) => {
  'kind': quantity.kind.code,
  'raw': quantity.raw,
  'amount_fraction': quantity.amountFraction,
  'unit': quantity.unit,
  'shared_component': quantity.sharedComponent,
  'pages_physical': quantity.pagesPhysical,
};

Map<String, Object?> _blockSignature(DocumentaryVariantBlock block) => {
  'menu_number': block.menuNumber,
  'meal_slot': block.mealSlot,
  'page_physical': block.pagePhysical,
  'page_printed': block.pagePrinted,
  'title_occurrence_id': block.titleOccurrenceId,
  'occurrence_ids': block.occurrenceIds,
};

Map<String, Object?> _variantItemSignature(DocumentaryVariantItem item) => {
  'entity_id': item.entityId,
  'label': item.label,
  'app_ingredient_id': item.appIngredientId,
  'kind': item.kind.code,
  'raw': item.raw,
  'amount_fraction': item.amountFraction,
  'unit': item.unit,
  'page_physical': item.pagePhysical,
  'occurrence_id': item.occurrenceId,
};

Map<String, Object?>? _variantExampleSignature(
  DocumentaryVariantExample? example,
) {
  if (example == null) {
    return null;
  }
  return {
    'example_id': example.exampleId,
    'dish_occurrence_id': example.dishOccurrenceId,
    'page_physical': example.pagePhysical,
    'page_printed': example.pagePrinted,
    'meal_slot': example.mealSlot,
  };
}

Map<String, Object?> _variantSignature(DocumentaryRecipeVariant variant) => {
  'title': variant.title,
  'source_title': variant.sourceTitle,
  'app_recipe_id': variant.appRecipeId,
  'status': variant.status.code,
  'blocks': [for (final block in variant.blocks) _blockSignature(block)],
  'items': [for (final item in variant.items) _variantItemSignature(item)],
  'example': _variantExampleSignature(variant.example),
  'pending': variant.pending,
};

Map<String, Object?> _entitySignature(DocumentaryEntity entity) => {
  'entity_id': entity.entityId,
  'kind': entity.kind.code,
  'name': entity.name,
  'source_labels': entity.sourceLabels,
  'aliases': entity.aliases,
  'source_variants': entity.sourceVariants,
  'app_kind': entity.appKind?.code,
  'app_ids': entity.appIds,
  'review_status': entity.reviewStatus.code,
  'pages_physical': entity.pagesPhysical,
  'pages_printed': entity.pagesPrinted,
  'quantities': [
    for (final quantity in entity.quantities) _quantitySignature(quantity),
  ],
  'pending': entity.pending,
  'ambiguity_ids': entity.ambiguityIds,
  'occurrence_refs': entity.occurrenceRefs,
  'component_occurrence_refs': entity.componentOccurrenceRefs,
  'recipe_variants': [
    for (final variant in entity.recipeVariants) _variantSignature(variant),
  ],
};

Map<String, Object?> _exampleItemSignature(DocumentaryExampleItem item) => {
  'entity_id': item.entityId,
  'label': item.label,
  'app_ingredient_id': item.appIngredientId,
  'kind': item.kind.code,
  'raw': item.raw,
  'amount_fraction': item.amountFraction,
  'unit': item.unit,
  'page_physical': item.pagePhysical,
  'occurrence_id': item.occurrenceId,
};

Map<String, Object?> _exampleSignature(DocumentaryExample example) => {
  'id': example.id,
  'page_physical': example.pagePhysical,
  'page_printed': example.pagePrinted,
  'meal_slot': example.mealSlot,
  'kind': example.kind,
  'dish_entity_id': example.dishEntityId,
  'dish_occurrence_id': example.dishOccurrenceId,
  'app_recipe_id': example.appRecipeId,
  'items': [
    for (final item in example.items) _exampleItemSignature(item),
  ],
};

Map<String, Object?> _ambiguitySignature(DocumentaryAmbiguity ambiguity) => {
  'id': ambiguity.id,
  'topic': ambiguity.topic,
  'description': ambiguity.description,
  'pages_physical': ambiguity.pagesPhysical,
  'pages_printed': ambiguity.pagesPrinted,
  'occurrence_refs': ambiguity.occurrenceRefs,
};

Map<String, Object?> _documentarySignature(DocumentaryCatalog catalog) => {
  'schema_version': catalog.schemaVersion,
  'catalog_version': catalog.catalogVersion,
  'source_inventory_schema': catalog.sourceInventorySchema,
  'source_id': catalog.sourceId,
  'entities': [
    for (final entity in catalog.entities) _entitySignature(entity),
  ],
  'examples': [
    for (final example in catalog.examples) _exampleSignature(example),
  ],
  'ambiguities': [
    for (final ambiguity in catalog.ambiguities) _ambiguitySignature(ambiguity),
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BundledCatalog bundle;

  setUpAll(() async {
    bundle = await loadBundledCatalog();
  });

  test('arranque real integra catálogo v2 e índice documental de 306 fichas', () async {
    final database = LocalDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = CatalogRepository(database);

    final catalog = await repository.loadOrSeedBundledCatalog(
      loadBundledCatalog,
      bundledCatalogVersion: bundledCatalogVersion,
    );

    expect(catalog.schemaVersion, 1);
    expect(catalog.catalogVersion, 2);
    expect(catalog.ingredients, hasLength(136));
    expect(catalog.recipes, hasLength(36));

    final metadata = await repository.readDocumentaryMetadata();
    expect(metadata, isNotNull);
    expect(metadata!.schemaVersion, 1);
    expect(metadata.catalogVersion, 2);
    expect(metadata.entityCount, 306);
    expect(metadata.sourceInventorySchema, 'cartera-inventory-1');
    expect(metadata.sourceId, 'cartera_alimentacion_2024');

    final documentary = await repository.readStoredDocumentaryCatalog();
    expect(documentary.entityCount, 306);
    expect(documentary.examples, hasLength(8));
    expect(documentary.ambiguities, hasLength(25));

    final counts = await database.select('''
      SELECT
        (SELECT COUNT(*) FROM documentary_entities) AS entities,
        (SELECT COUNT(*) FROM documentary_examples) AS examples,
        (SELECT COUNT(*) FROM documentary_ambiguities) AS ambiguities,
        (SELECT COUNT(*) FROM documentary_recipe_variants) AS variants
    ''');
    expect(counts.single, {
      'entities': 306,
      'examples': 8,
      'ambiguities': 25,
      'variants': 102,
    });

    var loads = 0;
    final offline = await repository.loadOrSeedBundledCatalog(() async {
      loads++;
      throw StateError('No debe recargar assets con índice vigente');
    }, bundledCatalogVersion: bundledCatalogVersion);
    expect(loads, 0);
    expect(offline.ingredients, hasLength(136));
    expect(offline.recipes, hasLength(36));
  });

  test('escribe y relee las 306 fichas v2 sin pérdida', () async {
    final database = LocalDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = CatalogRepository(database);

    await repository.replaceBundledCatalog(bundle);

    final storedDocumentary = await repository.readStoredDocumentaryCatalog();
    expect(storedDocumentary.entityCount, 306);
    expect(
      _documentarySignature(storedDocumentary),
      _documentarySignature(bundle.documentary),
    );
    final storedCatalog = await repository.readStoredCatalog();
    expect(storedCatalog.schemaVersion, 1);
    expect(storedCatalog.catalogVersion, 2);
    expect(storedCatalog.ingredients, bundle.catalog.ingredients);
    expect(storedCatalog.recipes, bundle.catalog.recipes);
  });

  test('API pública de consulta filtra, busca y enlaza fichas', () async {
    final database = LocalDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = CatalogRepository(database);
    await repository.replaceBundledCatalog(bundle);

    expect(await repository.listDocumentaryEntities(), hasLength(306));
    expect(
      await repository.listDocumentaryEntities(kind: DocumentaryEntityKind.dish),
      hasLength(88),
    );
    expect(
      await repository.listDocumentaryEntities(
        kind: DocumentaryEntityKind.beverage,
      ),
      hasLength(12),
    );
    expect(
      await repository.listDocumentaryEntities(
        reviewStatus: DocumentaryReviewStatus.documentaryOnly,
      ),
      hasLength(138),
    );
    final expectedPendingDishes = bundle.documentary.entities
        .where(
          (entity) =>
              entity.kind == DocumentaryEntityKind.dish &&
              entity.reviewStatus == DocumentaryReviewStatus.pendingReview,
        )
        .length;
    expect(
      await repository.listDocumentaryEntities(
        kind: DocumentaryEntityKind.dish,
        reviewStatus: DocumentaryReviewStatus.pendingReview,
      ),
      hasLength(expectedPendingDishes),
    );

    final aguacate = await repository.findDocumentaryEntity('ing:aguacate');
    expect(aguacate, isNotNull);
    expect(aguacate!.name, 'Aguacate');
    expect(aguacate.kind, DocumentaryEntityKind.ingredient);
    expect(aguacate.appKind, DocumentaryAppKind.ingredient);
    expect(aguacate.appIds, ['ing_aguacate']);
    expect(await repository.findDocumentaryEntity('ing:no_existe'), isNull);

    final accented = await repository.searchDocumentaryEntities('ATÚN');
    expect(accented.map((entity) => entity.entityId), contains('ing:atun'));
    final ingredientMatches = await repository.searchDocumentaryEntities(
      'ATÚN',
      kind: DocumentaryEntityKind.ingredient,
    );
    expect(ingredientMatches, isNotEmpty);
    expect(
      ingredientMatches.every(
        (entity) => entity.kind == DocumentaryEntityKind.ingredient,
      ),
      isTrue,
    );
    final multiTerm = await repository.searchDocumentaryEntities('tortilla maiz');
    expect(
      multiTerm.map((entity) => entity.entityId),
      contains('ing:tortilla_de_maiz'),
    );
    final filtered = await repository.searchDocumentaryEntities(
      'atun',
      kind: DocumentaryEntityKind.dish,
    );
    expect(filtered, isNotEmpty);
    expect(
      filtered.every((entity) => entity.kind == DocumentaryEntityKind.dish),
      isTrue,
    );
    expect(await repository.searchDocumentaryEntities('%'), isEmpty);

    final forEggs = await repository.documentaryEntitiesForApp('mexican_eggs');
    expect(
      forEggs.map((entity) => entity.entityId),
      contains('dish:huevo_a_la_mexicana'),
    );
    expect(
      (await repository.documentaryEntitiesForApp('ing_aguacate'))
          .map((entity) => entity.entityId),
      contains('ing:aguacate'),
    );
    expect(
      await repository.documentaryEntitiesForApp('app_id_inexistente'),
      isEmpty,
    );
  });

  test(
    'migra schema v6 con seed v1 conservando datos personales y actualiza a v2',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'despensa_semanal_v7_migration_',
      );
      try {
        final file = File('${directory.path}/legacy_v6.sqlite');
        final seedV1 = _seedV1FromFixtures();
        final legacyRecipe = Recipe(
          id: 'legacy_plate',
          name: 'Plato legado',
          instructions: 'Cocer el pollo.',
          baseServings: 2,
          ingredients: [
            RecipeIngredient(
              ingredientId: 'chicken',
              quantity: Quantity(
                amount: Decimal.fromInt(60),
                unit: CanonicalUnit.gram,
              ),
            ),
          ],
          source: 'internal:test',
        );
        final expectedPlan = [
          RecipePlanItem(recipeId: 'legacy_plate', batches: 1),
          RecipePlanItem(recipeId: 'mexican_eggs', batches: 1),
        ];
        final expectedVariant = RecipeVariant(
          id: 'legacy_plate_variant',
          baseRecipeId: 'legacy_plate',
          name: 'Plato con claras',
          replacements: [
            RecipeReplacement(
              sourceIngredientId: 'chicken',
              targetIngredientId: 'egg_whites',
              quantity: Quantity(
                amount: Decimal.fromInt(3),
                unit: CanonicalUnit.piece,
              ),
            ),
          ],
        );
        final expectedPreferences = UserPreferences(
          priorityOrder: const [
            OptimizationPriority.inventoryUse,
            OptimizationPriority.cost,
          ],
          preferredIngredientIds: const ['egg'],
          vetoedIngredientIds: const ['tuna'],
          defaultDiners: 3,
        );
        final expectedPrice = IngredientPrice(
          ingredientId: 'chicken',
          brand: 'Mercado',
          unitPriceMxn: Decimal.parse('0.05'),
        );

        Future<void> expectPersonalData(LocalDatabase database) async {
          final userData = UserDataRepository(database);
          final preparations = PreparationRepository(database);
          expect(await userData.readPlan(), expectedPlan);
          expect(await userData.readShoppingMarks(), {'egg'});
          final movements = await userData.readMovements();
          expect(movements, hasLength(4));
          expect(inventoryBalances(movements), {
            'chicken': Decimal.fromInt(900),
            'egg': Decimal.fromInt(20),
          });
          expect(await userData.readPrices(), [expectedPrice]);
          expect(await userData.readBudgetMxn(), Decimal.parse('450.50'));
          expect(await userData.readPreferences(), expectedPreferences);
          final variants = await userData.readVariants();
          expect(variants, hasLength(1));
          expect(variants.single.id, expectedVariant.id);
          expect(variants.single.baseRecipeId, expectedVariant.baseRecipeId);
          expect(variants.single.name, expectedVariant.name);
          expect(variants.single.replacements, expectedVariant.replacements);

          final snapshot = await preparations.readPreparation();
          expect(snapshot.batches, hasLength(1));
          final batch = snapshot.batches.single;
          expect(batch.id, 1);
          expect(batch.recipeId, legacyRecipe.id);
          expect(batch.cookedAt, DateTime.utc(2026, 12, 28));
          expect(batch.initialPortions, Decimal.fromInt(2));
          expect(batch.location, BatchLocation.fridge);
          expect(snapshot.movements, hasLength(1));
          expect(snapshot.movements.single.kind, BatchMovementKind.production);
          expect(snapshot.movements.single.quantity, Decimal.fromInt(2));
          expect(snapshot.assignments, hasLength(1));
          final assignment = snapshot.assignments.single;
          expect(assignment.status, AssignmentStatus.active);
          expect(assignment.mealLabel, 'Comida');
          expect(assignment.portions, Decimal.fromInt(1));
          expect(assignment.diners, 2);
        }

        final legacy = LocalDatabase(NativeDatabase(file));
        final legacyCatalog = CatalogRepository(legacy);
        final legacyUserData = UserDataRepository(legacy);
        final legacyPreparations = PreparationRepository(legacy);

        await legacyCatalog.replaceCatalog(seedV1);
        await legacyUserData.replacePlan([
          RecipePlanItem(recipeId: legacyRecipe.id, batches: 2),
          RecipePlanItem(recipeId: 'mexican_eggs', batches: 1),
        ]);
        await legacyUserData.addMovement(
          InventoryMovement(
            ingredientId: 'chicken',
            kind: InventoryMovementKind.entry,
            quantity: Decimal.fromInt(1000),
          ),
        );
        await legacyUserData.addMovement(
          InventoryMovement(
            ingredientId: 'egg',
            kind: InventoryMovementKind.entry,
            quantity: Decimal.fromInt(20),
          ),
        );
        await legacyPreparations.cookFromPlan(
          recipe: legacyRecipe,
          batches: 1,
          cookedAt: DateTime.utc(2026, 12, 28, 20),
          location: BatchLocation.fridge,
        );
        await legacyUserData.addMovement(
          InventoryMovement(
            ingredientId: 'chicken',
            kind: InventoryMovementKind.waste,
            quantity: Decimal.fromInt(40),
          ),
        );
        await legacyPreparations.assignPortions(
          batchId: 1,
          date: DateTime.utc(2026, 12, 29, 8),
          mealLabel: 'Comida',
          portions: Decimal.fromInt(1),
          diners: 2,
        );
        await legacyUserData.savePrice(expectedPrice);
        await legacyUserData.savePreferences(expectedPreferences);
        await legacyUserData.saveBudgetMxn(Decimal.parse('450.50'));
        await legacyUserData.saveVariant(expectedVariant);
        await legacyUserData.setShoppingMark('egg', marked: true);

        for (final table in _documentaryTables) {
          await legacy.execute('DROP TABLE IF EXISTS $table');
        }
        await legacy.execute('PRAGMA user_version = 6');
        await legacy.close();

        final upgraded = LocalDatabase(NativeDatabase(file));
        final upgradedCatalog = CatalogRepository(upgraded);
        try {
          expect(LocalDatabase.currentSchemaVersion, 7);
          final versionRows = await upgraded.select('PRAGMA user_version');
          expect(versionRows.single['user_version'], 7);
          final tables = await upgraded.select(
            "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name",
          );
          expect(
            tables.map((row) => row['name']),
            containsAll(_documentaryTables),
          );

          final storedV1 = await upgradedCatalog.readStoredCatalog();
          expect(storedV1.catalogVersion, 1);
          expect(storedV1.ingredients, seedV1.ingredients);
          expect(storedV1.recipes, seedV1.recipes);
          expect(await upgradedCatalog.readDocumentaryMetadata(), isNull);
          await expectLater(
            upgradedCatalog.readStoredDocumentaryCatalog(),
            throwsStateError,
          );
          await expectPersonalData(upgraded);

          final upgradedResult = await upgradedCatalog.loadOrSeedBundledCatalog(
            loadBundledCatalog,
            bundledCatalogVersion: bundledCatalogVersion,
          );
          expect(upgradedResult.schemaVersion, 1);
          expect(upgradedResult.catalogVersion, 2);
          expect(upgradedResult.ingredients, hasLength(136));
          expect(upgradedResult.recipes, hasLength(36));
          final documentary = await upgradedCatalog
              .readStoredDocumentaryCatalog();
          expect(documentary.entityCount, 306);
          expect(documentary.catalogVersion, 2);
          expect(
            _documentarySignature(documentary),
            _documentarySignature(bundle.documentary),
          );
          await expectPersonalData(upgraded);
        } finally {
          await upgraded.close();
        }

        final reopened = LocalDatabase(NativeDatabase(file));
        final reopenedCatalog = CatalogRepository(reopened);
        try {
          var loads = 0;
          final restored = await reopenedCatalog.loadOrSeedBundledCatalog(
            () async {
              loads++;
              throw StateError('Debe restaurar desde disco sin assets');
            },
            bundledCatalogVersion: bundledCatalogVersion,
          );
          expect(loads, 0);
          expect(restored.catalogVersion, 2);
          expect(restored.ingredients, hasLength(136));
          expect(restored.recipes, hasLength(36));
          expect(
            (await reopenedCatalog.readStoredDocumentaryCatalog()).entityCount,
            306,
          );
          await expectPersonalData(reopened);
        } finally {
          await reopened.close();
        }
      } finally {
        directory.deleteSync(recursive: true);
      }
    },
  );

  test(
    'recupera índice incompleto y revierte reemplazos fallidos sin pérdida',
    () async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = CatalogRepository(database);
      final userData = UserDataRepository(database);

      final initialCatalog = await repository.loadOrSeedBundledCatalog(
        loadBundledCatalog,
        bundledCatalogVersion: bundledCatalogVersion,
      );
      final expectedPlan = [
        RecipePlanItem(recipeId: 'mexican_eggs', batches: 2),
      ];
      final expectedPreferences = UserPreferences(
        priorityOrder: const [OptimizationPriority.cost],
        vetoedIngredientIds: const ['tuna'],
        defaultDiners: 4,
      );
      await userData.replacePlan(expectedPlan);
      await userData.addMovement(
        InventoryMovement(
          ingredientId: 'chicken',
          kind: InventoryMovementKind.entry,
          quantity: Decimal.fromInt(500),
        ),
      );
      await userData.savePrice(
        IngredientPrice(
          ingredientId: 'chicken',
          brand: 'Local',
          unitPriceMxn: Decimal.parse('0.04'),
        ),
      );
      await userData.savePreferences(expectedPreferences);
      await userData.saveBudgetMxn(Decimal.parse('200'));

      Future<void> expectPersonalData() async {
        expect(await userData.readPlan(), expectedPlan);
        expect(
          inventoryBalances(await userData.readMovements())['chicken'],
          Decimal.fromInt(500),
        );
        expect((await userData.readPrices()).single.brand, 'Local');
        expect(await userData.readPreferences(), expectedPreferences);
        expect(await userData.readBudgetMxn(), Decimal.parse('200'));
      }

      await database.execute('DELETE FROM documentary_entities');
      var loads = 0;
      final recovered = await repository.loadOrSeedBundledCatalog(() async {
        loads++;
        return bundle;
      }, bundledCatalogVersion: bundledCatalogVersion);
      expect(loads, 1);
      expect(recovered.ingredients, initialCatalog.ingredients);
      expect(recovered.recipes, initialCatalog.recipes);
      expect(
        _documentarySignature(
          await repository.readStoredDocumentaryCatalog(),
        ),
        _documentarySignature(bundle.documentary),
      );
      await expectPersonalData();

      await database.execute('''
        CREATE TRIGGER fail_documentary_insert
        BEFORE INSERT ON documentary_entities
        BEGIN
          SELECT RAISE(ABORT, 'fallo documental');
        END
      ''');
      await expectLater(
        repository.replaceBundledCatalog(bundle),
        throwsA(isA<Exception>()),
      );
      final preservedCatalog = await repository.readStoredCatalog();
      expect(preservedCatalog.ingredients, initialCatalog.ingredients);
      expect(preservedCatalog.recipes, initialCatalog.recipes);
      expect(
        _documentarySignature(
          await repository.readStoredDocumentaryCatalog(),
        ),
        _documentarySignature(bundle.documentary),
      );
      await expectPersonalData();

      await database.execute('DROP TRIGGER fail_documentary_insert');
      await repository.replaceBundledCatalog(bundle);
      expect(
        (await repository.readStoredDocumentaryCatalog()).entityCount,
        306,
      );

      final empty = LocalDatabase(NativeDatabase.memory());
      addTearDown(empty.close);
      final emptyRepository = CatalogRepository(empty);
      await expectLater(
        emptyRepository.loadOrSeedBundledCatalog(
          () async => throw const FormatException('bundle inválido'),
          bundledCatalogVersion: bundledCatalogVersion,
        ),
        throwsFormatException,
      );
      expect(await emptyRepository.readMetadata(), isNull);
      expect(await emptyRepository.readDocumentaryMetadata(), isNull);
      expect(
        (await empty.select(
          'SELECT COUNT(*) AS total FROM documentary_entities',
        )).single['total'],
        0,
      );
      expect(
        (await empty.select('SELECT COUNT(*) AS total FROM ingredients'))
            .single['total'],
        0,
      );
    },
  );
}
