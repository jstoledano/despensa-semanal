import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:flutter/services.dart';

Future<SeedCatalog> loadCatalog() async => SeedCatalog.fromJsonStrings(
  ingredientsSource: await rootBundle.loadString(
    'assets/data/ingredients.json',
  ),
  recipesSource: await rootBundle.loadString('assets/data/recipes.json'),
);
