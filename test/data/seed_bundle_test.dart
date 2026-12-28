import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Flutter incluye los dos archivos del catálogo semilla', () async {
    final catalog = SeedCatalog.fromJsonStrings(
      ingredientsSource: await rootBundle.loadString(
        'assets/data/ingredients.json',
      ),
      recipesSource: await rootBundle.loadString('assets/data/recipes.json'),
    );

    expect(catalog.ingredients, hasLength(14));
    expect(catalog.recipes, hasLength(5));
  });
}
