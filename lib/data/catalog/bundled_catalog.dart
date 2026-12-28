import 'package:despensa_semanal/data/catalog/catalog_bundle.dart';
import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:flutter/services.dart';

const int bundledCatalogVersion = 2;

Future<SeedCatalog> loadCatalog() async => SeedCatalog.fromJsonStrings(
  ingredientsSource: await rootBundle.loadString(
    'assets/data/ingredients.json',
  ),
  recipesSource: await rootBundle.loadString('assets/data/recipes.json'),
);

Future<BundledCatalog> loadBundledCatalog() async {
  final sources = await Future.wait([
    rootBundle.loadString('assets/data/ingredients.json'),
    rootBundle.loadString('assets/data/recipes.json'),
    rootBundle.loadString('assets/data/documentary.json'),
  ]);
  return BundledCatalog(
    catalog: SeedCatalog.fromJsonStrings(
      ingredientsSource: sources[0],
      recipesSource: sources[1],
    ),
    documentary: DocumentaryCatalog.fromJsonString(sources[2]),
  );
}
