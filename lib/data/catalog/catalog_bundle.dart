import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/domain/domain.dart';

final class BundledCatalog {
  BundledCatalog({required this.catalog, required this.documentary}) {
    if (catalog.schemaVersion != documentary.schemaVersion) {
      throw FormatException(
        'Incompatible schema versions: catalog=${catalog.schemaVersion}, '
        'documentary=${documentary.schemaVersion}',
      );
    }
    if (catalog.catalogVersion != documentary.catalogVersion) {
      throw FormatException(
        'Incompatible catalog versions: catalog=${catalog.catalogVersion}, '
        'documentary=${documentary.catalogVersion}',
      );
    }
    _validateReferences();
  }

  final SeedCatalog catalog;
  final DocumentaryCatalog documentary;

  void _validateReferences() {
    final ingredientIds = {for (final item in catalog.ingredients) item.id};
    final recipeIds = {for (final recipe in catalog.recipes) recipe.id};

    void expectIngredient(String? id, String context) {
      if (id != null && !ingredientIds.contains(id)) {
        throw FormatException('$context references unknown ingredient "$id"');
      }
    }

    void expectRecipe(String? id, String context) {
      if (id != null && !recipeIds.contains(id)) {
        throw FormatException('$context references unknown recipe "$id"');
      }
    }

    for (final entity in documentary.entities) {
      for (final appId in entity.appIds) {
        switch (entity.appKind) {
          case DocumentaryAppKind.ingredient:
            expectIngredient(appId, 'Entity "${entity.entityId}"');
          case DocumentaryAppKind.recipe:
            expectRecipe(appId, 'Entity "${entity.entityId}"');
          case null:
            break;
        }
      }
      for (final variant in entity.recipeVariants) {
        expectRecipe(
          variant.appRecipeId,
          'Variant "${variant.title}" in "${entity.entityId}"',
        );
        for (final item in variant.items) {
          expectIngredient(
            item.appIngredientId,
            'Variant "${variant.title}" in "${entity.entityId}"',
          );
        }
      }
    }
    for (final example in documentary.examples) {
      expectRecipe(example.appRecipeId, 'Example "${example.id}"');
      for (final item in example.items) {
        expectIngredient(item.appIngredientId, 'Example "${example.id}"');
      }
    }
  }
}
