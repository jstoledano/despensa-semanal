import 'dart:convert';

import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/data/local/local_database.dart';
import 'package:despensa_semanal/domain/domain.dart';

final class CatalogMetadata {
  const CatalogMetadata({
    required this.schemaVersion,
    required this.catalogVersion,
  });

  final int schemaVersion;
  final int catalogVersion;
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

  Future<void> replaceCatalog(SeedCatalog catalog) {
    return _database.transaction((executor) async {
      await executor.runCustom('DELETE FROM recipe_ingredients');
      await executor.runCustom('DELETE FROM recipes');
      await executor.runCustom('DELETE FROM ingredients');
      await executor.runCustom('DELETE FROM catalog_metadata');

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
    });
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
