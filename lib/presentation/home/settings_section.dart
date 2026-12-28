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
          'Presentaciones, marcas y precios MXN',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        const Text(
          'Elige venta exacta por unidad canónica o paquete cerrado con '
          'cantidad y precio MXN explícitos. No se inventan formatos ni '
          'precios; si falta algún precio, el total será parcial.',
        ),
        const SizedBox(height: 4),
        for (final ingredient in sorted)
          ListTile(
            key: ValueKey('price_tile_${ingredient.id}'),
            contentPadding: EdgeInsets.zero,
            title: Text(ingredient.name),
            subtitle: Text(
              _priceSummary(
                ingredient,
                snapshot.prices,
                snapshot.presentations,
              ),
            ),
            trailing: IconButton(
              key: ValueKey('edit_price_${ingredient.id}'),
              tooltip: 'Editar presentación y precio',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _editPrice(
                context,
                ref,
                ingredient,
                snapshot.prices[ingredient.id],
                snapshot.presentations[ingredient.id],
              ),
            ),
          ),
      ],
    );
  }

  String _priceSummary(
    Ingredient ingredient,
    Map<String, IngredientPrice> prices,
    Map<String, PurchasePresentation> presentations,
  ) {
    final presentation = presentations[ingredient.id];
    if (presentation != null && presentation.isPackage) {
      final packageLabel = unitAmountLabel(
        presentation.packageAmount!,
        ingredient.canonicalUnit,
      );
      final packagePrice = presentation.packagePriceMxn;
      if (packagePrice == null) {
        return 'Paquete de $packageLabel · Sin precio';
      }
      return 'Paquete de $packageLabel · ${moneyLabel(packagePrice)} '
          'por paquete';
    }
    final exactPrefix = presentation == null ? '' : 'Venta exacta · ';
    final price = prices[ingredient.id];
    if (price == null) {
      return '${exactPrefix}Sin precio';
    }
    return '$exactPrefix${price.brand} · ${moneyLabel(price.unitPriceMxn)} '
        'por ${unitPriceLabel(ingredient.canonicalUnit)}';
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
    PurchasePresentation? currentPresentation,
  ) async {
    final result =
        await showDialog<
          ({
            PurchasePresentation presentation,
            IngredientPrice? price,
            bool deletePrice,
          })
        >(
          context: context,
          builder: (context) => _PriceDialog(
            ingredient: ingredient,
            current: current,
            presentation: currentPresentation,
          ),
        );
    if (result == null) {
      return;
    }
    final notifier = ref.read(userDataProvider.notifier);
    await notifier.savePurchasePresentation(result.presentation);
    if (result.deletePrice) {
      await notifier.deletePrice(ingredient.id);
    } else if (result.price != null) {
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
  const _PriceDialog({
    required this.ingredient,
    required this.current,
    this.presentation,
  });

  final Ingredient ingredient;
  final IngredientPrice? current;
  final PurchasePresentation? presentation;

  @override
  State<_PriceDialog> createState() => _PriceDialogState();
}

final class _PriceDialogState extends State<_PriceDialog> {
  late final _brand = TextEditingController(text: widget.current?.brand ?? '');
  late final _price = TextEditingController(
    text: widget.current?.unitPriceMxn.toString() ?? '',
  );
  late final _packageAmount = TextEditingController(
    text: widget.presentation?.packageAmount?.toString() ?? '',
  );
  late final _packagePrice = TextEditingController(
    text: widget.presentation?.packagePriceMxn?.toString() ?? '',
  );
  late PurchaseSaleMode _mode;
  String? _error;

  @override
  void initState() {
    super.initState();
    _mode = widget.presentation?.mode ?? PurchaseSaleMode.exact;
  }

  @override
  void dispose() {
    _brand.dispose();
    _price.dispose();
    _packageAmount.dispose();
    _packagePrice.dispose();
    super.dispose();
  }

  void _save() {
    try {
      if (_mode == PurchaseSaleMode.exact) {
        final presentation = PurchasePresentation(
          ingredientId: widget.ingredient.id,
          mode: PurchaseSaleMode.exact,
        );
        final brand = _brand.text.trim();
        final priceText = _price.text.trim();
        if (brand.isEmpty && priceText.isEmpty) {
          Navigator.pop(context, (
            presentation: presentation,
            price: null,
            deletePrice: widget.current != null,
          ));
          return;
        }
        if (brand.isEmpty) {
          setState(() => _error = 'Escribe la marca.');
          return;
        }
        if (priceText.isEmpty) {
          setState(() => _error = 'Escribe un precio válido en MXN.');
          return;
        }
        final price = IngredientPrice(
          ingredientId: widget.ingredient.id,
          brand: brand,
          unitPriceMxn: Decimal.parse(priceText),
        );
        Navigator.pop(context, (
          presentation: presentation,
          price: price,
          deletePrice: false,
        ));
        return;
      }
      final amount = Decimal.parse(_packageAmount.text.trim());
      if (!amount.isPositive) {
        setState(() => _error = 'La cantidad del paquete debe ser mayor a 0.');
        return;
      }
      Decimal? packagePrice;
      final priceText = _packagePrice.text.trim();
      if (priceText.isNotEmpty) {
        packagePrice = Decimal.parse(priceText);
        if (!packagePrice.isPositive) {
          setState(() => _error = 'El precio del paquete debe ser mayor a 0.');
          return;
        }
      }
      final presentation = PurchasePresentation(
        ingredientId: widget.ingredient.id,
        mode: PurchaseSaleMode.package,
        packageAmount: amount,
        packagePriceMxn: packagePrice,
      );
      Navigator.pop(context, (
        presentation: presentation,
        price: null,
        deletePrice: false,
      ));
    } on FormatException {
      setState(() {
        _error = _mode == PurchaseSaleMode.exact
            ? 'Escribe un precio válido en MXN.'
            : 'Escribe cantidad y precio válidos.';
      });
    } on ArgumentError catch (error) {
      setState(() {
        _error = switch (error.name) {
          'brand' => 'Escribe la marca.',
          'package_amount' => 'La cantidad del paquete debe ser mayor a 0.',
          _ => 'Los precios deben ser mayores que cero.',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final unit = unitPriceLabel(widget.ingredient.canonicalUnit);
    return AlertDialog(
      scrollable: true,
      title: Text('Presentación de ${widget.ingredient.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<PurchaseSaleMode>(
            key: const ValueKey('sale_mode_selector'),
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: const [
              ButtonSegment(
                value: PurchaseSaleMode.exact,
                label: Text('Venta exacta'),
              ),
              ButtonSegment(
                value: PurchaseSaleMode.package,
                label: Text('Paquete cerrado'),
              ),
            ],
            selected: {_mode},
            onSelectionChanged: (selection) {
              setState(() {
                _mode = selection.first;
                _error = null;
              });
            },
          ),
          const SizedBox(height: 12),
          if (_mode == PurchaseSaleMode.exact) ...[
            TextField(
              key: const ValueKey('brand_field'),
              controller: _brand,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Marca'),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('price_field'),
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Precio MXN por $unit',
                helperText:
                    'Dato introducido por ti. Déjalo vacío con la marca para '
                    'quitar el precio.',
              ),
            ),
          ] else ...[
            TextField(
              key: const ValueKey('package_amount_field'),
              controller: _packageAmount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Cantidad canónica por paquete ($unit)',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('package_price_field'),
              controller: _packagePrice,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Precio MXN por paquete',
                helperText:
                    'Opcional: sin precio el total será parcial. El excedente '
                    'entra al inventario al registrar la compra.',
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _save, child: const Text('Guardar')),
      ],
    );
  }
}
