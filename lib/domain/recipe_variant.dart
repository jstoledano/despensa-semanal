import 'ingredient.dart';
import 'quantity.dart';
import 'recipe.dart';
import 'validation.dart';

final class RecipeReplacement {
  RecipeReplacement({
    required this.sourceIngredientId,
    required this.targetIngredientId,
    required this.quantity,
  }) {
    validateStableId(sourceIngredientId, field: 'source_ingredient_id');
    validateStableId(targetIngredientId, field: 'target_ingredient_id');
    if (sourceIngredientId == targetIngredientId) {
      throw ArgumentError(
        'source_ingredient_id and target_ingredient_id must differ',
      );
    }
  }

  final String sourceIngredientId;
  final String targetIngredientId;
  final Quantity quantity;

  @override
  bool operator ==(Object other) =>
      other is RecipeReplacement &&
      other.sourceIngredientId == sourceIngredientId &&
      other.targetIngredientId == targetIngredientId &&
      other.quantity == quantity;

  @override
  int get hashCode =>
      Object.hash(sourceIngredientId, targetIngredientId, quantity);

  @override
  String toString() =>
      'RecipeReplacement($sourceIngredientId -> $targetIngredientId, $quantity)';
}

final class RecipeVariant {
  RecipeVariant({
    required this.id,
    required this.baseRecipeId,
    required this.name,
    required Iterable<RecipeReplacement> replacements,
  }) : replacements = List.unmodifiable(replacements) {
    validateStableId(id);
    validateStableId(baseRecipeId, field: 'base_recipe_id');
    validateNonEmptyText(name, field: 'name');
    if (this.replacements.isEmpty) {
      throw ArgumentError.value(
        this.replacements,
        'replacements',
        'must contain at least one replacement',
      );
    }
    final seenSources = <String>{};
    for (final replacement in this.replacements) {
      if (!seenSources.add(replacement.sourceIngredientId)) {
        throw ArgumentError.value(
          replacement.sourceIngredientId,
          'replacements',
          'must not replace the same source ingredient twice',
        );
      }
    }
  }

  final String id;
  final String baseRecipeId;
  final String name;
  final List<RecipeReplacement> replacements;

  void validate({
    required Recipe baseRecipe,
    required Iterable<Ingredient> ingredients,
  }) {
    if (baseRecipe.id != baseRecipeId) {
      throw ArgumentError.value(
        baseRecipe.id,
        'base_recipe_id',
        'must match the base recipe id $baseRecipeId',
      );
    }
    final ingredientsById = <String, Ingredient>{
      for (final ingredient in ingredients) ingredient.id: ingredient,
    };
    final recipeIngredientIds = {
      for (final item in baseRecipe.ingredients) item.ingredientId,
    };
    for (final replacement in replacements) {
      if (!recipeIngredientIds.contains(replacement.sourceIngredientId)) {
        throw ArgumentError.value(
          replacement.sourceIngredientId,
          'source_ingredient_id',
          'is not part of recipe ${baseRecipe.id}',
        );
      }
      final target = ingredientsById[replacement.targetIngredientId];
      if (target == null) {
        throw ArgumentError.value(
          replacement.targetIngredientId,
          'target_ingredient_id',
          'is not a known ingredient',
        );
      }
      if (target.canonicalUnit != replacement.quantity.unit) {
        throw ArgumentError.value(
          replacement.quantity.unit.code,
          'unit',
          'must match the explicit canonical unit '
              '${target.canonicalUnit.code} of ${target.id}',
        );
      }
    }
  }

  Recipe applyTo({
    required Recipe baseRecipe,
    required Iterable<Ingredient> ingredients,
  }) {
    final catalog = List<Ingredient>.of(ingredients);
    validate(baseRecipe: baseRecipe, ingredients: catalog);
    final replacementsBySource = {
      for (final replacement in replacements)
        replacement.sourceIngredientId: replacement,
    };
    final effectiveIngredients = [
      for (final item in baseRecipe.ingredients)
        if (replacementsBySource[item.ingredientId] case final replacement?)
          RecipeIngredient(
            ingredientId: replacement.targetIngredientId,
            quantity: replacement.quantity,
          )
        else
          item,
    ];
    final effectiveRecipe = Recipe(
      id: id,
      name: name,
      instructions: baseRecipe.instructions,
      baseServings: baseRecipe.baseServings,
      ingredients: effectiveIngredients,
      source: baseRecipe.source,
      yieldQuantity: baseRecipe.yieldQuantity,
      yieldUnit: baseRecipe.yieldUnit,
      activeMinutes: baseRecipe.activeMinutes,
      totalMinutes: baseRecipe.totalMinutes,
      difficulty: baseRecipe.difficulty,
      techniques: baseRecipe.techniques,
      equipment: baseRecipe.equipment,
      tags: baseRecipe.tags,
      storageSuggestion: baseRecipe.storageSuggestion,
    );
    effectiveRecipe.validateIngredientReferences(catalog);
    return effectiveRecipe;
  }

  @override
  bool operator ==(Object other) =>
      other is RecipeVariant &&
      other.id == id &&
      other.baseRecipeId == baseRecipeId &&
      other.name == name &&
      listsEqual(other.replacements, replacements);

  @override
  int get hashCode =>
      Object.hash(id, baseRecipeId, name, Object.hashAll(replacements));
}
