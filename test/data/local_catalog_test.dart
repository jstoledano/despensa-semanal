import 'dart:convert';
import 'dart:io';

import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/data/local/catalog_repository.dart';
import 'package:despensa_semanal/data/local/local_database.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

SeedCatalog seedFromAssets() => SeedCatalog.fromJsonStrings(
  ingredientsSource: File('assets/data/ingredients.json').readAsStringSync(),
  recipesSource: File('assets/data/recipes.json').readAsStringSync(),
);

Future<Map<String, int>> tableCounts(LocalDatabase database) async {
  final rows = await database.select('''
    SELECT
      (SELECT COUNT(*) FROM ingredients) AS ingredients,
      (SELECT COUNT(*) FROM recipes) AS recipes,
      (SELECT COUNT(*) FROM recipe_ingredients) AS recipe_ingredients,
      (SELECT COUNT(*) FROM catalog_metadata) AS catalog_metadata
  ''');
  final row = rows.single;
  return {
    for (final key in [
      'ingredients',
      'recipes',
      'recipe_ingredients',
      'catalog_metadata',
    ])
      key: row[key]! as int,
  };
}

void main() {
  group('CatalogRepository', () {
    test('carga inicial transaccional y deja tablas consultables', () async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = CatalogRepository(database);
      final seed = seedFromAssets();
      var loads = 0;

      final catalog = await repository.loadOrSeedCatalog(() async {
        loads++;
        return seed;
      });

      expect(loads, 1);
      expect(catalog.schemaVersion, 1);
      expect(catalog.catalogVersion, 2);
      expect(catalog.ingredients, seed.ingredients);
      expect(catalog.recipes, seed.recipes);
      expect(catalog.ingredients, hasLength(136));
      expect(catalog.recipes, hasLength(36));

      final metadata = await repository.readMetadata();
      expect(metadata, isNotNull);
      expect(metadata!.schemaVersion, 1);
      expect(metadata.catalogVersion, 2);

      expect(await tableCounts(database), {
        'ingredients': 136,
        'recipes': 36,
        'recipe_ingredients': 155,
        'catalog_metadata': 1,
      });
      final tables = await database.select(
        "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name",
      );
      expect(
        tables.map((row) => row['name']),
        containsAll([
          'ingredients',
          'recipes',
          'recipe_ingredients',
          'catalog_metadata',
        ]),
      );
      final ingredientRows = await database.select(
        'SELECT name FROM ingredients WHERE id = ?',
        ['chicken'],
      );
      expect(ingredientRows.single['name'], 'Pollo');
      final recipeRows = await database.select(
        'SELECT name FROM recipes WHERE id = ?',
        ['mexican_eggs'],
      );
      expect(recipeRows.single['name'], 'Huevos a la mexicana');
    });

    test('lee offline desde SQLite sin volver a cargar assets', () async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = CatalogRepository(database);
      final seed = seedFromAssets();

      final first = await repository.loadOrSeedCatalog(() async => seed);
      var loads = 0;
      final second = await repository.loadOrSeedCatalog(() async {
        loads++;
        throw StateError('No debe cargar assets con catálogo almacenado');
      });

      expect(loads, 0);
      expect(second.ingredients, first.ingredients);
      expect(second.recipes, first.recipes);
      expect(second.catalogVersion, first.catalogVersion);
    });

    test(
      'conserva el catálogo al cerrar y reabrir la base en archivo',
      () async {
        final directory = Directory.systemTemp.createTempSync(
          'despensa_semanal_offline_',
        );
        try {
          final file = File('${directory.path}/despensa_semanal.sqlite');
          final seed = seedFromAssets();

          final firstDatabase = LocalDatabase(NativeDatabase(file));
          try {
            await CatalogRepository(firstDatabase).replaceCatalog(seed);
          } finally {
            await firstDatabase.close();
          }

          final reopenedDatabase = LocalDatabase(NativeDatabase(file));
          try {
            var loads = 0;
            final restored = await CatalogRepository(reopenedDatabase)
                .loadOrSeedCatalog(() async {
                  loads++;
                  throw StateError('Debe restaurar desde disco');
                });
            expect(loads, 0);
            expect(restored.schemaVersion, seed.schemaVersion);
            expect(restored.catalogVersion, seed.catalogVersion);
            expect(restored.ingredients, seed.ingredients);
            expect(restored.recipes, seed.recipes);
          } finally {
            await reopenedDatabase.close();
          }
        } finally {
          directory.deleteSync(recursive: true);
        }
      },
    );

    test(
      'un reemplazo fallido conserva el catálogo anterior íntegro',
      () async {
        final database = LocalDatabase(NativeDatabase.memory());
        addTearDown(database.close);
        final repository = CatalogRepository(database);
        final original = seedFromAssets();
        await repository.replaceCatalog(original);
        await database.execute('''
        CREATE TRIGGER fail_recipe_insert
        BEFORE INSERT ON recipes
        BEGIN
          SELECT RAISE(ABORT, 'fallo simulado');
        END
      ''');

        final replacement = SeedCatalog(
          ingredientCatalog: IngredientCatalog(
            schemaVersion: original.schemaVersion,
            catalogVersion: original.catalogVersion + 1,
            ingredients: [
              for (final ingredient in original.ingredients)
                Ingredient(
                  id: ingredient.id,
                  name: '${ingredient.name} actualizado',
                  category: ingredient.category,
                  canonicalUnit: ingredient.canonicalUnit,
                  aliases: ingredient.aliases,
                  tags: ingredient.tags,
                ),
            ],
          ),
          recipeCatalog: RecipeCatalog(
            schemaVersion: original.schemaVersion,
            catalogVersion: original.catalogVersion + 1,
            recipes: original.recipes,
          ),
        );

        await expectLater(
          repository.replaceCatalog(replacement),
          throwsA(isA<Exception>()),
        );

        final preserved = await repository.readStoredCatalog();
        expect(preserved.catalogVersion, original.catalogVersion);
        expect(preserved.ingredients, original.ingredients);
        expect(preserved.recipes, original.recipes);
      },
    );

    test('una carga inicial inválida no deja filas parciales', () async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = CatalogRepository(database);

      await expectLater(
        repository.loadOrSeedCatalog(
          () async => throw const FormatException('catálogo inválido'),
        ),
        throwsFormatException,
      );

      expect(await repository.readMetadata(), isNull);
      expect(await tableCounts(database), {
        'ingredients': 0,
        'recipes': 0,
        'recipe_ingredients': 0,
        'catalog_metadata': 0,
      });

      final recovered = await repository.loadOrSeedCatalog(
        () async => seedFromAssets(),
      );
      expect(recovered.ingredients, hasLength(136));
      expect(recovered.recipes, hasLength(36));
    });

    test('conserva campos opcionales y decimales exactos', () async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = CatalogRepository(database);

      final seed = SeedCatalog.fromJsonStrings(
        ingredientsSource: jsonEncode({
          'schema_version': 1,
          'catalog_version': 1,
          'ingredients': [
            {
              'id': 'chicken_breast',
              'name': 'Pechuga de pollo',
              'category': 'protein',
              'canonical_unit': 'g',
              'aliases': ['pechuga', 'pollo'],
              'tags': ['magra'],
            },
          ],
        }),
        recipesSource: jsonEncode({
          'schema_version': 1,
          'catalog_version': 1,
          'recipes': [
            {
              'id': 'simple_chicken',
              'name': 'Pollo sencillo',
              'instructions': 'Cocinar la pechuga a fuego medio.',
              'base_servings': 2,
              'ingredients': [
                {
                  'ingredient_id': 'chicken_breast',
                  'quantity': '62.5',
                  'unit': 'g',
                },
              ],
              'source': 'internal:test',
              'yield_quantity': '2.5',
              'yield_unit': 'g',
              'active_minutes': 5,
              'total_minutes': 15,
              'difficulty': 'easy',
              'techniques': ['fried'],
              'equipment': ['pan'],
              'tags': ['lunch'],
              'storage_suggestion': 'Refrigerar hasta 3 días.',
            },
          ],
        }),
      );

      await repository.replaceCatalog(seed);
      final restored = await repository.readStoredCatalog();

      expect(restored.ingredients, seed.ingredients);
      expect(restored.recipes, seed.recipes);
      final recipe = restored.recipes.single;
      expect(recipe.yieldQuantity, Decimal.parse('2.5'));
      expect(recipe.ingredients.single.quantity.amount, Decimal.parse('62.5'));
      expect(restored.ingredients.single.aliases, ['pechuga', 'pollo']);
    });
  });
}
