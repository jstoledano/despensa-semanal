import 'package:despensa_semanal/data/catalog/bundled_catalog.dart';
import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/data/local/catalog_repository.dart';
import 'package:despensa_semanal/data/local/local_database.dart';
import 'package:drift_flutter/drift_flutter.dart';

Future<SeedCatalog> loadOfflineCatalog() async {
  final database = LocalDatabase(driftDatabase(name: 'despensa_semanal'));
  try {
    return await CatalogRepository(database).loadOrSeedBundledCatalog(
      loadBundledCatalog,
      bundledCatalogVersion: bundledCatalogVersion,
    );
  } finally {
    await database.close();
  }
}
