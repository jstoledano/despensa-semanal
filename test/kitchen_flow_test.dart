import 'package:despensa_semanal/data/local/preparation_store.dart';
import 'package:despensa_semanal/data/local/user_data_store.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/presentation/home/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('flujo Mi cocina: cocinar, asignar, editar fecha y consumir', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final catalog = await tester.runAsync(loadCatalog);
    final userStore = InMemoryUserDataStore();
    await tester.runAsync(() async {
      await userStore.addMovement(
        InventoryMovement(
          ingredientId: 'egg',
          kind: InventoryMovementKind.entry,
          quantity: Decimal.fromInt(2),
        ),
      );
      await userStore.addMovement(
        InventoryMovement(
          ingredientId: 'tomato',
          kind: InventoryMovementKind.entry,
          quantity: Decimal.fromInt(1),
        ),
      );
      await userStore.addMovement(
        InventoryMovement(
          ingredientId: 'oil',
          kind: InventoryMovementKind.entry,
          quantity: Decimal.fromInt(5),
        ),
      );
    });
    final preparationStore = InMemoryPreparationStore(userStore);

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          loader: () async => catalog!,
          store: userStore,
          preparationStore: preparationStore,
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Huevos a la mexicana'));
    await tap(find.textContaining('Añadir a compras'));
    await tap(find.text('Mi cocina'));

    expect(find.text('Cocinar recetas del plan'), findsOneWidget);
    await tap(find.byKey(const ValueKey('cook_mexican_eggs')));
    await tester.enterText(
      find.byKey(const ValueKey('cook_date')),
      '2026-12-28',
    );
    await tester.tap(find.text('Cocinar lote'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('batch_1')), findsOneWidget);
    expect(find.textContaining('Disponible: 1 porción'), findsOneWidget);
    expect(find.textContaining('Conservación sin verificar'), findsOneWidget);
    expect(
      find.text(
        'Añade recetas al plan desde la pestaña Recetas para cocinarlas.',
      ),
      findsOneWidget,
    );

    await tap(find.byKey(const ValueKey('assign_1')));
    await tester.enterText(
      find.byKey(const ValueKey('assign_label')),
      'Comida',
    );
    await tester.tap(find.text('Guardar asignación'));
    await tester.pumpAndSettle();

    await tap(find.text('Calendario'));
    expect(find.byKey(const ValueKey('assignment_1')), findsOneWidget);
    expect(find.textContaining('Comida'), findsOneWidget);
    expect(find.textContaining('Reservada'), findsOneWidget);

    await tap(find.byKey(const ValueKey('edit_assignment_1')));
    await tester.enterText(
      find.byKey(const ValueKey('edit_assignment_date')),
      '2027-01-02',
    );
    await tester.enterText(
      find.byKey(const ValueKey('edit_assignment_label')),
      'Cena',
    );
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();

    expect(find.text('2027-01-02'), findsOneWidget);
    expect(find.textContaining('Cena'), findsOneWidget);

    await tap(find.byKey(const ValueKey('consume_assignment_1')));
    expect(find.textContaining('Consumida'), findsOneWidget);
    expect(find.byKey(const ValueKey('consume_assignment_1')), findsNothing);

    await tap(find.text('Lotes'));
    expect(
      find.text('No hay porciones preparadas disponibles.'),
      findsOneWidget,
    );

    await tester.runAsync(() async {
      expect(await userStore.readPlan(), isEmpty);
      final balances = inventoryBalances(await userStore.readMovements());
      expect(balances['egg'], Decimal.fromInt(0));
      expect(balances['tomato'], Decimal.fromInt(0));
      expect(balances['oil'], Decimal.fromInt(0));
      final snapshot = await preparationStore.readPreparation();
      expect(snapshot.batches, hasLength(1));
      expect(snapshot.assignments.single.status, AssignmentStatus.consumed);
      expect(snapshot.assignments.single.date, DateTime.utc(2027, 1, 2));
      expect(snapshot.assignments.single.mealLabel, 'Cena');
      validatePreparationLedger(
        batches: snapshot.batches,
        movements: snapshot.movements,
        assignments: snapshot.assignments,
      );
    });
    expect(tester.takeException(), isNull);
  });
}
