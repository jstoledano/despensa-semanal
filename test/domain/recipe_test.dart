import 'dart:convert';

import 'package:despensa_semanal/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  RecipeIngredient chicken({int grams = 60}) => RecipeIngredient(
    ingredientId: 'chicken_breast',
    quantity: Quantity(
      amount: Decimal.fromInt(grams),
      unit: CanonicalUnit.gram,
    ),
  );

  Map<String, Object?> minimalRecipeJson() => {
    'id': 'simple_chicken',
    'name': 'Pollo sencillo',
    'instructions': 'Cocinar la pechuga hasta que esté cocida.',
    'base_servings': 2,
    'ingredients': [
      {'ingredient_id': 'chicken_breast', 'quantity': '120', 'unit': 'g'},
    ],
    'source': 'internal:sample',
  };

  Recipe minimalRecipe() => Recipe(
    id: 'simple_chicken',
    name: 'Pollo sencillo',
    instructions: 'Cocinar la pechuga hasta que esté cocida.',
    baseServings: 2,
    ingredients: [chicken(grams: 120)],
    source: 'internal:sample',
  );

  group('Quantity', () {
    test('exige cantidad positiva', () {
      expect(
        () => Quantity(amount: Decimal.fromInt(0), unit: CanonicalUnit.gram),
        throwsArgumentError,
      );
      expect(
        () => Quantity(amount: Decimal.parse('-1'), unit: CanonicalUnit.gram),
        throwsArgumentError,
      );
    });

    test('serializa y deserializa JSON', () {
      final quantity = Quantity(
        amount: Decimal.parse('2.5'),
        unit: CanonicalUnit.milliliter,
      );

      expect(Quantity.fromJson(quantity.toJson()), quantity);
      expect(quantity.toJson(), {'amount': '2.5', 'unit': 'ml'});
    });
  });

  group('RecipeIngredient', () {
    test('valida identificador y cantidad positiva', () {
      final ingredient = chicken();
      expect(ingredient.ingredientId, 'chicken_breast');
      expect(ingredient.quantity.amount, Decimal.fromInt(60));

      expect(
        () => RecipeIngredient(
          ingredientId: 'Chicken',
          quantity: Quantity(
            amount: Decimal.fromInt(60),
            unit: CanonicalUnit.gram,
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => RecipeIngredient(
          ingredientId: 'chicken_breast',
          quantity: Quantity(
            amount: Decimal.fromInt(0),
            unit: CanonicalUnit.gram,
          ),
        ),
        throwsArgumentError,
      );
    });

    test('serializa y deserializa JSON', () {
      final ingredient = chicken();

      expect(ingredient.toJson(), {
        'ingredient_id': 'chicken_breast',
        'quantity': '60',
        'unit': 'g',
      });
      expect(RecipeIngredient.fromJson(ingredient.toJson()), ingredient);
      expect(
        RecipeIngredient.fromJson(const {
          'ingredient_id': 'chicken_breast',
          'quantity': 60,
          'unit': 'g',
        }),
        ingredient,
      );
    });

    test('rechaza JSON inválido', () {
      expect(
        () => RecipeIngredient.fromJson(const {
          'ingredient_id': 'chicken_breast',
          'quantity': 60,
        }),
        throwsFormatException,
      );
      expect(
        () => RecipeIngredient.fromJson(const {
          'ingredient_id': 'chicken_breast',
          'quantity': -5,
          'unit': 'g',
        }),
        throwsFormatException,
      );
      expect(
        () => RecipeIngredient.fromJson(const {
          'ingredient_id': 'chicken_breast',
          'quantity': 60,
          'unit': 'kg',
        }),
        throwsFormatException,
      );
    });
  });

  group('Recipe', () {
    test('construye receta mínima y conserva datos de referencia', () {
      final recipe = minimalRecipe();

      expect(recipe.id, 'simple_chicken');
      expect(recipe.baseServings, 2);
      expect(recipe.ingredients, hasLength(1));
      expect(recipe.yieldQuantity, isNull);
      expect(recipe.yieldUnit, isNull);
      expect(recipe.activeMinutes, isNull);
      expect(recipe.techniques, isEmpty);
      expect(() => recipe.ingredients.clear(), throwsUnsupportedError);
    });

    test('serializa y deserializa JSON completo con ida y vuelta', () {
      final recipe = Recipe(
        id: 'chicken_with_rice',
        name: 'Pollo con arroz',
        instructions: 'Cocer el arroz y cocinar el pollo por separado.',
        baseServings: 4,
        yieldQuantity: Decimal.parse('1500'),
        yieldUnit: CanonicalUnit.gram,
        ingredients: [
          chicken(grams: 240),
          RecipeIngredient(
            ingredientId: 'rice',
            quantity: Quantity(
              amount: Decimal.fromInt(300),
              unit: CanonicalUnit.gram,
            ),
          ),
        ],
        source: 'internal:recipe_001',
        activeMinutes: 15,
        totalMinutes: 45,
        difficulty: 'easy',
        techniques: const ['boiled', 'pan_cooked'],
        equipment: const ['pot', 'pan'],
        tags: const ['main_dish'],
        storageSuggestion: 'Refrigerar en recipiente cerrado.',
      );

      final encoded = jsonEncode(recipe.toJson());
      final decoded = jsonDecode(encoded);
      final roundTrip = Recipe.fromJson(
        Map<String, Object?>.from(decoded as Map),
      );

      expect(roundTrip, recipe);
      expect(roundTrip.yieldQuantity, Decimal.fromInt(1500));
      expect(roundTrip.techniques, ['boiled', 'pan_cooked']);
    });

    test('omite opcionales ausentes en JSON mínimo', () {
      final recipe = minimalRecipe();

      expect(recipe.toJson(), minimalRecipeJson());
      expect(Recipe.fromJson(minimalRecipeJson()), recipe);
    });

    test('rechaza campos obligatorios y combinaciones inválidas', () {
      expect(
        () => Recipe(
          id: 'Invalid-Id',
          name: 'Receta',
          instructions: 'Instrucciones',
          baseServings: 1,
          ingredients: [chicken()],
          source: 'internal:test',
        ),
        throwsArgumentError,
      );
      expect(
        () => Recipe(
          id: 'valid_id',
          name: ' ',
          instructions: 'Instrucciones',
          baseServings: 1,
          ingredients: [chicken()],
          source: 'internal:test',
        ),
        throwsArgumentError,
      );
      expect(
        () => Recipe(
          id: 'valid_id',
          name: 'Receta',
          instructions: '',
          baseServings: 1,
          ingredients: [chicken()],
          source: 'internal:test',
        ),
        throwsArgumentError,
      );
      expect(
        () => Recipe(
          id: 'valid_id',
          name: 'Receta',
          instructions: 'Instrucciones',
          baseServings: 0,
          ingredients: [chicken()],
          source: 'internal:test',
        ),
        throwsArgumentError,
      );
      expect(
        () => Recipe(
          id: 'valid_id',
          name: 'Receta',
          instructions: 'Instrucciones',
          baseServings: 1,
          ingredients: const [],
          source: 'internal:test',
        ),
        throwsArgumentError,
      );
      expect(
        () => Recipe(
          id: 'valid_id',
          name: 'Receta',
          instructions: 'Instrucciones',
          baseServings: 1,
          ingredients: [chicken(), chicken()],
          source: 'internal:test',
        ),
        throwsArgumentError,
      );
      expect(
        () => Recipe(
          id: 'valid_id',
          name: 'Receta',
          instructions: 'Instrucciones',
          baseServings: 1,
          ingredients: [chicken()],
          source: '',
        ),
        throwsArgumentError,
      );
      expect(
        () => Recipe(
          id: 'valid_id',
          name: 'Receta',
          instructions: 'Instrucciones',
          baseServings: 1,
          ingredients: [chicken()],
          source: 'internal:test',
          yieldQuantity: Decimal.fromInt(500),
        ),
        throwsArgumentError,
      );
      expect(
        () => Recipe(
          id: 'valid_id',
          name: 'Receta',
          instructions: 'Instrucciones',
          baseServings: 1,
          ingredients: [chicken()],
          source: 'internal:test',
          yieldUnit: CanonicalUnit.gram,
        ),
        throwsArgumentError,
      );
      expect(
        () => Recipe(
          id: 'valid_id',
          name: 'Receta',
          instructions: 'Instrucciones',
          baseServings: 1,
          ingredients: [chicken()],
          source: 'internal:test',
          yieldQuantity: Decimal.fromInt(0),
          yieldUnit: CanonicalUnit.gram,
        ),
        throwsArgumentError,
      );
      expect(
        () => Recipe(
          id: 'valid_id',
          name: 'Receta',
          instructions: 'Instrucciones',
          baseServings: 1,
          ingredients: [chicken()],
          source: 'internal:test',
          activeMinutes: -1,
        ),
        throwsArgumentError,
      );
      expect(
        () => Recipe(
          id: 'valid_id',
          name: 'Receta',
          instructions: 'Instrucciones',
          baseServings: 1,
          ingredients: [chicken()],
          source: 'internal:test',
          activeMinutes: 60,
          totalMinutes: 30,
        ),
        throwsArgumentError,
      );
      expect(
        () => Recipe(
          id: 'valid_id',
          name: 'Receta',
          instructions: 'Instrucciones',
          baseServings: 1,
          ingredients: [chicken()],
          source: 'internal:test',
          techniques: const [''],
        ),
        throwsArgumentError,
      );
    });

    test('rechaza JSON malformado', () {
      final missingIngredients = Map<String, Object?>.from(minimalRecipeJson())
        ..remove('ingredients');
      expect(() => Recipe.fromJson(missingIngredients), throwsFormatException);

      final invalidIngredients = Map<String, Object?>.from(minimalRecipeJson())
        ..['ingredients'] = ['chicken'];
      expect(() => Recipe.fromJson(invalidIngredients), throwsFormatException);

      final invalidServings = Map<String, Object?>.from(minimalRecipeJson())
        ..['base_servings'] = 2.5;
      expect(() => Recipe.fromJson(invalidServings), throwsFormatException);

      final mismatchedYield = Map<String, Object?>.from(minimalRecipeJson())
        ..['yield_quantity'] = 500;
      expect(() => Recipe.fromJson(mismatchedYield), throwsFormatException);

      final unknownUnit = Map<String, Object?>.from(minimalRecipeJson())
        ..['yield_quantity'] = 500
        ..['yield_unit'] = 'kg';
      expect(() => Recipe.fromJson(unknownUnit), throwsFormatException);
    });

    test('valida referencias a ingredientes y unidades canónicas', () {
      final recipe = minimalRecipe();
      final ingredient = Ingredient(
        id: 'chicken_breast',
        name: 'Pechuga de pollo',
        category: 'protein',
        canonicalUnit: CanonicalUnit.gram,
      );

      expect(
        () => recipe.validateIngredientReferences([ingredient]),
        returnsNormally,
      );
      expect(
        () => recipe.validateIngredientReferences(const []),
        throwsArgumentError,
      );
      expect(
        () => recipe.validateIngredientReferences([
          Ingredient(
            id: 'chicken_breast',
            name: 'Pechuga de pollo',
            category: 'protein',
            canonicalUnit: CanonicalUnit.milliliter,
          ),
        ]),
        throwsArgumentError,
      );
      expect(
        () => recipe.validateIngredientReferences([ingredient, ingredient]),
        throwsArgumentError,
      );
    });
  });
}
