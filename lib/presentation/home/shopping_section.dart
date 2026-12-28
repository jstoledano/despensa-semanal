import 'package:despensa_semanal/application/user_data_providers.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/domain/shopping.dart';
import 'package:despensa_semanal/presentation/formatting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

final class ShoppingSection extends ConsumerWidget {
  const ShoppingSection({
    super.key,
    required this.ingredients,
    required this.lines,
    required this.summary,
    required this.markedIngredients,
  });

  final Map<String, Ingredient> ingredients;
  final List<ShoppingLine> lines;
  final ShoppingSummary summary;
  final Set<String> markedIngredients;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sorted = [...lines];
    sorted.sort((a, b) {
      final byName = ingredients[a.ingredientId]!.name.compareTo(
        ingredients[b.ingredientId]!.name,
      );
      return byName != 0 ? byName : a.ingredientId.compareTo(b.ingredientId);
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Card(
          key: const ValueKey('shopping_summary'),
          color: Colors.white,
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  summary.isTotalPartial
                      ? 'Total parcial: ${moneyLabel(summary.knownTotalMxn)}'
                      : 'Total: ${moneyLabel(summary.knownTotalMxn)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (summary.isTotalPartial)
                  const Text('Faltan precios para algunos ingredientes.'),
                const SizedBox(height: 4),
                Text(_budgetLabel(summary)),
              ],
            ),
          ),
        ),
        if (sorted.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text('Añade una receta para ver aquí los ingredientes.'),
          )
        else
          for (final line in sorted)
            _ShoppingLineCard(
              ingredient: ingredients[line.ingredientId]!,
              line: line,
              marked: markedIngredients.contains(line.ingredientId),
              onToggleMark: (value) {
                ref
                    .read(userDataProvider.notifier)
                    .setShoppingMark(line.ingredientId, value);
              },
              onRegisterPurchase: () => _registerPurchase(
                context,
                ref,
                line,
                ingredients[line.ingredientId]!,
              ),
            ),
      ],
    );
  }

  Future<void> _registerPurchase(
    BuildContext context,
    WidgetRef ref,
    ShoppingLine line,
    Ingredient ingredient,
  ) async {
    try {
      final movement = await ref
          .read(userDataProvider.notifier)
          .registerPurchase(
            ingredientId: line.ingredientId,
            requiredAmount: line.requiredAmount,
          );
      if (!context.mounted) {
        return;
      }
      final message = movement == null
          ? 'La compra ya estaba cubierta por el inventario.'
          : 'Compra registrada: ${quantityLabel(ingredient, movement.quantity)}'
                '${line.surplusAmount.isPositive ? ' (incluye excedente)' : ''}';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } on Object catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo registrar la compra: $error')),
      );
    }
  }
}

String _budgetLabel(ShoppingSummary summary) {
  if (summary.isTotalPartial) {
    return 'Presupuesto: desconocido';
  }
  final budget = summary.budgetMxn;
  if (budget == null) {
    return 'Presupuesto: no configurado';
  }
  return switch (summary.budgetStatus) {
    BudgetStatus.withinBudget => 'Presupuesto: dentro (${moneyLabel(budget)})',
    BudgetStatus.exceeded => 'Presupuesto: excedido (${moneyLabel(budget)})',
    BudgetStatus.unknown => 'Presupuesto: desconocido',
  };
}

final class _ShoppingLineCard extends StatelessWidget {
  const _ShoppingLineCard({
    required this.ingredient,
    required this.line,
    required this.marked,
    required this.onToggleMark,
    required this.onRegisterPurchase,
  });

  final Ingredient ingredient;
  final ShoppingLine line;
  final bool marked;
  final ValueChanged<bool> onToggleMark;
  final VoidCallback onRegisterPurchase;

  @override
  Widget build(BuildContext context) {
    final price = line.unitPriceMxn;
    final subtotal = line.subtotalMxn;
    return Card(
      key: ValueKey('shopping_${line.ingredientId}'),
      color: Colors.white,
      elevation: 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CheckboxListTile(
            key: ValueKey('mark_${line.ingredientId}'),
            value: marked,
            onChanged: (value) => onToggleMark(value ?? false),
            title: Text(ingredient.name),
            subtitle: Text(quantityLabel(ingredient, line.netAmount)),
            controlAffinity: ListTileControlAffinity.leading,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (line.availableAmount.isPositive)
                  Text(
                    'Necesario ${quantityLabel(ingredient, line.requiredAmount)}'
                    ' · Inventario ${quantityLabel(ingredient, line.availableAmount)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                if (line.isCovered)
                  const Text('Cubierto por inventario')
                else ...[
                  if (line.usesPackage) ...[
                    Text(
                      'Paquete cerrado: ${line.packageCount} × '
                      '${unitAmountLabel(line.presentation!.packageAmount!, line.unit)} '
                      '(redondeo hacia arriba)',
                      key: ValueKey('package_${line.ingredientId}'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Text(
                      'Excedente: '
                      '${unitAmountLabel(line.surplusAmount, line.unit)}',
                      key: ValueKey('surplus_${line.ingredientId}'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Text(
                      line.isMissingPrice
                          ? 'Paquete sin precio'
                          : '${moneyLabel(line.presentation!.packagePriceMxn!)} '
                                'por paquete · Costo real '
                                '${moneyLabel(subtotal!)}',
                      key: ValueKey('real_cost_${line.ingredientId}'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ] else
                    Text(
                      price == null
                          ? 'Sin precio'
                          : '${moneyLabel(price)} por '
                                '${unitPriceLabel(line.unit)}'
                                ' · Subtotal ${moneyLabel(subtotal!)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      key: ValueKey('register_purchase_${line.ingredientId}'),
                      onPressed: onRegisterPurchase,
                      icon: const Icon(Icons.shopping_cart_checkout),
                      label: const Text('Registrar compra'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
