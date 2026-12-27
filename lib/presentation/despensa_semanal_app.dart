import 'package:despensa_semanal/presentation/home/home_screen.dart';
import 'package:material_ui/material_ui.dart';

class DespensaSemanalApp extends StatelessWidget {
  const DespensaSemanalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Despensa Semanal',
      home: HomeScreen(),
    );
  }
}
