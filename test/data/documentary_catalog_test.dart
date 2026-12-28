import 'dart:convert';
import 'dart:io';

import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

List<Map<String, Object?>> _readObjectList(
  Map<String, Object?> document,
  String key,
) => (document[key]! as List<Object?>)
    .cast<Map<String, Object?>>()
    .map((item) => item)
    .toList();

void main() {
  late String ingredientsSource;
  late String recipesSource;
  late String documentarySource;
  late SeedCatalog catalog;
  late Map<String, Object?> documentary;
  late Map<String, Map<String, Object?>> entities;
  late Set<String> ingredientIds;
  late Set<String> recipeIds;

  setUpAll(() {
    ingredientsSource = File('assets/data/ingredients.json').readAsStringSync();
    recipesSource = File('assets/data/recipes.json').readAsStringSync();
    documentarySource = File('assets/data/documentary.json').readAsStringSync();
    catalog = SeedCatalog.fromJsonStrings(
      ingredientsSource: ingredientsSource,
      recipesSource: recipesSource,
    );
    documentary = jsonDecode(documentarySource) as Map<String, Object?>;
    entities = {
      for (final entity in _readObjectList(documentary, 'entities'))
        entity['entity_id']! as String: entity,
    };
    ingredientIds = {for (final item in catalog.ingredients) item.id};
    recipeIds = {for (final recipe in catalog.recipes) recipe.id};
  });

  test('índice documental referencia todas las entidades y enlaces de app', () {
    expect(documentary['schema_version'], 1);
    expect(documentary['catalog_version'], 2);
    expect(documentary['source_inventory_schema'], 'cartera-inventory-1');
    expect(documentary['entity_count'], 306);
    expect(entities, hasLength(306));
    expect(_readObjectList(documentary, 'entities'), hasLength(306));
    expect(catalog.ingredients, hasLength(136));
    expect(catalog.recipes, hasLength(36));

    final kinds = <String, int>{};
    final reviewStatuses = <String, int>{};
    for (final entry in entities.values) {
      final entityId = entry['entity_id']! as String;
      final kind = entry['kind']! as String;
      kinds[kind] = (kinds[kind] ?? 0) + 1;
      final reviewStatus = entry['review_status']! as String;
      reviewStatuses[reviewStatus] = (reviewStatuses[reviewStatus] ?? 0) + 1;

      expect(entry['name'], isA<String>(), reason: entityId);
      expect(entry['source_labels'], isA<List<Object?>>(), reason: entityId);
      expect(entry['app_ids'], isA<List<Object?>>(), reason: entityId);
      expect(entry['pending'], isA<List<Object?>>(), reason: entityId);
      expect(entry['pages_physical'], isA<List<Object?>>(), reason: entityId);
      expect(entry['pages_printed'], isA<List<Object?>>(), reason: entityId);
      expect(entry['pages_physical'], isNotEmpty, reason: entityId);
      expect(entry['quantities'], isA<List<Object?>>(), reason: entityId);
      final appIds = (entry['app_ids']! as List<Object?>).cast<String>();
      final pending = (entry['pending']! as List<Object?>).cast<String>();
      expect(
        appIds.isNotEmpty || pending.isNotEmpty,
        isTrue,
        reason: 'Sin enlace de app ni motivo pendiente: $entityId',
      );
      expect(
        reviewStatus,
        anyOf('approved', 'pending_review', 'documentary_only'),
        reason: entityId,
      );
      if (kind == 'ingredient' || kind == 'preparation' || kind == 'beverage') {
        expect(
          entry['quantities'],
          isNotEmpty,
          reason: 'Cantidades originales ausentes: $entityId',
        );
      }
      if (kind == 'dish') {
        expect(
          entry['recipe_variants'],
          isA<List<Object?>>().having((value) => value, 'variants', isNotEmpty),
          reason: 'Variantes documentales ausentes: $entityId',
        );
      }

      for (final appId in appIds) {
        expect(
          ingredientIds.contains(appId) || recipeIds.contains(appId),
          isTrue,
          reason: 'Enlace de app inexistente en $entityId: $appId',
        );
      }
      if (entry['app_kind'] == 'ingredient') {
        expect(appIds.every(ingredientIds.contains), isTrue, reason: entityId);
      } else if (entry['app_kind'] == 'recipe') {
        expect(appIds.every(recipeIds.contains), isTrue, reason: entityId);
      } else if (entry['app_kind'] == null) {
        expect(appIds, isEmpty, reason: entityId);
      }

      final variantList = entry['recipe_variants'];
      if (variantList is List<Object?>) {
        for (final rawVariant in variantList) {
          final variant = rawVariant! as Map<String, Object?>;
          final status = variant['status']! as String;
          final variantPending = (variant['pending']! as List<Object?>)
              .cast<String>();
          final appRecipeId = variant['app_recipe_id'];
          final items = (variant['items']! as List<Object?>)
              .cast<Map<String, Object?>>();
          expect(status, anyOf('approved', 'operational', 'pending'));
          expect(items, isNotEmpty);
          if (status == 'pending') {
            expect(variantPending, isNotEmpty, reason: entityId);
            expect(appRecipeId, isNull, reason: entityId);
          } else {
            expect(recipeIds.contains(appRecipeId), isTrue, reason: entityId);
          }
          for (final item in items) {
            expect(item['entity_id'], isA<String>());
            expect(item['label'], isA<String>());
            expect(item['kind'], isA<String>());
            expect(item['page_physical'], isA<int>());
            final appIngredient = item['app_ingredient_id'];
            if (appIngredient != null) {
              expect(
                ingredientIds.contains(appIngredient),
                isTrue,
                reason: 'Ingrediente de app inexistente: $appIngredient',
              );
            }
          }
        }
      }

      for (final ambiguityId
          in (entry['ambiguity_ids']! as List<Object?>).cast<String>()) {
        expect(
          (documentary['ambiguities']! as List<Object?>)
              .cast<Map<String, Object?>>()
              .any((ambiguity) => ambiguity['id'] == ambiguityId),
          isTrue,
          reason: 'Ambigüedad inexistente en $entityId: $ambiguityId',
        );
      }
    }

    expect(kinds, {
      'ingredient': 185,
      'preparation': 21,
      'beverage': 12,
      'dish': 88,
    });
    expect(reviewStatuses, {
      'pending_review': 150,
      'documentary_only': 138,
      'approved': 18,
    });
    expect(documentary['app_counts'], {
      'ingredients_total': 136,
      'ingredients_approved_original': 14,
      'ingredients_new': 122,
      'recipes_total': 36,
      'recipes_approved_original': 5,
      'recipes_new': 31,
    });
    expect(documentary['menu_block_summary'], {
      'menus_total': 28,
      'blocks_total': 213,
      'blocks_by_type': {'component_group': 111, 'dish': 101, 'preparation': 1},
      'unique_recipe_variants_total': 102,
      'variants_by_status': {'approved': 5, 'operational': 31, 'pending': 66},
    });
  });

  test(
    'motivos concretos, fracciones y unidades incompatibles preservados',
    () {
      expect(documentarySource, isNot(contains('0.333333')));
      expect(documentarySource, isNot(contains('0.666667')));
      expect(recipesSource, isNot(contains('0.333333')));
      expect(recipesSource, isNot(contains('0.666667')));
      expect(documentarySource, contains('1/3 pieza'));
      expect(documentarySource, contains('non_representable_fraction'));
      expect(documentarySource, contains('incompatible_unit'));
      expect(documentarySource, contains('to_taste'));

      final aguacate = entities['ing:aguacate']!;
      expect(aguacate['app_ids'], ['ing_aguacate']);
      final aguacateQuantities = (aguacate['quantities']! as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(
        aguacateQuantities.any(
          (item) =>
              item['kind'] == 'exact' &&
              item['amount_fraction'] == '1/3' &&
              item['unit'] == 'pieza',
        ),
        isTrue,
      );
      expect(
        (aguacate['pending']! as List<Object?>).join(' '),
        contains('non_representable_fraction'),
      );
      final aguacateIngredient = catalog.ingredients.firstWhere(
        (item) => item.id == 'ing_aguacate',
      );
      expect(aguacateIngredient.canonicalUnit, CanonicalUnit.piece);

      final sandwich = entities['dish:sandwich_de_queso']!;
      expect(sandwich['app_ids'], isEmpty);
      expect(sandwich['review_status'], 'documentary_only');
      final sandwichPending = (sandwich['pending']! as List<Object?>).join(' ');
      expect(sandwichPending, contains('incompatible_unit'));
      expect(sandwichPending, contains('non_representable_fraction'));
      expect(
        (sandwich['recipe_variants']! as List<Object?>)
            .cast<Map<String, Object?>>(),
        hasLength(3),
      );

      final tortillaIngredient = catalog.ingredients.firstWhere(
        (item) => item.id == 'ing_aguacate',
      );
      expect(tortillaIngredient.category, isNotEmpty);

      final ajo = entities['ing:ajo']!;
      expect(ajo['app_ids'], isEmpty);
      expect(ajo['component_occurrence_refs'], isNotEmpty);
      expect(
        (ajo['quantities']! as List<Object?>)
            .cast<Map<String, Object?>>()
            .every((quantity) => quantity['shared_component'] == true),
        isTrue,
      );
      expect(
        (ajo['pending']! as List<Object?>).join(' '),
        contains('componente'),
      );

      final te = entities['bev:te_sin_azucar']!;
      expect(te['ambiguity_ids'], contains('amb-te-sin-azucar-no-quantity'));
      expect(
        (te['quantities']! as List<Object?>).cast<Map<String, Object?>>().any(
          (quantity) => quantity['kind'] == 'missing',
        ),
        isTrue,
      );

      final alambre = entities['dish:alambre_de_res']!;
      expect(alambre['app_kind'], 'recipe');
      expect(alambre['app_ids'], ['dish_alambre_de_res']);
      expect(recipeIds, contains('dish_alambre_de_res'));
      expect(
        entities['dish:huevo_a_la_mexicana']!['app_ids'],
        containsAll(['mexican_eggs', 'dish_huevo_a_la_mexicana']),
      );
      final chayoteTitles =
          (entities['dish:chayote_con_queso']!['recipe_variants']!
                  as List<Object?>)
              .cast<Map<String, Object?>>()
              .map((variant) => variant['source_title'])
              .toSet();
      expect(chayoteTitles, {
        'Chayote con queso',
        'Chayotes al horno con queso',
      });
      final huevoChayote =
          entities['dish:omelette_de_espinacas']!['recipe_variants']!
              as List<Object?>;
      expect(huevoChayote, hasLength(2));
    },
  );

  test('ejemplos y ambigüedades documentales se conservan', () {
    final examples = _readObjectList(documentary, 'examples');
    expect(examples, hasLength(8));
    expect(examples.map((example) => example['id']), [
      'example-p13-desayuno',
      'example-p13-desayuno-rest',
      'example-p13-colacion',
      'example-p14-comida',
      'example-p14-comida-rest',
      'example-p14-colacion',
      'example-p14-cena',
      'example-p14-cena-rest',
    ]);
    expect(
      examples.where((example) => example['app_recipe_id'] != null).length,
      3,
    );
    for (final example in examples) {
      final items = (example['items']! as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(items, isNotEmpty);
      for (final item in items) {
        expect(item['entity_id'], isA<String>());
        expect(item['label'], isA<String>());
        expect(item['kind'], anyOf('exact', 'to_taste', 'missing'));
        expect(item['occurrence_id'], isA<String>());
      }
    }
    expect(_readObjectList(documentary, 'ambiguities'), hasLength(25));
    final bistec = examples.firstWhere(
      (example) => example['id'] == 'example-p14-comida',
    );
    expect(bistec['dish_entity_id'], 'dish:bistec_en_salsa_verde');
    expect(bistec['app_recipe_id'], 'dish_bistec_en_salsa_verde');
  });
}
