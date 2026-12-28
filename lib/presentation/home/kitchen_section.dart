import 'package:despensa_semanal/application/user_data_providers.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/presentation/formatting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

final class KitchenSection extends ConsumerWidget {
  const KitchenSection({
    super.key,
    required this.ingredients,
    required this.snapshot,
  });

  final Map<String, Ingredient> ingredients;
  final UserDataSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sorted = [...ingredients.values]
      ..sort((a, b) => a.name.compareTo(b.name));
    final balances = inventoryBalances(snapshot.movements);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Inventario de ingredientes',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        const Text(
          'Registra entradas, ajustes y mermas; los saldos nunca son negativos.',
        ),
        const SizedBox(height: 8),
        for (final ingredient in sorted)
          ListTile(
            key: ValueKey('inventory_${ingredient.id}'),
            contentPadding: EdgeInsets.zero,
            title: Text(ingredient.name),
            subtitle: Text(
              unitAmountLabel(
                balances[ingredient.id] ?? Decimal.fromInt(0),
                ingredient.canonicalUnit,
              ),
            ),
            trailing: TextButton(
              key: ValueKey('movement_${ingredient.id}'),
              onPressed: () => _addMovement(context, ref, ingredient),
              child: const Text('Movimiento'),
            ),
          ),
        const Divider(),
        const Text(
          'Movimientos recientes',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        if (snapshot.movements.isEmpty)
          const Text('Aún no hay movimientos.')
        else
          for (final movement in snapshot.movements.reversed)
            Padding(
              key: ValueKey('movement_row_${movement.id}'),
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(_movementLabel(movement)),
            ),
      ],
    );
  }

  String _movementLabel(InventoryMovement movement) {
    final ingredient = ingredients[movement.ingredientId];
    final name = ingredient?.name ?? movement.ingredientId;
    final delta = movement.delta;
    final absolute = delta.isNegative ? -delta : delta;
    final sign = delta.isNegative ? '-' : '+';
    final amount = ingredient == null
        ? '$sign$absolute'
        : '$sign${unitAmountLabel(absolute, ingredient.canonicalUnit)}';
    return '$name · ${movement.kind.label} · $amount';
  }

  Future<void> _addMovement(
    BuildContext context,
    WidgetRef ref,
    Ingredient ingredient,
  ) async {
    final movement = await showDialog<InventoryMovement>(
      context: context,
      builder: (context) => _MovementDialog(ingredient: ingredient),
    );
    if (movement == null) {
      return;
    }
    try {
      await ref.read(userDataProvider.notifier).addMovement(movement);
    } on Object catch (error) {
      if (!context.mounted) {
        return;
      }
      final message = error is StateError
          ? 'Saldo insuficiente para registrar ${movement.kind.label.toLowerCase()}.'
          : 'No se pudo registrar el movimiento: $error';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

final class _MovementDialog extends StatefulWidget {
  const _MovementDialog({required this.ingredient});

  final Ingredient ingredient;

  @override
  State<_MovementDialog> createState() => _MovementDialogState();
}

final class _MovementDialogState extends State<_MovementDialog> {
  final _quantity = TextEditingController();
  InventoryMovementKind _kind = InventoryMovementKind.entry;
  String? _error;

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      final quantity = Decimal.parse(_quantity.text.trim());
      final movement = InventoryMovement(
        ingredientId: widget.ingredient.id,
        kind: _kind,
        quantity: quantity,
      );
      Navigator.pop(context, movement);
    } on FormatException {
      setState(() => _error = 'Escribe una cantidad válida.');
    } on ArgumentError {
      setState(
        () => _error = 'Cantidad no válida para ${_kind.label.toLowerCase()}.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.ingredient.canonicalUnit;
    final unitText = unit == CanonicalUnit.piece ? 'piezas' : unit.code;
    return AlertDialog(
      title: Text('Movimiento de ${widget.ingredient.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SegmentedButton<InventoryMovementKind>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: InventoryMovementKind.entry,
                label: Text('Entrada'),
              ),
              ButtonSegment(
                value: InventoryMovementKind.adjustment,
                label: Text('Ajuste'),
              ),
              ButtonSegment(
                value: InventoryMovementKind.waste,
                label: Text('Merma'),
              ),
            ],
            selected: {_kind},
            onSelectionChanged: (selection) {
              setState(() {
                _kind = selection.single;
                _error = null;
              });
            },
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('movement_quantity'),
            controller: _quantity,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            decoration: InputDecoration(
              labelText: 'Cantidad en $unitText',
              errorText: _error,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Guardar movimiento'),
        ),
      ],
    );
  }
}
