import 'package:despensa_semanal/data/catalog/bundled_catalog.dart';
import 'package:despensa_semanal/data/local/catalog_repository.dart';
import 'package:despensa_semanal/data/local/local_database.dart';
import 'package:despensa_semanal/data/local/preparation_repository.dart';
import 'package:despensa_semanal/data/local/user_data_repository.dart';
import 'package:despensa_semanal/presentation/despensa_semanal_app.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final database = LocalDatabase(driftDatabase(name: 'despensa_semanal'));
  runApp(
    DespensaSemanalApp(
      loader: () => CatalogRepository(database).loadOrSeedBundledCatalog(
        loadBundledCatalog,
        bundledCatalogVersion: bundledCatalogVersion,
      ),
      store: UserDataRepository(database),
      preparationStore: PreparationRepository(database),
    ),
  );
}
