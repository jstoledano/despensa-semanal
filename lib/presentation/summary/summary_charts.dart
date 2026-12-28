import 'dart:math' as math;

import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/domain/shopping.dart';
import 'package:despensa_semanal/domain/summary.dart';
import 'package:despensa_semanal/presentation/formatting.dart';
import 'package:despensa_semanal/presentation/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

final class PurchaseBreakdownChart extends StatefulWidget {
  const PurchaseBreakdownChart({
    super.key,
    required this.ingredients,
    required this.summary,
  });

  final Map<String, Ingredient> ingredients;
  final ShoppingSummary summary;

  @override
  State<PurchaseBreakdownChart> createState() => _PurchaseBreakdownChartState();
}

final class _PurchaseBreakdownChartState extends State<PurchaseBreakdownChart> {
  String? _selectedIngredientId;

  String _nameFor(ShoppingLine line) =>
      widget.ingredients[line.ingredientId]?.name ?? line.ingredientId;

  String _quantityFor(ShoppingLine line) {
    final ingredient = widget.ingredients[line.ingredientId];
    return ingredient == null
        ? unitAmountLabel(line.netAmount, line.unit)
        : quantityLabel(ingredient, line.netAmount);
  }

  String _packageSummaryFor(ShoppingLine line) {
    if (!line.usesPackage) {
      return '';
    }
    final packageAmount = line.presentation!.packageAmount!;
    final countLabel = line.packageCount == 1
        ? '1 paquete'
        : '${line.packageCount} paquetes';
    return '$countLabel de ${unitAmountLabel(packageAmount, line.unit)} · '
        'Excedente ${unitAmountLabel(line.surplusAmount, line.unit)}';
  }

  String _lineDetailFor(ShoppingLine line) {
    final packageSummary = _packageSummaryFor(line);
    final quantity = _quantityFor(line);
    return packageSummary.isEmpty ? quantity : '$quantity · $packageSummary';
  }

  String _priceDetailFor(ShoppingLine line) {
    if (line.usesPackage) {
      final packagePrice = line.presentation!.packagePriceMxn;
      return packagePrice == null
          ? 'Paquete sin precio'
          : '${moneyLabel(packagePrice)} por paquete';
    }
    final price = line.unitPriceMxn;
    return price == null
        ? 'Sin precio'
        : '${moneyLabel(price)} por ${unitPriceLabel(line.unit)}';
  }

  int _compareLines(ShoppingLine a, ShoppingLine b) {
    final byName = _nameFor(a).compareTo(_nameFor(b));
    if (byName != 0) {
      return byName;
    }
    return a.ingredientId.compareTo(b.ingredientId);
  }

  void _handleDonutTap(
    Offset position,
    List<ShoppingLine> known,
    List<double> amounts,
  ) {
    const size = 176.0;
    const center = Offset(size / 2, size / 2);
    final delta = position - center;
    final distance = delta.distance;
    final outer = size / 2;
    final inner = outer * 0.32;
    if (distance < inner || distance > outer) {
      return;
    }
    var angle = math.atan2(delta.dy, delta.dx) + math.pi / 2;
    if (angle < 0) {
      angle += math.pi * 2;
    }
    if (angle >= math.pi * 2) {
      angle -= math.pi * 2;
    }
    final total = amounts.fold<double>(0, (sum, value) => sum + value);
    if (total <= 0) {
      return;
    }
    var cursor = 0.0;
    for (var index = 0; index < known.length; index++) {
      cursor += math.pi * 2 * amounts[index] / total;
      if (angle <= cursor || index == known.length - 1) {
        setState(() => _selectedIngredientId = known[index].ingredientId);
        return;
      }
    }
  }

  String _semanticsSummary(
    List<ShoppingLine> known,
    List<ShoppingLine> missing,
  ) {
    final entries = [
      for (final line in known)
        '${_nameFor(line)} ${moneyLabel(line.subtotalMxn!)} '
            '(${_lineDetailFor(line)})',
    ].join(', ');
    final missingNote = missing.isEmpty
        ? ''
        : ' ${ingredientCountLabel(missing.length)} sin precio '
              '${missing.length == 1 ? "no se incluye" : "no se incluyen"}.';
    final totalLabel = widget.summary.isTotalPartial
        ? 'Total parcial'
        : 'Total';
    return 'Gráfico circular de compras en MXN. $entries. '
        '$totalLabel ${moneyLabel(widget.summary.knownTotalMxn)}.$missingNote';
  }

  @override
  Widget build(BuildContext context) {
    final pending = widget.summary.pendingLines.toList();
    if (pending.isEmpty) {
      return const Text(
        'No hay compras pendientes. Añade recetas al plan y registra precios '
        'para ver el desglose en MXN.',
        key: ValueKey('purchase_empty'),
      );
    }
    final known = [
      for (final line in pending)
        if (!line.isMissingPrice) line,
    ]..sort(_compareLines);
    final missing = [
      for (final line in pending)
        if (line.isMissingPrice) line,
    ]..sort(_compareLines);
    final amounts = [for (final line in known) line.subtotalMxn!.toDouble()];
    final colors = [
      for (var index = 0; index < known.length; index++)
        AppColors.chartPalette[index % AppColors.chartPalette.length],
    ];
    final selectedIndex = known.indexWhere(
      (line) => line.ingredientId == _selectedIngredientId,
    );
    final validSelected = selectedIndex < 0 ? null : selectedIndex;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (known.isEmpty)
          const Text(
            'Aún no hay precios registrados para los ingredientes pendientes. '
            'Agrega precios en Ajustes para ver el desglose en MXN.',
            key: ValueKey('purchase_no_prices'),
          )
        else ...[
          Text(
            'Desglose por ingrediente (solo montos conocidos en MXN)',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 10),
          Center(
            child: Semantics(
              container: true,
              label: _semanticsSummary(known, missing),
              child: SizedBox(
                width: 176,
                height: 176,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    GestureDetector(
                      key: const ValueKey('purchase_donut'),
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (details) => _handleDonutTap(
                        details.localPosition,
                        known,
                        amounts,
                      ),
                      child: CustomPaint(
                        size: const Size(176, 176),
                        painter: _DonutPainter(
                          amounts: amounts,
                          colors: colors,
                          selectedIndex: validSelected,
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Center(
                          child: SizedBox(
                            width: 92,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  validSelected == null
                                      ? (widget.summary.isTotalPartial
                                            ? 'Total parcial'
                                            : 'Total')
                                      : _nameFor(known[validSelected]),
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelLarge
                                      ?.copyWith(color: AppColors.deepGreen),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  moneyLabel(
                                    validSelected == null
                                        ? widget.summary.knownTotalMxn
                                        : known[validSelected].subtotalMxn!,
                                  ),
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: AppColors.ink,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (var index = 0; index < known.length; index++)
            _PurchaseLegendRow(
              key: ValueKey('purchase_slice_${known[index].ingredientId}'),
              color: colors[index],
              name: _nameFor(known[index]),
              value: moneyLabel(known[index].subtotalMxn!),
              selected: validSelected == index,
              semanticsLabel:
                  '${_nameFor(known[index])}, '
                  '${moneyLabel(known[index].subtotalMxn!)}, '
                  '${_lineDetailFor(known[index])}. '
                  'Toca para ver el detalle.',
              onTap: () => setState(
                () => _selectedIngredientId = known[index].ingredientId,
              ),
            ),
          const SizedBox(height: 8),
          Text(
            validSelected == null
                ? 'Toca un segmento o un ingrediente para ver su detalle.'
                : '${_nameFor(known[validSelected])}: '
                      '${_lineDetailFor(known[validSelected])} · '
                      '${moneyLabel(known[validSelected].subtotalMxn!)} · '
                      '${_priceDetailFor(known[validSelected])}',
            key: const ValueKey('purchase_detail'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        if (missing.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Precios faltantes (${missing.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 2),
          Text(
            'No se suman al total en MXN; el presupuesto queda sin evaluar.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          for (final line in missing)
            Container(
              key: ValueKey('purchase_missing_${line.ingredientId}'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppColors.line)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _nameFor(line),
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          _quantityFor(line),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (line.usesPackage)
                          Text(
                            _packageSummaryFor(line),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Sin precio',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: AppColors.terracotta),
                  ),
                ],
              ),
            ),
        ] else if (known.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'Todos los ingredientes pendientes tienen precio.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

final class _PurchaseLegendRow extends StatelessWidget {
  const _PurchaseLegendRow({
    super.key,
    required this.color,
    required this.name,
    required this.value,
    required this.selected,
    required this.semanticsLabel,
    required this.onTap,
  });

  final Color color;
  final String name;
  final String value;
  final bool selected;
  final String semanticsLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Material(
          color: selected
              ? Theme.of(context).colorScheme.primaryContainer
                    .withValues(alpha: 0.55)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      name,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    value,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.deepGreen,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class BudgetComparisonChart extends StatefulWidget {
  const BudgetComparisonChart({super.key, required this.summary});

  final ShoppingSummary summary;

  @override
  State<BudgetComparisonChart> createState() => _BudgetComparisonChartState();
}

final class _BudgetComparisonChartState extends State<BudgetComparisonChart> {
  bool _showDetail = false;

  @override
  Widget build(BuildContext context) {
    final summary = widget.summary;
    final budget = summary.budgetMxn;
    final known = summary.knownTotalMxn;
    final partial = summary.isTotalPartial;
    if (budget == null) {
      return Container(
        key: const ValueKey('budget_unset'),
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.cream,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${partial ? "Total parcial" : "Total"}: ${moneyLabel(known)}',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              'Presupuesto: no configurado. Puedes definirlo en Ajustes para '
              'comparar tus compras.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
    }
    final double fraction;
    if (budget.isPositive) {
      fraction = (known.toDouble() / budget.toDouble()).clamp(0.0, 1.0);
    } else {
      fraction = known.isPositive ? 1.0 : 0.0;
    }
    final exceeded = !partial && summary.budgetStatus == BudgetStatus.exceeded;
    final within =
        !partial && summary.budgetStatus == BudgetStatus.withinBudget;
    final statusText = partial
        ? 'Presupuesto sin evaluar: faltan precios.'
        : switch (summary.budgetStatus) {
            BudgetStatus.withinBudget =>
              'Dentro del presupuesto · Restante '
                  '${moneyLabel(budget - known)}',
            BudgetStatus.exceeded =>
              'Presupuesto excedido por ${moneyLabel(known - budget)}',
            BudgetStatus.unknown => 'Presupuesto sin evaluar',
          };
    final fillColor = partial
        ? AppColors.ochre
        : exceeded
        ? AppColors.terracotta
        : AppColors.deepGreen;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label:
              'Barra de presupuesto. $statusText Toca para ver la explicación.',
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const ValueKey('budget_chart'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _showDetail = !_showDetail),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 18,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _BudgetBarPainter(
                          fraction: fraction,
                          partial: partial,
                          fillColor: fillColor,
                          trackColor: AppColors.creamDark,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Total ${partial ? "parcial" : "conocido"}: '
                      '${moneyLabel(known)} · Presupuesto: '
                      '${moneyLabel(budget)}',
                      key: const ValueKey('budget_totals'),
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      statusText,
                      key: const ValueKey('budget_status'),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: partial
                            ? AppColors.terracotta
                            : exceeded
                            ? AppColors.terracotta
                            : within
                            ? AppColors.deepGreen
                            : AppColors.mutedInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_showDetail)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              partial
                  ? 'El total en MXN es parcial porque faltan precios; por eso '
                        'no se afirma si cumples el presupuesto.'
                  : 'La barra compara el total completo en MXN contra tu '
                        'presupuesto configurado.',
              key: const ValueKey('budget_detail'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Toca la barra para ver cómo se evalúa el presupuesto.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

final class PortionStockChart extends StatefulWidget {
  const PortionStockChart({
    super.key,
    required this.stock,
    required this.recipes,
  });

  final PortionStockSummary stock;
  final Map<String, Recipe> recipes;

  @override
  State<PortionStockChart> createState() => _PortionStockChartState();
}

final class _PortionStockChartState extends State<PortionStockChart> {
  int? _selectedBatchId;

  String _recipeName(String recipeId) =>
      widget.recipes[recipeId]?.name ?? recipeId;

  @override
  Widget build(BuildContext context) {
    final stock = widget.stock;
    if (stock.isEmpty) {
      return const Text(
        'Aún no hay lotes preparados con existencias. Cocina una receta desde '
        'Mi cocina para ver porciones reservadas y libres.',
        key: ValueKey('portion_empty'),
      );
    }
    PortionStockRow? selectedRow;
    for (final row in stock.rows) {
      if (row.batchId == _selectedBatchId) {
        selectedRow = row;
        break;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            _ChartLegendDot(
              color: AppColors.green,
              label: 'Libres: ${portionAmountLabel(stock.totalFree)}',
            ),
            _ChartLegendDot(
              color: AppColors.terracotta,
              label: 'Reservadas: ${portionAmountLabel(stock.totalReserved)}',
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (final row in stock.rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              button: true,
              selected: row.batchId == _selectedBatchId,
              label:
                  '${_recipeName(row.recipeId)}, lote ${row.batchId}. '
                  'Libres ${portionAmountLabel(row.freePortions)}, '
                  'reservadas ${portionAmountLabel(row.reservedPortions)}. '
                  'Ubicación ${row.location.label}. '
                  'Toca para ver el detalle.',
              excludeSemantics: true,
              child: Material(
                color: row.batchId == _selectedBatchId
                    ? Theme.of(context).colorScheme.primaryContainer
                          .withValues(alpha: 0.55)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  key: ValueKey('portion_row_${row.batchId}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _selectedBatchId = row.batchId),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${_recipeName(row.recipeId)} · '
                                'Lote #${row.batchId}',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              portionAmountLabel(row.totalPortions),
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: AppColors.deepGreen,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 14,
                          width: double.infinity,
                          child: CustomPaint(
                            painter: _StackedPortionBarPainter(
                              reserved: row.reservedPortions.toDouble(),
                              free: row.freePortions.toDouble(),
                              trackColor: AppColors.creamDark,
                              freeColor: AppColors.green,
                              reservedColor: AppColors.terracotta,
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          'Libres: ${portionAmountLabel(row.freePortions)} · '
                          'Reservadas: '
                          '${portionAmountLabel(row.reservedPortions)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          '${row.location.label} · Cocido '
                          '${formatIsoDate(row.cookedAt)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        Text(
          selectedRow == null
              ? 'Toca un lote para ver el detalle de sus porciones.'
              : 'Seleccionado: ${_recipeName(selectedRow.recipeId)} · '
                    'Lote #${selectedRow.batchId} · '
                    'Libres: '
                    '${portionAmountLabel(selectedRow.freePortions)} · '
                    'Reservadas: '
                    '${portionAmountLabel(selectedRow.reservedPortions)} · '
                    'Total: ${portionAmountLabel(selectedRow.totalPortions)}',
          key: const ValueKey('portion_detail'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

final class _ChartLegendDot extends StatelessWidget {
  const _ChartLegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
      ],
    );
  }
}

final class _DonutPainter extends CustomPainter {
  const _DonutPainter({
    required this.amounts,
    required this.colors,
    required this.selectedIndex,
  });

  final List<double> amounts;
  final List<Color> colors;
  final int? selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 4;
    final stroke = radius * 0.38;
    final rect = Rect.fromCircle(center: center, radius: radius - stroke / 2);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = AppColors.creamDark,
    );
    final total = amounts.fold<double>(0, (sum, value) => sum + value);
    if (total <= 0) {
      return;
    }
    final gap = amounts.length > 1 ? 0.035 : 0.0;
    var start = -math.pi / 2;
    for (var index = 0; index < amounts.length; index++) {
      final sweep = math.pi * 2 * amounts[index] / total;
      final effective = sweep > gap * 2 ? sweep - gap : sweep;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = selectedIndex == index ? stroke + 3 : stroke
        ..strokeCap = StrokeCap.butt
        ..color = colors[index];
      canvas.drawArc(rect, start + gap / 2, effective, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) => true;
}

final class _BudgetBarPainter extends CustomPainter {
  const _BudgetBarPainter({
    required this.fraction,
    required this.partial,
    required this.fillColor,
    required this.trackColor,
  });

  final double fraction;
  final bool partial;
  final Color fillColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    final track = RRect.fromRectAndRadius(Offset.zero & size, radius);
    canvas.drawRRect(track, Paint()..color = trackColor);
    final width = size.width * fraction.clamp(0.0, 1.0);
    if (width <= 0) {
      return;
    }
    canvas.save();
    canvas.clipRRect(track);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width, size.height),
      Paint()..color = fillColor,
    );
    if (partial) {
      final stripe = Paint()
        ..color = AppColors.creamSurface.withValues(alpha: 0.55)
        ..strokeWidth = 2;
      for (var x = -size.height; x < width + size.height; x += 7) {
        canvas.drawLine(
          Offset(x, size.height),
          Offset(x + size.height, 0),
          stripe,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BudgetBarPainter oldDelegate) => true;
}

final class _StackedPortionBarPainter extends CustomPainter {
  const _StackedPortionBarPainter({
    required this.reserved,
    required this.free,
    required this.trackColor,
    required this.freeColor,
    required this.reservedColor,
  });

  final double reserved;
  final double free;
  final Color trackColor;
  final Color freeColor;
  final Color reservedColor;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    final track = RRect.fromRectAndRadius(Offset.zero & size, radius);
    canvas.drawRRect(track, Paint()..color = trackColor);
    final total = reserved + free;
    if (total <= 0) {
      return;
    }
    final freeWidth = size.width * (free / total);
    final reservedWidth = size.width - freeWidth;
    canvas.save();
    canvas.clipRRect(track);
    if (free > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, freeWidth, size.height),
        Paint()..color = freeColor,
      );
    }
    if (reserved > 0) {
      canvas.drawRect(
        Rect.fromLTWH(freeWidth, 0, reservedWidth, size.height),
        Paint()..color = reservedColor,
      );
    }
    if (free > 0 && reserved > 0) {
      canvas.drawRect(
        Rect.fromLTWH(freeWidth - 1, 0, 2, size.height),
        Paint()..color = AppColors.creamSurface,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _StackedPortionBarPainter oldDelegate) => true;
}
