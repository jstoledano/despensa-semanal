import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/data/local/preparation_store.dart';
import 'package:despensa_semanal/data/local/user_data_store.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/presentation/home/home_screen.dart';
import 'package:despensa_semanal/presentation/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

class DespensaSemanalApp extends StatelessWidget {
  const DespensaSemanalApp({
    super.key,
    this.loader = loadCatalog,
    this.documentaryLoader,
    this.store,
    this.preparationStore,
  });

  final Future<SeedCatalog> Function() loader;
  final Future<DocumentaryCatalog> Function()? documentaryLoader;
  final UserDataStore? store;
  final PreparationStore? preparationStore;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      title: 'Despensa Semanal',
      home: HomeScreen(
        loader: loader,
        documentaryLoader: documentaryLoader,
        store: store,
        preparationStore: preparationStore,
      ),
    );
  }
}
