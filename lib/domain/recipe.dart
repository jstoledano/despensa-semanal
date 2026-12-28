import 'canonical_unit.dart';
import 'decimal.dart';
import 'ingredient.dart';
import 'quantity.dart';
import 'validation.dart';

final class RecipeIngredient {
  RecipeIngredient({required this.ingredientId, required this.quantity}) {
    validateStableId(ingredientId, field: 'ingredient_id');
  }

  factory RecipeIngredient.fromJson(Map<String, Object?> json) {
    try {
      return RecipeIngredient(
        ingredientId: readString(json, 'ingredient_id'),
        quantity: Quantity(
          amount: Decimal.fromJson(json['quantity']),
          unit: CanonicalUnit.fromCode(readString(json, 'unit')),
        ),
      );
    } on ArgumentError catch (error) {
      throw FormatException('Invalid recipe ingredient: ${error.message}');
    }
  }

  final String ingredientId;
  final Quantity quantity;

  Map<String, Object?> toJson() => {
    'ingredient_id': ingredientId,
    'quantity': quantity.amount.toJson(),
    'unit': quantity.unit.code,
  };

  @override
  bool operator ==(Object other) =>
      other is RecipeIngredient &&
      other.ingredientId == ingredientId &&
      other.quantity == quantity;

  @override
  int get hashCode => Object.hash(ingredientId, quantity);
}

final class Recipe {
  Recipe({
    required this.id,
    required this.name,
    required this.instructions,
    required this.baseServings,
    required Iterable<RecipeIngredient> ingredients,
    required this.source,
    this.yieldQuantity,
    this.yieldUnit,
    this.activeMinutes,
    this.totalMinutes,
    this.difficulty,
    List<String> techniques = const [],
    List<String> equipment = const [],
    List<String> tags = const [],
    this.storageSuggestion,
  }) : ingredients = List.unmodifiable(ingredients),
       techniques = validateStringList(techniques, field: 'techniques'),
       equipment = validateStringList(equipment, field: 'equipment'),
       tags = validateStringList(tags, field: 'tags') {
    validateStableId(id);
    validateNonEmptyText(name, field: 'name');
    validateNonEmptyText(instructions, field: 'instructions');
    validateNonEmptyText(source, field: 'source');

    if (baseServings <= 0) {
      throw ArgumentError.value(
        baseServings,
        'base_servings',
        'must be positive',
      );
    }
    if (this.ingredients.isEmpty) {
      throw ArgumentError.value(
        this.ingredients,
        'ingredients',
        'must contain at least one ingredient',
      );
    }
    final seenIngredientIds = <String>{};
    for (final ingredient in this.ingredients) {
      if (!seenIngredientIds.add(ingredient.ingredientId)) {
        throw ArgumentError.value(
          ingredient.ingredientId,
          'ingredients',
          'must not reference the same ingredient twice',
        );
      }
    }

    final yieldAmount = yieldQuantity;
    final yieldUnitValue = yieldUnit;
    if ((yieldAmount == null) != (yieldUnitValue == null)) {
      throw ArgumentError(
        'yield_quantity and yield_unit must be provided together',
      );
    }
    if (yieldAmount != null && !yieldAmount.isPositive) {
      throw ArgumentError.value(
        yieldAmount.toString(),
        'yield_quantity',
        'must be positive',
      );
    }

    final active = activeMinutes;
    final total = totalMinutes;
    if (active != null && active < 0) {
      throw ArgumentError.value(
        active,
        'active_minutes',
        'must not be negative',
      );
    }
    if (total != null && total < 0) {
      throw ArgumentError.value(total, 'total_minutes', 'must not be negative');
    }
    if (active != null && total != null && total < active) {
      throw ArgumentError(
        'total_minutes must be greater than or equal to active_minutes',
      );
    }

    final difficultyValue = difficulty;
    if (difficultyValue != null) {
      validateNonEmptyText(difficultyValue, field: 'difficulty');
    }
    final storageValue = storageSuggestion;
    if (storageValue != null) {
      validateNonEmptyText(storageValue, field: 'storage_suggestion');
    }
  }

  factory Recipe.fromJson(Map<String, Object?> json) {
    try {
      final rawIngredients = json['ingredients'];
      if (rawIngredients is! List) {
        throw const FormatException('Field "ingredients" must be a list');
      }
      final parsedIngredients = rawIngredients.map((entry) {
        if (entry is! Map) {
          throw const FormatException('Each ingredient must be an object');
        }
        return RecipeIngredient.fromJson(Map<String, Object?>.from(entry));
      }).toList();

      final rawYieldQuantity = json['yield_quantity'];
      final rawYieldUnit = json['yield_unit'];
      return Recipe(
        id: readString(json, 'id'),
        name: readString(json, 'name'),
        instructions: readString(json, 'instructions'),
        baseServings: readRequiredInt(json, 'base_servings'),
        ingredients: parsedIngredients,
        source: readString(json, 'source'),
        yieldQuantity: rawYieldQuantity == null
            ? null
            : Decimal.fromJson(rawYieldQuantity),
        yieldUnit: rawYieldUnit == null
            ? null
            : CanonicalUnit.fromCode(readString(json, 'yield_unit')),
        activeMinutes: readOptionalInt(json, 'active_minutes'),
        totalMinutes: readOptionalInt(json, 'total_minutes'),
        difficulty: readOptionalString(json, 'difficulty'),
        techniques: readStringList(json, 'techniques'),
        equipment: readStringList(json, 'equipment'),
        tags: readStringList(json, 'tags'),
        storageSuggestion: readOptionalString(json, 'storage_suggestion'),
      );
    } on ArgumentError catch (error) {
      throw FormatException('Invalid recipe: ${error.message}');
    }
  }

  final String id;
  final String name;
  final String instructions;
  final int baseServings;
  final List<RecipeIngredient> ingredients;
  final String source;
  final Decimal? yieldQuantity;
  final CanonicalUnit? yieldUnit;
  final int? activeMinutes;
  final int? totalMinutes;
  final String? difficulty;
  final List<String> techniques;
  final List<String> equipment;
  final List<String> tags;
  final String? storageSuggestion;

  void validateIngredientReferences(Iterable<Ingredient> ingredients) {
    final byId = <String, Ingredient>{};
    for (final ingredient in ingredients) {
      if (byId.containsKey(ingredient.id)) {
        throw ArgumentError.value(
          ingredient.id,
          'ingredients',
          'duplicate ingredient definition',
        );
      }
      byId[ingredient.id] = ingredient;
    }

    for (final recipeIngredient in this.ingredients) {
      final ingredient = byId[recipeIngredient.ingredientId];
      if (ingredient == null) {
        throw ArgumentError(
          'Unknown ingredient reference: ${recipeIngredient.ingredientId}',
        );
      }
      if (ingredient.canonicalUnit != recipeIngredient.quantity.unit) {
        throw ArgumentError(
          'Unit ${recipeIngredient.quantity.unit.code} for '
          '${recipeIngredient.ingredientId} does not match canonical unit '
          '${ingredient.canonicalUnit.code}',
        );
      }
    }
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'instructions': instructions,
    'base_servings': baseServings,
    if (yieldQuantity != null) 'yield_quantity': yieldQuantity!.toJson(),
    if (yieldUnit != null) 'yield_unit': yieldUnit!.code,
    'ingredients': [for (final ingredient in ingredients) ingredient.toJson()],
    'source': source,
    if (activeMinutes != null) 'active_minutes': activeMinutes,
    if (totalMinutes != null) 'total_minutes': totalMinutes,
    if (difficulty != null) 'difficulty': difficulty,
    if (techniques.isNotEmpty) 'techniques': techniques,
    if (equipment.isNotEmpty) 'equipment': equipment,
    if (tags.isNotEmpty) 'tags': tags,
    if (storageSuggestion != null) 'storage_suggestion': storageSuggestion,
  };

  @override
  bool operator ==(Object other) =>
      other is Recipe &&
      other.id == id &&
      other.name == name &&
      other.instructions == instructions &&
      other.baseServings == baseServings &&
      listsEqual(other.ingredients, ingredients) &&
      other.source == source &&
      other.yieldQuantity == yieldQuantity &&
      other.yieldUnit == yieldUnit &&
      other.activeMinutes == activeMinutes &&
      other.totalMinutes == totalMinutes &&
      other.difficulty == difficulty &&
      listsEqual(other.techniques, techniques) &&
      listsEqual(other.equipment, equipment) &&
      listsEqual(other.tags, tags) &&
      other.storageSuggestion == storageSuggestion;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    instructions,
    baseServings,
    Object.hashAll(ingredients),
    source,
    yieldQuantity,
    yieldUnit,
    activeMinutes,
    totalMinutes,
    difficulty,
    Object.hashAll(techniques),
    Object.hashAll(equipment),
    Object.hashAll(tags),
    storageSuggestion,
  );
}
