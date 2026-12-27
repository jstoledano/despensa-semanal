import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const DespensaSemanalApp());
}

class DespensaSemanalApp extends StatelessWidget {
  const DespensaSemanalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Despensa Semanal',
      home: Scaffold(
        body: Center(child: Text('Despensa Semanal')),
      ),
    );
  }
}
