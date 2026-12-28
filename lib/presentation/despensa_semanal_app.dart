import 'package:despensa_semanal/presentation/home/home_screen.dart';
import 'package:material_ui/material_ui.dart';

class DespensaSemanalApp extends StatelessWidget {
  const DespensaSemanalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xff22634a),
        scaffoldBackgroundColor: const Color(0xfffaf9f3),
      ),
      title: 'Despensa Semanal',
      home: const HomeScreen(),
    );
  }
}
