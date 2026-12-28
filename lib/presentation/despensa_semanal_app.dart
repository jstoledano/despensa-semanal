import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/data/local/preparation_store.dart';
import 'package:despensa_semanal/data/local/user_data_store.dart';
import 'package:despensa_semanal/presentation/home/home_screen.dart';
import 'package:material_ui/material_ui.dart';

class DespensaSemanalApp extends StatelessWidget {
  const DespensaSemanalApp({
    super.key,
    this.loader = loadCatalog,
    this.store,
    this.preparationStore,
  });

  final Future<SeedCatalog> Function() loader;
  final UserDataStore? store;
  final PreparationStore? preparationStore;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xff22634a),
        scaffoldBackgroundColor: const Color(0xfffaf9f3),
      ),
      title: 'Despensa Semanal',
      home: HomeScreen(
        loader: loader,
        store: store,
        preparationStore: preparationStore,
      ),
    );
  }
}
