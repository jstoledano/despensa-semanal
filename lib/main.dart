import 'package:despensa_semanal/data/local/offline_catalog.dart';
import 'package:despensa_semanal/presentation/despensa_semanal_app.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const DespensaSemanalApp(loader: loadOfflineCatalog));
}
