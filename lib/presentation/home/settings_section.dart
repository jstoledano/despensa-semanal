import 'package:despensa_semanal/application/user_data_providers.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/presentation/formatting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

final class SettingsSection extends ConsumerWidget {
  const SettingsSection({
    super.key,
    required this.ingredients,
    required this.snapshot,
  });

  final List<Ingredient> ingredients;
  final UserDataSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budget = snapshot.budgetMxn;
    final sorted = [...ingredients]..sort((a, b) => a.name.compareTo(b.name));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Card(
          color: Colors.white,
          elevation: 0,
          child: ListTile(
            key: const ValueKey('budget_tile'),
            title: const Text('Presupuesto de compras'),
            subtitle: Text(
              budget == null
                  ? 'Sin presupuesto configurado'
                  : moneyLabel(budget),
            ),
            trailing: TextButton(
              key: const ValueKey('edit_budget'),
              onPressed: () => _editBudget(context, ref, budget),
              child: const Text('Editar'),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Marcas y precios MXN',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        const Text(
          'Precio editable por unidad canónica (g, ml o pieza). '
          'Si falta algún precio, el total será parcial.',
        ),
        const SizedBox(height: 4),
        for (final ingredient in sorted)
          ListTile(
            key: ValueKey('price_tile_${ingredient.id}'),
            contentPadding: EdgeInsets.zero,
            title: Text(ingredient.name),
            subtitle: Text(_priceSummary(ingredient, snapshot.prices)),
            trailing: IconButton(
              key: ValueKey('edit_price_${ingredient.id}'),
              tooltip: 'Editar precio',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _editPrice(
                context,
                ref,
                ingredient,
                snapshot.prices[ingredient.id],
              ),
            ),
          ),
      ],
    );
  }

  String _priceSummary(
    Ingredient ingredient,
    Map<String, IngredientPrice> prices,
  ) {
    final price = prices[ingredient.id];
    if (price == null) {
      return 'Sin precio';
    }
    return '${price.brand} · ${moneyLabel(price.unitPriceMxn)} por '
        '${unitPriceLabel(ingredient.canonicalUnit)}';
  }

  Future<void> _editBudget(
    BuildContext context,
    WidgetRef ref,
    Decimal? budget,
  ) async {
    final result = await showDialog<({Decimal? budgetMxn})>(
      context: context,
      builder: (context) => _BudgetDialog(initial: budget),
    );
    if (result == null) {
      return;
    }
    await ref.read(userDataProvider.notifier).saveBudgetMxn(result.budgetMxn);
  }

  Future<void> _editPrice(
    BuildContext context,
    WidgetRef ref,
    Ingredient ingredient,
    IngredientPrice? current,
  ) async {
    final result = await showDialog<({IngredientPrice? price})>(
      context: context,
      builder: (context) =>
          _PriceDialog(ingredient: ingredient, current: current),
    );
    if (result == null) {
      return;
    }
    final notifier = ref.read(userDataProvider.notifier);
    if (result.price == null) {
      await notifier.deletePrice(ingredient.id);
    } else {
      await notifier.savePrice(result.price!);
    }
  }
}

final class _BudgetDialog extends StatefulWidget {
  const _BudgetDialog({required this.initial});

  final Decimal? initial;

  @override
  State<_BudgetDialog> createState() => _BudgetDialogState();
}

final class _BudgetDialogState extends State<_BudgetDialog> {
  late final _budget = TextEditingController(
    text: widget.initial?.toString() ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _budget.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _budget.text.trim();
    if (text.isEmpty) {
      Navigator.pop(context, (budgetMxn: null));
      return;
    }
    try {
      final value = Decimal.parse(text);
      if (value.isNegative) {
        setState(() => _error = 'El presupuesto no puede ser negativo.');
        return;
      }
      Navigator.pop(context, (budgetMxn: value));
    } on FormatException {
      setState(() => _error = 'Escribe un monto válido en MXN.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Presupuesto de compras'),
      content: TextField(
        key: const ValueKey('budget_field'),
        controller: _budget,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: 'Presupuesto MXN',
          helperText: 'Déjalo vacío para quitar el presupuesto.',
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Guardar presupuesto'),
        ),
      ],
    );
  }
}

final class _PriceDialog extends StatefulWidget {
  const _PriceDialog({required this.ingredient, required this.current});

  final Ingredient ingredient;
  final IngredientPrice? current;

  @override
  State<_PriceDialog> createState() => _PriceDialogState();
}

final class _PriceDialogState extends State<_PriceDialog> {
  late final _brand = TextEditingController(text: widget.current?.brand ?? '');
  late final _price = TextEditingController(
    text: widget.current?.unitPriceMxn.toString() ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _brand.dispose();
    _price.dispose();
    super.dispose();
  }

  void _save() {
    try {
      final price = IngredientPrice(
        ingredientId: widget.ingredient.id,
        brand: _brand.text.trim(),
        unitPriceMxn: Decimal.parse(_price.text.trim()),
      );
      Navigator.pop(context, (price: price));
    } on FormatException {
      setState(() => _error = 'Escribe un precio válido en MXN.');
    } on ArgumentError catch (error) {
      setState(() {
        _error = error.name == 'brand'
            ? 'Escribe la marca.'
            : 'El precio debe ser mayor que cero.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final unit = unitPriceLabel(widget.ingredient.canonicalUnit);
    return AlertDialog(
      title: Text('Precio de ${widget.ingredient.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('brand_field'),
            controller: _brand,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Marca'),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('price_field'),
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Precio MXN por $unit',
              errorText: _error,
            ),
          ),
        ],
      ),
      actions: [
        if (widget.current != null)
          TextButton(
            key: const ValueKey('remove_price'),
            onPressed: () => Navigator.pop(context, (price: null)),
            child: const Text('Quitar precio'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _save, child: const Text('Guardar precio')),
      ],
    );
  }
}
