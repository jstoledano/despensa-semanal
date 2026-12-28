import 'package:despensa_semanal/presentation/home/home_screen.dart';
import 'package:despensa_semanal/domain/shopping.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('suma aceite compartido sin mezclar aceite de oliva', () async {
    final c = await loadCatalog();
    final result = totals({for (final r in c.recipes) r: 2});
    expect(result['oil'].toString(), '40');
    expect(result['olive_oil'].toString(), '10');
    expect(result['corn_tortilla'].toString(), '12');
    expect(() => totals({c.recipes.first: -1}), throwsArgumentError);
  });
  testWidgets('busca, añade, escala y marca una compra', (t) async {
    final catalog = await t.runAsync(loadCatalog);
    await t.pumpWidget(
      MaterialApp(home: HomeScreen(loader: () async => catalog!)),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), 'tomate');
    await t.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.text('Huevos a la mexicana'));
    await tap(find.textContaining('Añadir a compras'));
    await tap(find.byTooltip('Aumentar raciones'));
    await tap(find.text('Compras'));
    expect(find.text('4 piezas'), findsOneWidget);
    await tap(find.text('Aceite'));
    expect(find.textContaining('1 de 3'), findsOneWidget);
  });
}
