import 'package:despensa_optimizer/despensa_optimizer.dart';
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
    final preferences = snapshot.preferences;
    final sorted = [...ingredients]..sort((a, b) => a.name.compareTo(b.name));
    final ingredientsById = {
      for (final ingredient in ingredients) ingredient.id: ingredient,
    };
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
          'Preferencias de planificación',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        const Text(
          'El optimizador solo propone cambios según estas prioridades y '
          'vetos; nunca modifica tu plan sin confirmación.',
        ),
        const SizedBox(height: 4),
        Card(
          color: Colors.white,
          elevation: 0,
          child: Column(
            children: [
              ListTile(
                key: const ValueKey('priority_order_tile'),
                title: const Text('Prioridades del optimizador'),
                subtitle: Text(
                  preferences.priorityOrder
                      .map(optimizationPriorityLabel)
                      .join(' → '),
                ),
                trailing: TextButton(
                  key: const ValueKey('edit_priorities'),
                  onPressed: () =>
                      _editPriorities(context, ref, preferences),
                  child: const Text('Editar'),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey('vetoed_tile'),
                title: const Text('Ingredientes vetados'),
                subtitle: Text(
                  _ingredientSetLabel(
                    preferences.vetoedIngredientIds,
                    ingredientsById,
                  ),
                ),
                trailing: TextButton(
                  key: const ValueKey('edit_vetoed'),
                  onPressed: () => _editIngredientSet(
                    context,
                    ref,
                    preferences,
                    sorted: sorted,
                    vetoed: true,
                  ),
                  child: const Text('Editar'),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey('preferred_tile'),
                title: const Text('Ingredientes preferidos'),
                subtitle: Text(
                  _ingredientSetLabel(
                    preferences.preferredIngredientIds,
                    ingredientsById,
                  ),
                ),
                trailing: TextButton(
                  key: const ValueKey('edit_preferred'),
                  onPressed: () => _editIngredientSet(
                    context,
                    ref,
                    preferences,
                    sorted: sorted,
                    vetoed: false,
                  ),
                  child: const Text('Editar'),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey('default_diners_tile'),
                title: const Text('Comensales predeterminados'),
                subtitle: Text(
                  preferences.defaultDiners == null
                      ? 'Sin definir'
                      : '${preferences.defaultDiners}',
                ),
                trailing: TextButton(
                  key: const ValueKey('edit_default_diners'),
                  onPressed: () =>
                      _editDefaultDiners(context, ref, preferences),
                  child: const Text('Editar'),
                ),
              ),
            ],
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

  String _ingredientSetLabel(
    Set<String> ids,
    Map<String, Ingredient> ingredientsById,
  ) {
    if (ids.isEmpty) {
      return 'Ninguno';
    }
    final names = [for (final id in ids) ingredientsById[id]?.name ?? id]
      ..sort();
    return names.join(', ');
  }

  Future<void> _editPriorities(
    BuildContext context,
    WidgetRef ref,
    UserPreferences preferences,
  ) async {
    final result = await showDialog<List<OptimizationPriority>>(
      context: context,
      builder: (context) =>
          _PriorityOrderDialog(initial: preferences.priorityOrder),
    );
    if (result == null) {
      return;
    }
    await ref
        .read(userDataProvider.notifier)
        .savePreferences(preferences.copyWith(priorityOrder: result));
  }

  Future<void> _editIngredientSet(
    BuildContext context,
    WidgetRef ref,
    UserPreferences preferences, {
    required List<Ingredient> sorted,
    required bool vetoed,
  }) async {
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (context) => _IngredientSetDialog(
        title: vetoed ? 'Ingredientes vetados' : 'Ingredientes preferidos',
        ingredients: sorted,
        selected: vetoed
            ? preferences.vetoedIngredientIds
            : preferences.preferredIngredientIds,
      ),
    );
    if (result == null) {
      return;
    }
    final updated = vetoed
        ? preferences.copyWith(vetoedIngredientIds: result)
        : preferences.copyWith(preferredIngredientIds: result);
    await ref.read(userDataProvider.notifier).savePreferences(updated);
  }

  Future<void> _editDefaultDiners(
    BuildContext context,
    WidgetRef ref,
    UserPreferences preferences,
  ) async {
    final result = await showDialog<({int? diners})>(
      context: context,
      builder: (context) =>
          _DefaultDinersDialog(initial: preferences.defaultDiners),
    );
    if (result == null) {
      return;
    }
    await ref.read(userDataProvider.notifier).savePreferences(
      preferences.copyWith(
        defaultDiners: result.diners,
        clearDefaultDiners: result.diners == null,
      ),
    );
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

final class _PriorityOrderDialog extends StatefulWidget {
  const _PriorityOrderDialog({required this.initial});

  final List<OptimizationPriority> initial;

  @override
  State<_PriorityOrderDialog> createState() => _PriorityOrderDialogState();
}

final class _PriorityOrderDialogState extends State<_PriorityOrderDialog> {
  late final List<OptimizationPriority> _order = [...widget.initial];

  void _move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _order.length) {
      return;
    }
    setState(() {
      final item = _order.removeAt(index);
      _order.insert(target, item);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Prioridades del optimizador'),
      content: SizedBox(
        width: double.maxFinite,
        height: 360,
        child: ListView.builder(
          itemCount: _order.length,
          itemBuilder: (context, index) {
            final priority = _order[index];
            return ListTile(
              key: ValueKey('priority_row_${priority.code}'),
              contentPadding: EdgeInsets.zero,
              title: Text(optimizationPriorityLabel(priority)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: ValueKey('priority_up_${priority.code}'),
                    tooltip: 'Subir prioridad',
                    onPressed: index == 0 ? null : () => _move(index, -1),
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  IconButton(
                    key: ValueKey('priority_down_${priority.code}'),
                    tooltip: 'Bajar prioridad',
                    onPressed: index == _order.length - 1
                        ? null
                        : () => _move(index, 1),
                    icon: const Icon(Icons.arrow_downward),
                  ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const ValueKey('save_priorities'),
          onPressed: () => Navigator.pop(context, _order),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

final class _IngredientSetDialog extends StatefulWidget {
  const _IngredientSetDialog({
    required this.title,
    required this.ingredients,
    required this.selected,
  });

  final String title;
  final List<Ingredient> ingredients;
  final Set<String> selected;

  @override
  State<_IngredientSetDialog> createState() => _IngredientSetDialogState();
}

final class _IngredientSetDialogState extends State<_IngredientSetDialog> {
  late final Set<String> _selected = {...widget.selected};

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: SizedBox(
        width: double.maxFinite,
        height: 400,
        child: ListView.builder(
          itemCount: widget.ingredients.length,
          itemBuilder: (context, index) {
            final ingredient = widget.ingredients[index];
            return CheckboxListTile(
              key: ValueKey('ingredient_option_${ingredient.id}'),
              contentPadding: EdgeInsets.zero,
              title: Text(ingredient.name),
              value: _selected.contains(ingredient.id),
              onChanged: (value) {
                setState(() {
                  if (value ?? false) {
                    _selected.add(ingredient.id);
                  } else {
                    _selected.remove(ingredient.id);
                  }
                });
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const ValueKey('save_ingredient_set'),
          onPressed: () => Navigator.pop(context, _selected),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

final class _DefaultDinersDialog extends StatefulWidget {
  const _DefaultDinersDialog({required this.initial});

  final int? initial;

  @override
  State<_DefaultDinersDialog> createState() => _DefaultDinersDialogState();
}

final class _DefaultDinersDialogState extends State<_DefaultDinersDialog> {
  late final TextEditingController _diners = TextEditingController(
    text: widget.initial?.toString() ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _diners.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _diners.text.trim();
    if (text.isEmpty) {
      Navigator.pop(context, (diners: null));
      return;
    }
    final value = int.tryParse(text);
    if (value == null || value <= 0) {
      setState(() => _error = 'Escribe un número positivo de comensales.');
      return;
    }
    Navigator.pop(context, (diners: value));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Comensales predeterminados'),
      content: TextField(
        key: const ValueKey('default_diners_field'),
        controller: _diners,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'Comensales',
          helperText: 'Déjalo vacío para no proponer un valor.',
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const ValueKey('save_default_diners'),
          onPressed: _submit,
          child: const Text('Guardar'),
        ),
      ],
    );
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
