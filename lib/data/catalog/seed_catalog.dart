import 'dart:convert';

import 'package:despensa_semanal/domain/domain.dart';

const int supportedSeedCatalogSchemaVersion = 1;

final class IngredientCatalog {
  IngredientCatalog({
    required this.schemaVersion,
    required this.catalogVersion,
    required Iterable<Ingredient> ingredients,
  }) : ingredients = List.unmodifiable(ingredients) {
    _validateVersion(
      schemaVersion: schemaVersion,
      catalogVersion: catalogVersion,
      catalogName: 'ingredients',
    );
    _validateUniqueIds(
      this.ingredients.map((ingredient) => ingredient.id),
      entityName: 'ingredient',
    );
  }

  factory IngredientCatalog.fromJsonString(String source) {
    return IngredientCatalog.fromJson(_decodeJsonObject(source, 'ingredients'));
  }

  factory IngredientCatalog.fromJson(Object? json) {
    final document = _expectJsonObject(json, 'ingredients');
    try {
      return IngredientCatalog(
        schemaVersion: _readSchemaVersion(document, 'ingredients'),
        catalogVersion: _readCatalogVersion(document, 'ingredients'),
        ingredients: _readObjectList(
          document,
          'ingredients',
        ).map(Ingredient.fromJson),
      );
    } on ArgumentError catch (error) {
      throw FormatException('Invalid ingredients catalog: ${error.message}');
    }
  }

  final int schemaVersion;
  final int catalogVersion;
  final List<Ingredient> ingredients;
}

final class RecipeCatalog {
  RecipeCatalog({
    required this.schemaVersion,
    required this.catalogVersion,
    required Iterable<Recipe> recipes,
  }) : recipes = List.unmodifiable(recipes) {
    _validateVersion(
      schemaVersion: schemaVersion,
      catalogVersion: catalogVersion,
      catalogName: 'recipes',
    );
    _validateUniqueIds(
      recipes.map((recipe) => recipe.id),
      entityName: 'recipe',
    );
  }

  factory RecipeCatalog.fromJsonString(String source) {
    return RecipeCatalog.fromJson(_decodeJsonObject(source, 'recipes'));
  }

  factory RecipeCatalog.fromJson(Object? json) {
    final document = _expectJsonObject(json, 'recipes');
    try {
      return RecipeCatalog(
        schemaVersion: _readSchemaVersion(document, 'recipes'),
        catalogVersion: _readCatalogVersion(document, 'recipes'),
        recipes: _readObjectList(document, 'recipes').map(Recipe.fromJson),
      );
    } on ArgumentError catch (error) {
      throw FormatException('Invalid recipes catalog: ${error.message}');
    }
  }

  final int schemaVersion;
  final int catalogVersion;
  final List<Recipe> recipes;
}

final class SeedCatalog {
  SeedCatalog({
    required IngredientCatalog ingredientCatalog,
    required RecipeCatalog recipeCatalog,
  }) : schemaVersion = ingredientCatalog.schemaVersion,
       catalogVersion = ingredientCatalog.catalogVersion,
       ingredients = ingredientCatalog.ingredients,
       recipes = recipeCatalog.recipes {
    if (recipeCatalog.schemaVersion != schemaVersion) {
      throw FormatException(
        'Incompatible schema versions: ingredients=$schemaVersion, '
        'recipes=${recipeCatalog.schemaVersion}',
      );
    }
    if (recipeCatalog.catalogVersion != catalogVersion) {
      throw FormatException(
        'Incompatible catalog versions: ingredients=$catalogVersion, '
        'recipes=${recipeCatalog.catalogVersion}',
      );
    }
    for (final recipe in recipes) {
      try {
        recipe.validateIngredientReferences(ingredients);
      } on ArgumentError catch (error) {
        throw FormatException(
          'Invalid recipe "${recipe.id}": ${error.message}',
        );
      }
    }
  }

  factory SeedCatalog.fromJsonStrings({
    required String ingredientsSource,
    required String recipesSource,
  }) {
    return SeedCatalog(
      ingredientCatalog: IngredientCatalog.fromJsonString(ingredientsSource),
      recipeCatalog: RecipeCatalog.fromJsonString(recipesSource),
    );
  }

  factory SeedCatalog.fromJson({
    required Object? ingredientsDocument,
    required Object? recipesDocument,
  }) {
    return SeedCatalog(
      ingredientCatalog: IngredientCatalog.fromJson(ingredientsDocument),
      recipeCatalog: RecipeCatalog.fromJson(recipesDocument),
    );
  }

  final int schemaVersion;
  final int catalogVersion;
  final List<Ingredient> ingredients;
  final List<Recipe> recipes;
}

Map<String, Object?> _decodeJsonObject(String source, String catalogName) {
  try {
    return _expectJsonObject(jsonDecode(source), catalogName);
  } on FormatException catch (error) {
    throw FormatException('Invalid $catalogName JSON: ${error.message}');
  }
}

Map<String, Object?> _expectJsonObject(Object? json, String catalogName) {
  if (json is! Map) {
    throw FormatException('$catalogName catalog must be a JSON object');
  }
  return Map<String, Object?>.from(json);
}

List<Map<String, Object?>> _readObjectList(
  Map<String, Object?> json,
  String key,
) {
  final value = json[key];
  if (value is! List) {
    throw FormatException('Field "$key" must be a list');
  }
  final result = <Map<String, Object?>>[];
  for (final entry in value) {
    if (entry is! Map) {
      throw FormatException('Entries in "$key" must be objects');
    }
    result.add(Map<String, Object?>.from(entry));
  }
  return result;
}

int _readSchemaVersion(Map<String, Object?> json, String catalogName) {
  final value = json['schema_version'];
  if (value is! int) {
    throw FormatException('$catalogName: schema_version must be an integer');
  }
  if (value != supportedSeedCatalogSchemaVersion) {
    throw FormatException(
      '$catalogName: unsupported schema_version $value '
      '(expected $supportedSeedCatalogSchemaVersion)',
    );
  }
  return value;
}

int _readCatalogVersion(Map<String, Object?> json, String catalogName) {
  final value = json['catalog_version'];
  if (value is! int || value <= 0) {
    throw FormatException(
      '$catalogName: catalog_version must be a positive integer',
    );
  }
  return value;
}

void _validateVersion({
  required int schemaVersion,
  required int catalogVersion,
  required String catalogName,
}) {
  if (schemaVersion != supportedSeedCatalogSchemaVersion) {
    throw FormatException(
      '$catalogName: unsupported schema_version $schemaVersion '
      '(expected $supportedSeedCatalogSchemaVersion)',
    );
  }
  if (catalogVersion <= 0) {
    throw FormatException(
      '$catalogName: catalog_version must be a positive integer',
    );
  }
}

void _validateUniqueIds(Iterable<String> ids, {required String entityName}) {
  final seen = <String>{};
  for (final id in ids) {
    if (!seen.add(id)) {
      throw FormatException('Duplicate $entityName id: $id');
    }
  }
}
