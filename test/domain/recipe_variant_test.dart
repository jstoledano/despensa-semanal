import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/domain/shopping.dart';
import 'package:flutter_test/flutter_test.dart';

List<Ingredient> _catalog() => [
  Ingredient(
    id: 'chicken',
    name: 'Pollo',
    category: 'poultry',
    canonicalUnit: CanonicalUnit.gram,
  ),
  Ingredient(
    id: 'egg',
    name: 'Huevo',
    category: 'egg',
    canonicalUnit: CanonicalUnit.piece,
  ),
  Ingredient(
    id: 'egg_whites',
    name: 'Claras de huevo',
    category: 'egg',
    canonicalUnit: CanonicalUnit.piece,
  ),
  Ingredient(
    id: 'lettuce',
    name: 'Lechuga',
    category: 'vegetable',
    canonicalUnit: CanonicalUnit.milliliter,
  ),
];

Recipe _baseRecipe() => Recipe(
  id: 'test_recipe',
  name: 'Receta base',
  instructions: 'Cocer a fuego medio.',
  baseServings: 2,
  ingredients: [
    RecipeIngredient(
      ingredientId: 'chicken',
      quantity: Quantity(amount: Decimal.fromInt(60), unit: CanonicalUnit.gram),
    ),
    RecipeIngredient(
      ingredientId: 'egg',
      quantity: Quantity(amount: Decimal.fromInt(2), unit: CanonicalUnit.piece),
    ),
  ],
  source: 'internal:test',
  activeMinutes: 5,
  totalMinutes: 20,
  techniques: ['fried'],
  equipment: ['pan'],
  tags: ['lunch'],
  storageSuggestion: 'Refrigerar hasta 2 días.',
);

RecipeVariant _variant(Iterable<RecipeReplacement> replacements) =>
    RecipeVariant(
      id: 'variant_test_recipe_1',
      baseRecipeId: 'test_recipe',
      name: 'Receta base con claras',
      replacements: replacements,
    );

void main() {
  test(
    'aplica reemplazos explícitos con nombre propio y preserva original',
    () {
      final base = _baseRecipe();
      final catalog = _catalog();
      final variant = _variant([
        RecipeReplacement(
          sourceIngredientId: 'chicken',
          targetIngredientId: 'egg_whites',
          quantity: Quantity(
            amount: Decimal.fromInt(3),
            unit: CanonicalUnit.piece,
          ),
        ),
        RecipeReplacement(
          sourceIngredientId: 'egg',
          targetIngredientId: 'chicken',
          quantity: Quantity(
            amount: Decimal.fromInt(50),
            unit: CanonicalUnit.gram,
          ),
        ),
      ]);

      final effective = variant.applyTo(baseRecipe: base, ingredients: catalog);

      expect(effective.id, variant.id);
      expect(effective.name, 'Receta base con claras');
      expect(effective.baseServings, 2);
      expect(effective.instructions, base.instructions);
      expect(effective.activeMinutes, 5);
      expect(effective.totalMinutes, 20);
      expect(effective.techniques, ['fried']);
      expect(effective.equipment, ['pan']);
      expect(effective.tags, ['lunch']);
      expect(effective.storageSuggestion, 'Refrigerar hasta 2 días.');
      expect(effective.ingredients, [
        RecipeIngredient(
          ingredientId: 'egg_whites',
          quantity: Quantity(
            amount: Decimal.fromInt(3),
            unit: CanonicalUnit.piece,
          ),
        ),
        RecipeIngredient(
          ingredientId: 'chicken',
          quantity: Quantity(
            amount: Decimal.fromInt(50),
            unit: CanonicalUnit.gram,
          ),
        ),
      ]);
      expect(base.ingredients.map((item) => item.ingredientId), [
        'chicken',
        'egg',
      ]);
      expect(base.ingredients.first.quantity.amount, Decimal.fromInt(60));
    },
  );

  test('escala por repeticiones usando solo los insumos sustituidos', () {
    final base = _baseRecipe();
    final catalog = _catalog();
    final variant = _variant([
      RecipeReplacement(
        sourceIngredientId: 'chicken',
        targetIngredientId: 'egg_whites',
        quantity: Quantity(
          amount: Decimal.fromInt(3),
          unit: CanonicalUnit.piece,
        ),
      ),
    ]);
    final effective = variant.applyTo(baseRecipe: base, ingredients: catalog);

    expect(totals({effective: 2}), {
      'egg_whites': Decimal.fromInt(6),
      'egg': Decimal.fromInt(4),
    });
    expect(totals({base: 2}), {
      'chicken': Decimal.fromInt(120),
      'egg': Decimal.fromInt(4),
    });
  });

  test('rechaza unidades distintas a la unidad canónica del destino', () {
    final variant = _variant([
      RecipeReplacement(
        sourceIngredientId: 'chicken',
        targetIngredientId: 'egg_whites',
        quantity: Quantity(
          amount: Decimal.fromInt(60),
          unit: CanonicalUnit.gram,
        ),
      ),
    ]);

    expect(
      () => variant.applyTo(baseRecipe: _baseRecipe(), ingredients: _catalog()),
      throwsArgumentError,
    );
  });

  test('rechaza origen inexistente, destino desconocido y duplicados', () {
    expect(
      () => _variant([
        RecipeReplacement(
          sourceIngredientId: 'lettuce',
          targetIngredientId: 'egg_whites',
          quantity: Quantity(
            amount: Decimal.fromInt(1),
            unit: CanonicalUnit.piece,
          ),
        ),
      ]).applyTo(baseRecipe: _baseRecipe(), ingredients: _catalog()),
      throwsArgumentError,
    );
    expect(
      () => _variant([
        RecipeReplacement(
          sourceIngredientId: 'chicken',
          targetIngredientId: 'unknown',
          quantity: Quantity(
            amount: Decimal.fromInt(1),
            unit: CanonicalUnit.gram,
          ),
        ),
      ]).applyTo(baseRecipe: _baseRecipe(), ingredients: _catalog()),
      throwsArgumentError,
    );
    expect(
      () => _variant([
        RecipeReplacement(
          sourceIngredientId: 'chicken',
          targetIngredientId: 'egg_whites',
          quantity: Quantity(
            amount: Decimal.fromInt(1),
            unit: CanonicalUnit.piece,
          ),
        ),
        RecipeReplacement(
          sourceIngredientId: 'chicken',
          targetIngredientId: 'lettuce',
          quantity: Quantity(
            amount: Decimal.fromInt(1),
            unit: CanonicalUnit.milliliter,
          ),
        ),
      ]),
      throwsArgumentError,
    );
    expect(
      () => _variant([
        RecipeReplacement(
          sourceIngredientId: 'chicken',
          targetIngredientId: 'egg',
          quantity: Quantity(
            amount: Decimal.fromInt(1),
            unit: CanonicalUnit.piece,
          ),
        ),
      ]).applyTo(baseRecipe: _baseRecipe(), ingredients: _catalog()),
      throwsArgumentError,
    );
    expect(
      () => RecipeReplacement(
        sourceIngredientId: 'chicken',
        targetIngredientId: 'chicken',
        quantity: Quantity(
          amount: Decimal.fromInt(1),
          unit: CanonicalUnit.gram,
        ),
      ),
      throwsArgumentError,
    );
  });
}
