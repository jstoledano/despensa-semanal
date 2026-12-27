import 'package:despensa_semanal/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('muestra el nombre de la aplicación', (tester) async {
    await tester.pumpWidget(const DespensaSemanalApp());

    expect(find.text('Despensa Semanal'), findsOneWidget);
  });
}
