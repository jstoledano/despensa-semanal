import 'package:despensa_semanal/application/user_data_providers.dart';
import 'package:despensa_semanal/data/local/preparation_store.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/presentation/formatting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

enum _KitchenTab { batches, calendar, inventory }

final class KitchenSection extends ConsumerStatefulWidget {
  const KitchenSection({
    super.key,
    required this.ingredients,
    required this.recipes,
    required this.snapshot,
  });

  final Map<String, Ingredient> ingredients;
  final Map<String, Recipe> recipes;
  final UserDataSnapshot snapshot;

  @override
  ConsumerState<KitchenSection> createState() => _KitchenSectionState();
}

final class _KitchenSectionState extends ConsumerState<KitchenSection> {
  _KitchenTab _tab = _KitchenTab.batches;

  @override
  Widget build(BuildContext context) {
    final prepAsync = ref.watch(preparationProvider);
    Widget body;
    if (prepAsync.hasError) {
      body = Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => ref.invalidate(preparationProvider),
          child: const Text('No se pudieron abrir los lotes. Reintentar'),
        ),
      );
    } else if (prepAsync.value == null) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator()),
      );
    } else {
      final prep = prepAsync.value!;
      body = switch (_tab) {
        _KitchenTab.batches => _buildBatches(context, prep),
        _KitchenTab.calendar => _buildCalendar(context, prep),
        _KitchenTab.inventory => _buildInventory(context),
      };
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SegmentedButton<_KitchenTab>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: _KitchenTab.batches, label: Text('Lotes')),
            ButtonSegment(
              value: _KitchenTab.calendar,
              label: Text('Calendario'),
            ),
            ButtonSegment(
              value: _KitchenTab.inventory,
              label: Text('Inventario'),
            ),
          ],
          selected: {_tab},
          onSelectionChanged: (selection) {
            setState(() => _tab = selection.single);
          },
        ),
        const SizedBox(height: 12),
        body,
      ],
    );
  }

  Widget _buildBatches(BuildContext context, PreparationSnapshot prep) {
    final planEntries = <({Recipe recipe, int batches})>[
      for (final entry in widget.snapshot.planBatches.entries)
        if (widget.recipes[entry.key] != null && entry.value > 0)
          (recipe: widget.recipes[entry.key]!, batches: entry.value),
    ]..sort((a, b) => a.recipe.name.compareTo(b.recipe.name));

    final physical = batchPhysicalBalances(prep.movements);
    final reserved = batchReservedBalances(prep.assignments);
    final availableRows =
        <({PreparedBatch batch, Decimal available, Decimal reserved})>[];
    for (final batch in prep.batches) {
      final id = batch.id!;
      final onHand = physical[id] ?? Decimal.fromInt(0);
      final reservedAmount = reserved[id] ?? Decimal.fromInt(0);
      final available = onHand < reservedAmount
          ? Decimal.fromInt(0)
          : onHand - reservedAmount;
      if (available.isPositive) {
        availableRows.add((
          batch: batch,
          available: available,
          reserved: reservedAmount,
        ));
      }
    }
    availableRows.sort((a, b) {
      final byDate = a.batch.cookedAt.compareTo(b.batch.cookedAt);
      if (byDate != 0) return byDate;
      return a.batch.id!.compareTo(b.batch.id!);
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Cocinar recetas del plan',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        const Text(
          'Descuenta del plan solo los lotes cocinados y consume existencias '
          'de ingredientes.',
        ),
        const SizedBox(height: 8),
        if (planEntries.isEmpty)
          const Text(
            'Añade recetas al plan desde la pestaña Recetas para cocinarlas.',
          )
        else
          for (final entry in planEntries)
            Card(
              key: ValueKey('plan_recipe_${entry.recipe.id}'),
              color: Colors.white,
              elevation: 0,
              child: ListTile(
                title: Text(entry.recipe.name),
                subtitle: Text(
                  'En plan: ${_portionsLabel(Decimal.fromInt(entry.batches * entry.recipe.baseServings))} · ${entry.batches} '
                  '${entry.batches == 1 ? "lote" : "lotes"}',
                ),
                trailing: FilledButton(
                  key: ValueKey('cook_${entry.recipe.id}'),
                  onPressed: () =>
                      _cookFromPlan(context, entry.recipe, entry.batches),
                  child: const Text('Cocinar'),
                ),
              ),
            ),
        const Divider(),
        const Text(
          'Disponibles',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        if (availableRows.isEmpty)
          const Text('No hay porciones preparadas disponibles.')
        else
          for (final row in availableRows)
            _batchCard(context, row.batch, row.available, row.reserved),
      ],
    );
  }

  Widget _batchCard(
    BuildContext context,
    PreparedBatch batch,
    Decimal available,
    Decimal reserved,
  ) {
    final id = batch.id!;
    final recipe = widget.recipes[batch.recipeId];
    final name = recipe?.name ?? batch.recipeId;
    final sourceBatchId = batch.sourceBatchId;
    final sourcePortions = batch.sourcePortions;
    final lineage = sourceBatchId == null
        ? null
        : 'Sobrante del lote #$sourceBatchId · '
              '${_portionsLabel(sourcePortions!)} '
              '${sourcePortions == Decimal.fromInt(1) ? "reutilizada" : "reutilizadas"}.';
    final conservation = recipe?.storageSuggestion == null
        ? 'Conservación sin verificar'
        : 'Conservación: ${recipe!.storageSuggestion}';
    return Card(
      key: ValueKey('batch_$id'),
      color: Colors.white,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$name · Lote #$id',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              'Disponible: ${_portionsLabel(available)}'
              '${reserved.isPositive ? " · Reservado: ${_portionsLabel(reserved)}" : ""}',
            ),
            Text(
              'Ubicación: ${batch.location.label} · '
              'Cocido: ${formatIsoDate(batch.cookedAt)}',
            ),
            if (lineage != null) Text(lineage),
            Text(conservation),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              children: [
                TextButton(
                  key: ValueKey('assign_$id'),
                  onPressed: () => _assignPortions(context, batch, available),
                  child: const Text('Asignar'),
                ),
                TextButton(
                  key: ValueKey('consume_$id'),
                  onPressed: () => _consumeOrWaste(
                    context,
                    batch,
                    available,
                    isWaste: false,
                  ),
                  child: const Text('Consumir'),
                ),
                TextButton(
                  key: ValueKey('waste_$id'),
                  onPressed: () =>
                      _consumeOrWaste(context, batch, available, isWaste: true),
                  child: const Text('Merma'),
                ),
                TextButton(
                  key: ValueKey('transfer_$id'),
                  onPressed: () => _transferBatch(context, batch),
                  child: const Text('Trasladar'),
                ),
                TextButton(
                  key: ValueKey('reuse_$id'),
                  onPressed: () =>
                      _reuseIntoNewBatch(context, batch, available),
                  child: const Text('Reutilizar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCalendar(BuildContext context, PreparationSnapshot prep) {
    final batchesById = {
      for (final batch in prep.batches)
        if (batch.id != null) batch.id!: batch,
    };
    final sorted = [...prep.assignments]
      ..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        if (byDate != 0) return byDate;
        return (a.id ?? 0).compareTo(b.id ?? 0);
      });
    if (sorted.isEmpty) {
      return const Text(
        'Aún no hay porciones asignadas. Asigna desde un lote disponible.',
      );
    }
    final groups = <DateTime, List<MealAssignment>>{};
    for (final assignment in sorted) {
      groups.putIfAbsent(assignment.date, () => []).add(assignment);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final entry in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              formatIsoDate(entry.key),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
          for (final assignment in entry.value)
            _assignmentCard(context, assignment, batchesById),
        ],
      ],
    );
  }

  Widget _assignmentCard(
    BuildContext context,
    MealAssignment assignment,
    Map<int, PreparedBatch> batchesById,
  ) {
    final id = assignment.id!;
    final batch = batchesById[assignment.batchId];
    final recipeName = batch == null
        ? null
        : widget.recipes[batch.recipeId]?.name ?? batch.recipeId;
    final title =
        '${recipeName ?? "Lote #${assignment.batchId}"} · '
        '${_portionsLabel(assignment.portions)}';
    final details = <String>[
      if (assignment.mealLabel != null) assignment.mealLabel!,
      if (assignment.diners != null)
        '${assignment.diners} ${assignment.diners == 1 ? "comensal" : "comensales"}',
      assignment.status.label,
    ].join(' · ');
    return Card(
      key: ValueKey('assignment_$id'),
      color: Colors.white,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(details),
            if (assignment.status == AssignmentStatus.active)
              Wrap(
                spacing: 4,
                children: [
                  TextButton(
                    key: ValueKey('edit_assignment_$id'),
                    onPressed: () => _editAssignment(context, assignment),
                    child: const Text('Editar'),
                  ),
                  TextButton(
                    key: ValueKey('consume_assignment_$id'),
                    onPressed: () => _consumeAssignment(context, assignment),
                    child: const Text('Consumir'),
                  ),
                  TextButton(
                    key: ValueKey('cancel_assignment_$id'),
                    onPressed: () => _cancelAssignment(context, assignment),
                    child: const Text('Cancelar'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildInventory(BuildContext context) {
    final sorted = [...widget.ingredients.values]
      ..sort((a, b) => a.name.compareTo(b.name));
    final balances = inventoryBalances(widget.snapshot.movements);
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
              onPressed: () => _addMovement(context, ingredient),
              child: const Text('Movimiento'),
            ),
          ),
        const Divider(),
        const Text(
          'Movimientos recientes',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        if (widget.snapshot.movements.isEmpty)
          const Text('Aún no hay movimientos.')
        else
          for (final movement in widget.snapshot.movements.reversed)
            Padding(
              key: ValueKey('movement_row_${movement.id}'),
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(_movementLabel(movement)),
            ),
      ],
    );
  }

  String _movementLabel(InventoryMovement movement) {
    final ingredient = widget.ingredients[movement.ingredientId];
    final name = ingredient?.name ?? movement.ingredientId;
    final delta = movement.delta;
    final absolute = delta.isNegative ? -delta : delta;
    final sign = delta.isNegative ? '-' : '+';
    final amount = ingredient == null
        ? '$sign$absolute'
        : '$sign${unitAmountLabel(absolute, ingredient.canonicalUnit)}';
    return '$name · ${movement.kind.label} · $amount';
  }

  Future<void> _cookFromPlan(
    BuildContext context,
    Recipe recipe,
    int maxBatches,
  ) async {
    final input = await showDialog<_CookInput>(
      context: context,
      builder: (context) =>
          _CookPlanDialog(recipe: recipe, maxBatches: maxBatches),
    );
    if (input == null || !context.mounted) return;
    await _runAction(
      context,
      () => ref
          .read(preparationProvider.notifier)
          .cookFromPlan(
            recipe: recipe,
            batches: input.batches,
            cookedAt: input.date,
            location: input.location,
          ),
      'Lote cocinado y agregado a disponibles.',
    );
  }

  Future<void> _assignPortions(
    BuildContext context,
    PreparedBatch batch,
    Decimal available,
  ) async {
    final input = await showDialog<_AssignInput>(
      context: context,
      builder: (context) => _AssignDialog(
        batchId: batch.id!,
        available: available,
        initialDiners: widget.snapshot.preferences.defaultDiners,
      ),
    );
    if (input == null || !context.mounted) return;
    await _runAction(
      context,
      () => ref
          .read(preparationProvider.notifier)
          .assignPortions(
            batchId: batch.id!,
            date: input.date,
            mealLabel: input.mealLabel,
            portions: input.portions,
            diners: input.diners,
          ),
      'Porciones reservadas en el calendario.',
    );
  }

  Future<void> _consumeOrWaste(
    BuildContext context,
    PreparedBatch batch,
    Decimal available, {
    required bool isWaste,
  }) async {
    final input = await showDialog<_PortionInput>(
      context: context,
      builder: (context) => _PortionDialog(
        title: isWaste ? 'Registrar merma' : 'Registrar consumo',
        confirmLabel: isWaste ? 'Guardar merma' : 'Guardar consumo',
        keyPrefix: isWaste ? 'waste' : 'consume',
        available: available,
      ),
    );
    if (input == null || !context.mounted) return;
    await _runAction(
      context,
      () => isWaste
          ? ref
                .read(preparationProvider.notifier)
                .wastePortions(
                  batchId: batch.id!,
                  portions: input.portions,
                  date: input.date,
                )
          : ref
                .read(preparationProvider.notifier)
                .consumePortions(
                  batchId: batch.id!,
                  portions: input.portions,
                  date: input.date,
                ),
      isWaste ? 'Merma registrada.' : 'Consumo registrado.',
    );
  }

  Future<void> _transferBatch(BuildContext context, PreparedBatch batch) async {
    final input = await showDialog<_TransferInput>(
      context: context,
      builder: (context) => _TransferDialog(batch: batch),
    );
    if (input == null || !context.mounted) return;
    await _runAction(
      context,
      () => ref
          .read(preparationProvider.notifier)
          .transferBatch(
            batchId: batch.id!,
            toLocation: input.location,
            date: input.date,
          ),
      'Lote trasladado a ${input.location.label}.',
    );
  }

  Future<void> _reuseIntoNewBatch(
    BuildContext context,
    PreparedBatch batch,
    Decimal available,
  ) async {
    final recipes = [...widget.recipes.values]
      ..sort((a, b) => a.name.compareTo(b.name));
    if (recipes.isEmpty) return;
    final input = await showDialog<_ReuseInput>(
      context: context,
      builder: (context) => _ReuseDialog(
        sourceBatch: batch,
        available: available,
        recipes: recipes,
      ),
    );
    if (input == null || !context.mounted) return;
    await _runAction(
      context,
      () => ref
          .read(preparationProvider.notifier)
          .reuseIntoNewBatch(
            recipe: input.recipe,
            batches: input.batches,
            cookedAt: input.date,
            location: input.location,
            sourceBatchId: batch.id!,
            sourcePortions: input.portions,
          ),
      'Sobrante reutilizado en un lote nuevo con trazabilidad.',
    );
  }

  Future<void> _editAssignment(
    BuildContext context,
    MealAssignment assignment,
  ) async {
    final input = await showDialog<_EditAssignmentInput>(
      context: context,
      builder: (context) => _EditAssignmentDialog(assignment: assignment),
    );
    if (input == null || !context.mounted) return;
    await _runAction(
      context,
      () => ref
          .read(preparationProvider.notifier)
          .updateAssignment(
            assignmentId: assignment.id!,
            date: input.date,
            mealLabel: input.mealLabel,
          ),
      'Asignación actualizada.',
    );
  }

  Future<void> _consumeAssignment(
    BuildContext context,
    MealAssignment assignment,
  ) async {
    await _runAction(
      context,
      () => ref
          .read(preparationProvider.notifier)
          .consumeAssignment(
            assignmentId: assignment.id!,
            date: DateTime.now(),
          ),
      'Asignación consumida.',
    );
  }

  Future<void> _cancelAssignment(
    BuildContext context,
    MealAssignment assignment,
  ) async {
    await _runAction(
      context,
      () => ref
          .read(preparationProvider.notifier)
          .cancelAssignment(assignment.id!),
      'Asignación cancelada y porciones liberadas.',
    );
  }

  Future<void> _addMovement(BuildContext context, Ingredient ingredient) async {
    final movement = await showDialog<InventoryMovement>(
      context: context,
      builder: (context) => _MovementDialog(ingredient: ingredient),
    );
    if (movement == null || !context.mounted) return;
    await _runAction(
      context,
      () => ref.read(userDataProvider.notifier).addMovement(movement),
      'Movimiento registrado.',
    );
  }

  Future<void> _runAction(
    BuildContext context,
    Future<Object?> Function() action,
    String successText,
  ) async {
    try {
      await action();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(successText)));
    } on Object catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo completar: ${_errorMessage(error)}'),
        ),
      );
    }
  }
}

String _portionsLabel(Decimal amount) {
  return '$amount ${amount == Decimal.fromInt(1) ? "porción" : "porciones"}';
}

String _errorMessage(Object error) {
  if (error is StateError) return error.message;
  if (error is ArgumentError) return '${error.message ?? error}';
  if (error is FormatException) return error.message;
  return error.toString();
}

String _todayIso() => formatIsoDate(DateTime.now());

DateTime? _parseDate(String text, void Function(String) onError) {
  try {
    return parseIsoDate(text.trim());
  } on FormatException {
    onError('Usa una fecha válida con formato AAAA-MM-DD.');
    return null;
  }
}

Decimal? _parsePortions(
  String text,
  Decimal available,
  void Function(String) onError,
) {
  try {
    final amount = Decimal.parse(text.trim());
    if (!amount.isPositive) {
      onError('Escribe una cantidad mayor a cero.');
      return null;
    }
    if (amount > available) {
      onError('Solo hay ${_portionsLabel(available)} disponibles.');
      return null;
    }
    return amount;
  } on FormatException {
    onError('Escribe una cantidad válida.');
    return null;
  }
}

int? _parsePositiveInt(
  String text, {
  required int max,
  required String fieldError,
  required void Function(String) onError,
}) {
  final value = int.tryParse(text.trim());
  if (value == null || value <= 0 || value > max) {
    onError(fieldError);
    return null;
  }
  return value;
}

final class _CookInput {
  const _CookInput(this.batches, this.date, this.location);

  final int batches;
  final DateTime date;
  final BatchLocation location;
}

final class _CookPlanDialog extends StatefulWidget {
  const _CookPlanDialog({required this.recipe, required this.maxBatches});

  final Recipe recipe;
  final int maxBatches;

  @override
  State<_CookPlanDialog> createState() => _CookPlanDialogState();
}

final class _CookPlanDialogState extends State<_CookPlanDialog> {
  final _batches = TextEditingController(text: '1');
  final _date = TextEditingController(text: _todayIso());
  BatchLocation _location = BatchLocation.fridge;
  String? _error;

  @override
  void dispose() {
    _batches.dispose();
    _date.dispose();
    super.dispose();
  }

  void _submit() {
    final batches = _parsePositiveInt(
      _batches.text,
      max: widget.maxBatches,
      fieldError: 'Cantidad entre 1 y ${widget.maxBatches}.',
      onError: (message) => setState(() => _error = message),
    );
    if (batches == null) return;
    final date = _parseDate(
      _date.text,
      (message) => setState(() => _error = message),
    );
    if (date == null) return;
    Navigator.pop(context, _CookInput(batches, date, _location));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text('Cocinar ${widget.recipe.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Lotes en plan: ${widget.maxBatches} · '
            'Porciones por lote: ${widget.recipe.baseServings}. '
            'Las porciones se calculan con la receta; no se inventan gramos.',
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('cook_batches'),
            controller: _batches,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Lotes a cocinar'),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('cook_date'),
            controller: _date,
            decoration: const InputDecoration(labelText: 'Fecha (AAAA-MM-DD)'),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<BatchLocation>(
            key: const ValueKey('cook_location'),
            initialValue: _location,
            decoration: const InputDecoration(labelText: 'Ubicación'),
            items: [
              for (final location in BatchLocation.values)
                DropdownMenuItem(value: location, child: Text(location.label)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _location = value);
            },
          ),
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
        FilledButton(onPressed: _submit, child: const Text('Cocinar lote')),
      ],
    );
  }
}

final class _AssignInput {
  const _AssignInput(this.date, this.portions, this.mealLabel, this.diners);

  final DateTime date;
  final Decimal portions;
  final String? mealLabel;
  final int? diners;
}

final class _AssignDialog extends StatefulWidget {
  const _AssignDialog({
    required this.batchId,
    required this.available,
    this.initialDiners,
  });

  final int batchId;
  final Decimal available;
  final int? initialDiners;

  @override
  State<_AssignDialog> createState() => _AssignDialogState();
}

final class _AssignDialogState extends State<_AssignDialog> {
  final _portions = TextEditingController(text: '1');
  final _date = TextEditingController(text: _todayIso());
  final _label = TextEditingController();
  late final _diners = TextEditingController(
    text: widget.initialDiners?.toString() ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _portions.dispose();
    _date.dispose();
    _label.dispose();
    _diners.dispose();
    super.dispose();
  }

  void _submit() {
    final portions = _parsePortions(
      _portions.text,
      widget.available,
      (message) => setState(() => _error = message),
    );
    if (portions == null) return;
    final date = _parseDate(
      _date.text,
      (message) => setState(() => _error = message),
    );
    if (date == null) return;
    int? diners;
    final dinersText = _diners.text.trim();
    if (dinersText.isNotEmpty) {
      diners = int.tryParse(dinersText);
      if (diners == null || diners <= 0) {
        setState(() => _error = 'Comensales debe ser un número positivo.');
        return;
      }
    }
    final labelText = _label.text.trim();
    Navigator.pop(
      context,
      _AssignInput(
        date,
        portions,
        labelText.isEmpty ? null : labelText,
        diners,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Asignar porciones'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Disponible: ${_portionsLabel(widget.available)}'),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('assign_portions'),
            controller: _portions,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Porciones'),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('assign_date'),
            controller: _date,
            decoration: const InputDecoration(labelText: 'Fecha (AAAA-MM-DD)'),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('assign_label'),
            controller: _label,
            decoration: const InputDecoration(
              labelText: 'Etiqueta de comida (opcional)',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('assign_diners'),
            controller: _diners,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Comensales (opcional)',
            ),
          ),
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
        FilledButton(
          onPressed: _submit,
          child: const Text('Guardar asignación'),
        ),
      ],
    );
  }
}

final class _PortionInput {
  const _PortionInput(this.date, this.portions);

  final DateTime date;
  final Decimal portions;
}

final class _PortionDialog extends StatefulWidget {
  const _PortionDialog({
    required this.title,
    required this.confirmLabel,
    required this.keyPrefix,
    required this.available,
  });

  final String title;
  final String confirmLabel;
  final String keyPrefix;
  final Decimal available;

  @override
  State<_PortionDialog> createState() => _PortionDialogState();
}

final class _PortionDialogState extends State<_PortionDialog> {
  final _portions = TextEditingController(text: '1');
  final _date = TextEditingController(text: _todayIso());
  String? _error;

  @override
  void dispose() {
    _portions.dispose();
    _date.dispose();
    super.dispose();
  }

  void _submit() {
    final portions = _parsePortions(
      _portions.text,
      widget.available,
      (message) => setState(() => _error = message),
    );
    if (portions == null) return;
    final date = _parseDate(
      _date.text,
      (message) => setState(() => _error = message),
    );
    if (date == null) return;
    Navigator.pop(context, _PortionInput(date, portions));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Disponible: ${_portionsLabel(widget.available)}'),
          const SizedBox(height: 8),
          TextField(
            key: ValueKey('${widget.keyPrefix}_portions'),
            controller: _portions,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Porciones'),
          ),
          const SizedBox(height: 8),
          TextField(
            key: ValueKey('${widget.keyPrefix}_date'),
            controller: _date,
            decoration: const InputDecoration(labelText: 'Fecha (AAAA-MM-DD)'),
          ),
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
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}

final class _TransferInput {
  const _TransferInput(this.date, this.location);

  final DateTime date;
  final BatchLocation location;
}

final class _TransferDialog extends StatefulWidget {
  const _TransferDialog({required this.batch});

  final PreparedBatch batch;

  @override
  State<_TransferDialog> createState() => _TransferDialogState();
}

final class _TransferDialogState extends State<_TransferDialog> {
  final _date = TextEditingController(text: _todayIso());
  late BatchLocation _location = BatchLocation.values.firstWhere(
    (location) => location != widget.batch.location,
  );
  String? _error;

  @override
  void dispose() {
    _date.dispose();
    super.dispose();
  }

  void _submit() {
    final date = _parseDate(
      _date.text,
      (message) => setState(() => _error = message),
    );
    if (date == null) return;
    Navigator.pop(context, _TransferInput(date, _location));
  }

  @override
  Widget build(BuildContext context) {
    final targets = BatchLocation.values
        .where((location) => location != widget.batch.location)
        .toList();
    return AlertDialog(
      scrollable: true,
      title: const Text('Trasladar lote'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Ubicación actual: ${widget.batch.location.label}'),
          const SizedBox(height: 8),
          DropdownButtonFormField<BatchLocation>(
            key: const ValueKey('transfer_location'),
            initialValue: _location,
            decoration: const InputDecoration(labelText: 'Nueva ubicación'),
            items: [
              for (final location in targets)
                DropdownMenuItem(value: location, child: Text(location.label)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _location = value);
            },
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('transfer_date'),
            controller: _date,
            decoration: const InputDecoration(labelText: 'Fecha (AAAA-MM-DD)'),
          ),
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
        FilledButton(onPressed: _submit, child: const Text('Trasladar')),
      ],
    );
  }
}

final class _ReuseInput {
  const _ReuseInput(
    this.recipe,
    this.batches,
    this.date,
    this.location,
    this.portions,
  );

  final Recipe recipe;
  final int batches;
  final DateTime date;
  final BatchLocation location;
  final Decimal portions;
}

final class _ReuseDialog extends StatefulWidget {
  const _ReuseDialog({
    required this.sourceBatch,
    required this.available,
    required this.recipes,
  });

  final PreparedBatch sourceBatch;
  final Decimal available;
  final List<Recipe> recipes;

  @override
  State<_ReuseDialog> createState() => _ReuseDialogState();
}

final class _ReuseDialogState extends State<_ReuseDialog> {
  late Recipe _recipe = widget.recipes.first;
  final _batches = TextEditingController(text: '1');
  final _date = TextEditingController(text: _todayIso());
  late final TextEditingController _portions = TextEditingController(
    text: widget.available.toString(),
  );
  BatchLocation _location = BatchLocation.fridge;
  String? _error;

  @override
  void dispose() {
    _batches.dispose();
    _date.dispose();
    _portions.dispose();
    super.dispose();
  }

  void _submit() {
    final portions = _parsePortions(
      _portions.text,
      widget.available,
      (message) => setState(() => _error = message),
    );
    if (portions == null) return;
    final batches = _parsePositiveInt(
      _batches.text,
      max: 1000,
      fieldError: 'Escribe una cantidad de lotes mayor a cero.',
      onError: (message) => setState(() => _error = message),
    );
    if (batches == null) return;
    final date = _parseDate(
      _date.text,
      (message) => setState(() => _error = message),
    );
    if (date == null) return;
    Navigator.pop(
      context,
      _ReuseInput(_recipe, batches, date, _location, portions),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text('Reutilizar sobrante del lote #${widget.sourceBatch.id}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Disponible: ${_portionsLabel(widget.available)}. El lote nuevo '
            'descuenta estas porciones y los insumos adicionales de la receta.',
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('reuse_portions'),
            controller: _portions,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Porciones del sobrante a reutilizar',
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<Recipe>(
            key: const ValueKey('reuse_recipe'),
            initialValue: _recipe,
            decoration: const InputDecoration(labelText: 'Receta nueva'),
            items: [
              for (final recipe in widget.recipes)
                DropdownMenuItem(value: recipe, child: Text(recipe.name)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _recipe = value);
            },
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('reuse_batches'),
            controller: _batches,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Lotes de la receta'),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('reuse_date'),
            controller: _date,
            decoration: const InputDecoration(labelText: 'Fecha (AAAA-MM-DD)'),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<BatchLocation>(
            key: const ValueKey('reuse_location'),
            initialValue: _location,
            decoration: const InputDecoration(labelText: 'Ubicación'),
            items: [
              for (final location in BatchLocation.values)
                DropdownMenuItem(value: location, child: Text(location.label)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _location = value);
            },
          ),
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
        FilledButton(
          onPressed: _submit,
          child: const Text('Crear lote reutilizado'),
        ),
      ],
    );
  }
}

final class _EditAssignmentInput {
  const _EditAssignmentInput(this.date, this.mealLabel);

  final DateTime date;
  final String? mealLabel;
}

final class _EditAssignmentDialog extends StatefulWidget {
  const _EditAssignmentDialog({required this.assignment});

  final MealAssignment assignment;

  @override
  State<_EditAssignmentDialog> createState() => _EditAssignmentDialogState();
}

final class _EditAssignmentDialogState extends State<_EditAssignmentDialog> {
  late final _date = TextEditingController(
    text: formatIsoDate(widget.assignment.date),
  );
  late final _label = TextEditingController(
    text: widget.assignment.mealLabel ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _date.dispose();
    _label.dispose();
    super.dispose();
  }

  void _submit() {
    final date = _parseDate(
      _date.text,
      (message) => setState(() => _error = message),
    );
    if (date == null) return;
    final label = _label.text.trim();
    Navigator.pop(
      context,
      _EditAssignmentInput(date, label.isEmpty ? null : label),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Editar asignación'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('edit_assignment_date'),
            controller: _date,
            decoration: const InputDecoration(labelText: 'Fecha (AAAA-MM-DD)'),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('edit_assignment_label'),
            controller: _label,
            decoration: const InputDecoration(labelText: 'Etiqueta de comida'),
          ),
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
        FilledButton(onPressed: _submit, child: const Text('Guardar cambios')),
      ],
    );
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
      scrollable: true,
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
