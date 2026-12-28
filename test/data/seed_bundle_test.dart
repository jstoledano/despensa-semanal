import 'dart:convert';

import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Flutter incluye los archivos del catálogo semilla v2', () async {
    final catalog = SeedCatalog.fromJsonStrings(
      ingredientsSource: await rootBundle.loadString(
        'assets/data/ingredients.json',
      ),
      recipesSource: await rootBundle.loadString('assets/data/recipes.json'),
    );

    expect(catalog.schemaVersion, 1);
    expect(catalog.catalogVersion, 2);
    expect(catalog.ingredients, hasLength(136));
    expect(catalog.recipes, hasLength(36));

    final documentary = jsonDecode(
      await rootBundle.loadString('assets/data/documentary.json'),
    ) as Map<String, Object?>;
    expect(documentary['schema_version'], 1);
    expect(documentary['catalog_version'], 2);
    expect(documentary['entity_count'], 306);
  });
}
