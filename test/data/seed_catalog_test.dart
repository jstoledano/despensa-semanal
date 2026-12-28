import 'dart:convert';
import 'dart:io';

import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, Object?> ingredientJson({
    String id = 'chicken_breast',
    String name = 'Pechuga de pollo',
    String category = 'protein',
    String unit = 'g',
  }) => {'id': id, 'name': name, 'category': category, 'canonical_unit': unit};

  Map<String, Object?> recipeJson({
    String id = 'simple_chicken',
    List<Map<String, Object?>>? ingredients,
    String source = 'internal:test',
  }) => {
    'id': id,
    'name': 'Pollo sencillo',
    'instructions': 'Cocinar la pechuga.',
    'base_servings': 1,
    'ingredients':
        ingredients ??
        [
          {'ingredient_id': 'chicken_breast', 'quantity': '60', 'unit': 'g'},
        ],
    'source': source,
  };

  Map<String, Object?> ingredientsDocument(
    List<Map<String, Object?>> ingredients, {
    int schemaVersion = 1,
    int catalogVersion = 1,
  }) => {
    'schema_version': schemaVersion,
    'catalog_version': catalogVersion,
    'ingredients': ingredients,
  };

  Map<String, Object?> recipesDocument(
    List<Map<String, Object?>> recipes, {
    int schemaVersion = 1,
    int catalogVersion = 1,
  }) => {
    'schema_version': schemaVersion,
    'catalog_version': catalogVersion,
    'recipes': recipes,
  };

  SeedCatalog parse({
    List<Map<String, Object?>>? ingredients,
    List<Map<String, Object?>>? recipes,
    int ingredientsSchema = 1,
    int ingredientsCatalog = 1,
    int recipesSchema = 1,
    int recipesCatalog = 1,
  }) {
    return SeedCatalog.fromJsonStrings(
      ingredientsSource: jsonEncode(
        ingredientsDocument(
          ingredients ?? [ingredientJson()],
          schemaVersion: ingredientsSchema,
          catalogVersion: ingredientsCatalog,
        ),
      ),
      recipesSource: jsonEncode(
        recipesDocument(
          recipes ?? [recipeJson()],
          schemaVersion: recipesSchema,
          catalogVersion: recipesCatalog,
        ),
      ),
    );
  }

  group('SeedCatalog', () {
    test('valida el catálogo semilla incluido en assets/data', () {
      final catalog = SeedCatalog.fromJsonStrings(
        ingredientsSource: File('assets/data/ingredients.json')
            .readAsStringSync(),
        recipesSource: File('assets/data/recipes.json').readAsStringSync(),
      );

      expect(catalog.schemaVersion, 1);
      expect(catalog.catalogVersion, 2);
      expect(catalog.ingredients, hasLength(136));
      expect(catalog.recipes, hasLength(36));
      expect(
        catalog.ingredients.map((item) => item.id).toSet(),
        hasLength(136),
      );
      expect(catalog.recipes.map((item) => item.id).toSet(), hasLength(36));

      final mexicanEggs = catalog.recipes.firstWhere(
        (recipe) => recipe.id == 'mexican_eggs',
      );
      final oil = mexicanEggs.ingredients.firstWhere(
        (item) => item.ingredientId == 'oil',
      );
      expect(oil.quantity.amount, Decimal.fromInt(5));
      expect(oil.quantity.unit, CanonicalUnit.milliliter);
    });

    test('conserva cantidades auditadas y trazabilidad ante el PDF', () {
      final catalog = SeedCatalog.fromJsonStrings(
        ingredientsSource: File('assets/data/ingredients.json')
            .readAsStringSync(),
        recipesSource: File('assets/data/recipes.json').readAsStringSync(),
      );

      const expectedIngredients = {
        'mexican_eggs': {'egg': '2 piece', 'tomato': '1 piece', 'oil': '5 ml'},
        'tuna_salad': {
          'tuna': '30 g',
          'lettuce': '720 ml',
          'olive_oil': '5 ml',
        },
        'zucchini_blossom_quesadillas': {
          'zucchini_blossom': '240 ml',
          'panela_cheese': '80 g',
          'corn_tortilla': '2 piece',
          'oil': '5 ml',
        },
        'chicken_with_purslane': {
          'chicken': '60 g',
          'purslane': '240 ml',
          'red_rice': '60 ml',
          'oil': '5 ml',
          'corn_tortilla': '2 piece',
        },
        'mushroom_omelette': {
          'egg_whites': '4 piece',
          'mushrooms': '120 ml',
          'corn_tortilla': '2 piece',
          'oil': '5 ml',
        },
      };
      const expectedSources = {
        'mexican_eggs': 'printed_page_12:pdf_page_13:md_lines_374-376',
        'tuna_salad': 'printed_page_13:pdf_page_14:md_lines_406-408',
        'zucchini_blossom_quesadillas':
            'printed_page_16:pdf_page_17:md_lines_485-490',
        'chicken_with_purslane': 'printed_page_18:pdf_page_19:md_lines_594-603',
        'mushroom_omelette': 'printed_page_25:pdf_page_26:md_lines_890-895',
      };

      for (final recipeId in expectedSources.keys) {
        final recipe = catalog.recipes.firstWhere(
          (item) => item.id == recipeId,
          orElse: () => throw StateError('Falta receta aprobada: $recipeId'),
        );
        final expected = expectedIngredients[recipeId];
        expect(expected, isNotNull, reason: 'Receta inesperada: $recipeId');
        final actual = {
          for (final ingredient in recipe.ingredients)
            ingredient.ingredientId:
                '${ingredient.quantity.amount} ${ingredient.quantity.unit.code}',
        };
        expect(actual, expected, reason: recipeId);
        expect(recipe.baseServings, 1, reason: recipeId);
        expect(
          recipe.source,
          contains(expectedSources[recipeId]!),
          reason: recipeId,
        );
      }
    });

    test('carga y valida documentos JSON compatibles', () {
      final catalog = parse();

      expect(catalog.schemaVersion, 1);
      expect(catalog.catalogVersion, 1);
      expect(catalog.ingredients.single.id, 'chicken_breast');
      expect(catalog.recipes.single.id, 'simple_chicken');
    });

    test('rechaza ingredientes duplicados', () {
      expect(
        () => parse(ingredients: [ingredientJson(), ingredientJson()]),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('Duplicate ingredient id'),
          ),
        ),
      );
    });

    test('rechaza recetas duplicadas', () {
      expect(
        () => parse(recipes: [recipeJson(), recipeJson()]),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('Duplicate recipe id'),
          ),
        ),
      );
    });

    test('rechaza referencias a ingredientes inexistentes', () {
      final recipe = recipeJson(
        ingredients: [
          {
            'ingredient_id': 'missing_ingredient',
            'quantity': '60',
            'unit': 'g',
          },
        ],
      );

      expect(
        () => parse(recipes: [recipe]),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('Unknown ingredient reference'),
          ),
        ),
      );
    });

    test('rechaza unidades incorrectas en la receta', () {
      final recipe = recipeJson(
        ingredients: [
          {'ingredient_id': 'chicken_breast', 'quantity': '60', 'unit': 'ml'},
        ],
      );

      expect(
        () => parse(recipes: [recipe]),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('does not match canonical unit'),
          ),
        ),
      );
    });

    test('rechaza cantidades no positivas o inválidas', () {
      final zeroQuantity = recipeJson(
        ingredients: [
          {'ingredient_id': 'chicken_breast', 'quantity': '0', 'unit': 'g'},
        ],
      );
      final malformedQuantity = recipeJson(
        ingredients: [
          {'ingredient_id': 'chicken_breast', 'quantity': 'abc', 'unit': 'g'},
        ],
      );

      expect(() => parse(recipes: [zeroQuantity]), throwsFormatException);
      expect(() => parse(recipes: [malformedQuantity]), throwsFormatException);
    });

    test('rechaza versiones de esquema incompatibles', () {
      expect(
        () => parse(ingredientsSchema: 2),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('unsupported schema_version'),
          ),
        ),
      );
      expect(() => parse(recipesSchema: 2), throwsFormatException);
      expect(() => parse(ingredientsSchema: 0), throwsFormatException);
      expect(() => parse(ingredientsCatalog: 0), throwsFormatException);
    });

    test('rechaza versiones de catálogo distintas entre archivos', () {
      expect(
        () => parse(ingredientsCatalog: 1, recipesCatalog: 2),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('Incompatible catalog versions'),
          ),
        ),
      );
    });

    test('rechaza JSON malformado o estructura inválida', () {
      expect(
        () => IngredientCatalog.fromJsonString('{invalid'),
        throwsFormatException,
      );
      expect(
        () => IngredientCatalog.fromJsonString('[]'),
        throwsFormatException,
      );
      expect(
        () => IngredientCatalog.fromJson(const {
          'schema_version': 1,
          'catalog_version': 1,
        }),
        throwsFormatException,
      );
      expect(
        () => RecipeCatalog.fromJson(const {
          'schema_version': 1,
          'catalog_version': 1,
          'recipes': ['not-an-object'],
        }),
        throwsFormatException,
      );
      expect(
        () => RecipeCatalog.fromJson(const {
          'schema_version': '1',
          'catalog_version': 1,
          'recipes': [],
        }),
        throwsFormatException,
      );
    });
  });
}
