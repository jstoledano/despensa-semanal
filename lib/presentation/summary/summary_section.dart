import 'package:despensa_semanal/application/user_data_providers.dart';
import 'package:despensa_semanal/data/local/preparation_store.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/domain/shopping.dart';
import 'package:despensa_semanal/domain/summary.dart';
import 'package:despensa_semanal/presentation/formatting.dart';
import 'package:despensa_semanal/presentation/summary/optimizer_section.dart';
import 'package:despensa_semanal/presentation/summary/pantry_illustration.dart';
import 'package:despensa_semanal/presentation/summary/summary_charts.dart';
import 'package:despensa_semanal/presentation/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

final class SummarySection extends ConsumerWidget {
  const SummarySection({
    super.key,
    required this.ingredients,
    required this.recipes,
    required this.snapshot,
    required this.shoppingSummary,
    required this.onOpenKitchen,
  });

  final Map<String, Ingredient> ingredients;
  final Map<String, Recipe> recipes;
  final UserDataSnapshot snapshot;
  final ShoppingSummary shoppingSummary;
  final VoidCallback onOpenKitchen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = dateOnly(DateTime.now());
    final prepAsync = ref.watch(preparationProvider);
    final balances = inventoryBalances(snapshot.movements);
    final allRecipeSuggestions = suggestRecipesFromInventory(
      recipes: recipes.values,
      inventoryBalances: balances,
    );
    final topRecipeSuggestions = allRecipeSuggestions.take(3).toList();

    PortionStockSummary? stock;
    List<LeftoverSuggestion> allLeftovers = const [];
    List<ConsumptionDay> upcomingDays = const [];
    final prep = prepAsync.value;
    if (prep != null) {
      stock = summarizePortionStock(
        batches: prep.batches,
        movements: prep.movements,
        assignments: prep.assignments,
      );
      allLeftovers = suggestLeftoverReuse(stock);
      upcomingDays = upcomingConsumptionDays(prep.assignments, fromDate: today);
    }
    final topLeftovers = allLeftovers.take(3).toList();

    Widget withPreparation({
      required String loadingLabel,
      required Widget Function(PreparationSnapshot prep) builder,
    }) {
      if (prepAsync.hasError) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('No se pudieron abrir los lotes preparados.'),
            TextButton(
              onPressed: () => ref.invalidate(preparationProvider),
              child: const Text('Reintentar'),
            ),
          ],
        );
      }
      if (prep == null) {
        return Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(loadingLabel)),
          ],
        );
      }
      return builder(prep);
    }

    return Column(
      key: const ValueKey('summary_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Card(
          key: const ValueKey('summary_hero'),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tu despensa, en balance',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Compras, existencias de porciones y próximos consumos '
                        'con datos reales de tu dispositivo.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Funciona sin conexión.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                const PantryIllustration(size: 104),
              ],
            ),
          ),
        ),
        _sectionCard(
          context,
          key: const ValueKey('summary_purchases_card'),
          title: 'Compras y presupuesto',
          subtitle:
              'Costo real de compra en MXN según tu presentación elegida. '
              'Los ingredientes sin precio se muestran aparte y no se suman; '
              'no se mezclan unidades.',
          children: [
            PurchaseBreakdownChart(
              ingredients: ingredients,
              summary: shoppingSummary,
            ),
            if (shoppingSummary.pendingLines.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              BudgetComparisonChart(summary: shoppingSummary),
            ],
          ],
        ),
        _sectionCard(
          context,
          key: const ValueKey('summary_portions_card'),
          title: 'Existencias de porciones',
          subtitle:
              'Porciones preparadas, sin convertir a gramos ni mililitros. '
              'Reservado corresponde a consumos planeados; libre queda '
              'disponible.',
          children: [
            withPreparation(
              loadingLabel: 'Cargando existencias de porciones…',
              builder: (prep) =>
                  PortionStockChart(stock: stock!, recipes: recipes),
            ),
          ],
        ),
        _sectionCard(
          context,
          key: const ValueKey('summary_calendar_card'),
          title: 'Próximos consumos',
          subtitle:
              'Consumos reservados por día a partir de hoy. Se muestran '
              'porciones, no pesos ni equivalencias.',
          children: [
            withPreparation(
              loadingLabel: 'Cargando próximos consumos…',
              builder: (prep) => _UpcomingCalendar(
                days: upcomingDays,
                today: today,
                batches: prep.batches,
                recipes: recipes,
              ),
            ),
          ],
        ),
        _sectionCard(
          context,
          key: const ValueKey('summary_suggestions_card'),
          title: 'Sugerencias para aprovechar',
          subtitle:
              'Opcionales y deterministas: se ordenan por menos ingredientes '
              'faltantes y luego por nombre. No cambian tu plan ni tu '
              'inventario hasta que aceptas una acción.',
          children: [
            Text(
              'Con ingredientes disponibles',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            if (allRecipeSuggestions.isEmpty)
              const Text(
                'No hay ingredientes disponibles en inventario para sugerir '
                'recetas. Registra entradas o compras en Mi cocina.',
                key: ValueKey('pantry_suggestions_empty'),
              )
            else ...[
              for (final suggestion in topRecipeSuggestions)
                _RecipeSuggestionCard(
                  suggestion: suggestion,
                  ingredients: ingredients,
                  onAccept: () => _acceptSuggestion(context, ref, suggestion),
                ),
              if (allRecipeSuggestions.length > topRecipeSuggestions.length)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Mostrando ${topRecipeSuggestions.length} de '
                    '${allRecipeSuggestions.length} sugerencias deterministas.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Con sobrantes preparados',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            if (prepAsync.hasError)
              const Text(
                'No se pudieron abrir los lotes para sugerir sobrantes.',
              )
            else if (prep == null)
              const Text('Cargando lotes preparados…')
            else if (allLeftovers.isEmpty)
              const Text(
                'No hay porciones libres de lotes preparados para reutilizar.',
                key: ValueKey('leftover_suggestions_empty'),
              )
            else ...[
              for (final leftover in topLeftovers)
                _LeftoverSuggestionCard(
                  suggestion: leftover,
                  recipeName:
                      recipes[leftover.recipeId]?.name ?? leftover.recipeId,
                  onOpenKitchen: onOpenKitchen,
                ),
              if (allLeftovers.length > topLeftovers.length)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Mostrando ${topLeftovers.length} de '
                    '${allLeftovers.length} lotes con porciones libres.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        OptimizerSection(
          ingredients: ingredients,
          recipes: recipes,
          snapshot: snapshot,
          leftoverRecipeIds: {for (final item in allLeftovers) item.recipeId},
        ),
      ],
    );
  }

  Future<void> _acceptSuggestion(
    BuildContext context,
    WidgetRef ref,
    RecipeSuggestion suggestion,
  ) async {
    try {
      final current = ref.read(userDataProvider).requireValue;
      final next = (current.planBatches[suggestion.recipeId] ?? 0) + 1;
      await ref
          .read(userDataProvider.notifier)
          .setPlanBatches(suggestion.recipeId, next);
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Sugerencia aceptada: 1 lote de ${suggestion.recipeName} en el plan.',
          ),
        ),
      );
    } on Object catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo añadir al plan: $error')),
      );
    }
  }

  Widget _sectionCard(
    BuildContext context, {
    required Key key,
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) {
    return Card(
      key: key,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: AppSpacing.md),
            ...children,
          ],
        ),
      ),
    );
  }
}

final class _RecipeSuggestionCard extends StatelessWidget {
  const _RecipeSuggestionCard({
    required this.suggestion,
    required this.ingredients,
    required this.onAccept,
  });

  final RecipeSuggestion suggestion;
  final Map<String, Ingredient> ingredients;
  final VoidCallback onAccept;

  String _name(String ingredientId) =>
      ingredients[ingredientId]?.name ?? ingredientId;

  @override
  Widget build(BuildContext context) {
    final available = [
      for (final item in suggestion.availableIngredients)
        '${_name(item.ingredientId)} '
            '(${unitAmountLabel(item.availableAmount, item.unit)})',
    ].join(', ');
    final missing = [
      for (final item in suggestion.missingIngredients)
        '${_name(item.ingredientId)} '
            '(${unitAmountLabel(item.shortfall, item.unit)})',
    ].join(', ');
    final servings = portionAmountLabel(
      Decimal.fromInt(suggestion.baseServings),
    );
    return Container(
      key: ValueKey('recipe_suggestion_${suggestion.recipeId}'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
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
            suggestion.recipeName,
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            'Opcional · 1 lote · $servings',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.deepGreen,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Con existencias: $available.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 2),
          Text(
            suggestion.isFullyCovered
                ? 'Tienes todo lo necesario para 1 lote.'
                : 'Faltan: $missing.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: suggestion.isFullyCovered
                  ? AppColors.deepGreen
                  : AppColors.terracotta,
              fontWeight: FontWeight.w600,
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: ValueKey('accept_suggestion_${suggestion.recipeId}'),
              onPressed: onAccept,
              icon: const Icon(Icons.add_circle_outline, size: 18),
              label: const Text('Añadir 1 lote al plan'),
            ),
          ),
        ],
      ),
    );
  }
}

final class _LeftoverSuggestionCard extends StatelessWidget {
  const _LeftoverSuggestionCard({
    required this.suggestion,
    required this.recipeName,
    required this.onOpenKitchen,
  });

  final LeftoverSuggestion suggestion;
  final String recipeName;
  final VoidCallback onOpenKitchen;

  @override
  Widget build(BuildContext context) {
    final freeLabel = suggestion.freePortions == Decimal.fromInt(1)
        ? '1 porción libre'
        : '${suggestion.freePortions} porciones libres';
    return Container(
      key: ValueKey('leftover_suggestion_${suggestion.batchId}'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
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
            '$recipeName · Lote #${suggestion.batchId}',
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Tiene $freeLabel en ${suggestion.location.label}. Puedes '
            'reutilizarlas como insumo en una nueva preparación; tu plan no '
            'cambia automáticamente.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: ValueKey('open_kitchen_leftover_${suggestion.batchId}'),
              onPressed: onOpenKitchen,
              icon: const Icon(Icons.kitchen_outlined, size: 18),
              label: const Text('Ir a Mi cocina'),
            ),
          ),
        ],
      ),
    );
  }
}

final class _UpcomingCalendar extends StatefulWidget {
  const _UpcomingCalendar({
    required this.days,
    required this.today,
    required this.batches,
    required this.recipes,
  });

  final List<ConsumptionDay> days;
  final DateTime today;
  final List<PreparedBatch> batches;
  final Map<String, Recipe> recipes;

  @override
  State<_UpcomingCalendar> createState() => _UpcomingCalendarState();
}

final class _UpcomingCalendarState extends State<_UpcomingCalendar> {
  DateTime? _selectedDate;

  @override
  Widget build(BuildContext context) {
    if (widget.days.isEmpty) {
      return const Text(
        'No hay consumos reservados próximos. Asigna porciones desde Mi cocina '
        'para verlos por día.',
        key: ValueKey('calendar_empty'),
      );
    }
    final batchesById = {
      for (final batch in widget.batches)
        if (batch.id != null) batch.id!: batch,
    };
    ConsumptionDay? selectedDay;
    for (final day in widget.days) {
      if (day.date == _selectedDate) {
        selectedDay = day;
        break;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (selectedDay != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Día seleccionado: '
              '${calendarDayLabel(selectedDay.date, today: widget.today)} · '
              '${portionAmountLabel(selectedDay.totalPortions)}',
              key: const ValueKey('calendar_selected'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.deepGreen,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        for (final day in widget.days)
          _dayCard(context, day, batchesById, day.date == _selectedDate),
      ],
    );
  }

  Widget _dayCard(
    BuildContext context,
    ConsumptionDay day,
    Map<int, PreparedBatch> batchesById,
    bool selected,
  ) {
    final iso = formatIsoDate(day.date);
    return Container(
      key: ValueKey('consumption_day_$iso'),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: selected ? AppColors.cream : AppColors.creamSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected ? AppColors.deepGreen : AppColors.line,
          width: selected ? 1.6 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            selected: selected,
            label:
                'Día ${calendarDayLabel(day.date, today: widget.today)}, '
                '${portionAmountLabel(day.totalPortions)} '
                '${day.totalPortions == Decimal.fromInt(1) ? "reservada" : "reservadas"}. '
                'Toca para seleccionar.',
            excludeSemantics: true,
            child: InkWell(
              key: ValueKey('consumption_day_header_$iso'),
              onTap: () => setState(() => _selectedDate = day.date),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.calendar_today_outlined,
                      size: 18,
                      color: AppColors.deepGreen,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            calendarDayLabel(day.date, today: widget.today),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            iso,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.deepGreen.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        portionAmountLabel(day.totalPortions),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.deepGreen,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 1),
          for (final assignment in day.assignments)
            _assignmentRow(context, assignment, batchesById),
        ],
      ),
    );
  }

  Widget _assignmentRow(
    BuildContext context,
    MealAssignment assignment,
    Map<int, PreparedBatch> batchesById,
  ) {
    final batch = batchesById[assignment.batchId];
    final recipe = batch == null ? null : widget.recipes[batch.recipeId];
    final recipeName =
        recipe?.name ?? batch?.recipeId ?? 'Lote #${assignment.batchId}';
    final details = [
      if (assignment.mealLabel != null) assignment.mealLabel!,
      if (assignment.diners != null)
        '${assignment.diners} '
            '${assignment.diners == 1 ? "comensal" : "comensales"}',
      assignment.status.label,
    ].join(' · ');
    final id = assignment.id ?? assignment.batchId;
    return Padding(
      key: ValueKey('consumption_assignment_$id'),
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, 10, AppSpacing.md, 10),
      child: Semantics(
        label:
            '$recipeName, ${portionAmountLabel(assignment.portions)}, '
            '$details.',
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(top: 5),
              decoration: const BoxDecoration(
                color: AppColors.terracotta,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    recipeName,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${portionAmountLabel(assignment.portions)} · $details',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.event_available_outlined,
              size: 18,
              color: AppColors.mutedInk,
            ),
          ],
        ),
      ),
    );
  }
}
