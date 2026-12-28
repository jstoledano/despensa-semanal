import 'package:despensa_semanal/application/user_data_providers.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/presentation/cartera/cartera_labels.dart';
import 'package:despensa_semanal/presentation/formatting.dart';
import 'package:despensa_semanal/presentation/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

enum CarteraAvailabilityFilter { calculable, pending }

final class CarteraSection extends ConsumerStatefulWidget {
  const CarteraSection({
    super.key,
    required this.ingredients,
    required this.recipes,
    required this.planBatches,
    required this.onAddToPlan,
  });

  final Map<String, Ingredient> ingredients;
  final Map<String, Recipe> recipes;
  final Map<String, int> planBatches;
  final Future<void> Function(Recipe recipe) onAddToPlan;

  @override
  ConsumerState<CarteraSection> createState() => _CarteraSectionState();
}

final class _CarteraSectionState extends ConsumerState<CarteraSection> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  DocumentaryEntityKind? _kindFilter;
  CarteraAvailabilityFilter? _availabilityFilter;
  String? _selectedEntityId;
  DocumentaryCatalog? _indexedCatalog;
  Map<String, DocumentaryEntity> _entitiesById = const {};
  Map<String, String> _searchByEntity = const {};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _ensureIndex(DocumentaryCatalog catalog) {
    if (identical(_indexedCatalog, catalog)) {
      return;
    }
    _indexedCatalog = catalog;
    _entitiesById = {
      for (final entity in catalog.entities) entity.entityId: entity,
    };
    _searchByEntity = {
      for (final entity in catalog.entities)
        entity.entityId: foldDocumentarySearchText(
          [
            entity.name,
            ...entity.aliases,
            ...entity.sourceLabels,
            ...entity.sourceVariants,
            for (final variant in entity.recipeVariants) ...[
              variant.title,
              variant.sourceTitle,
              for (final item in variant.items) item.label,
            ],
          ].join('\n'),
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final catalogAsync = ref.watch(documentaryCatalogProvider);
    if (catalogAsync.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('No se pudo abrir la cartera.'),
              const SizedBox(height: 8),
              TextButton(
                key: const ValueKey('cartera_retry'),
                onPressed: () => ref.invalidate(documentaryCatalogProvider),
                child: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }
    final catalog = catalogAsync.value;
    if (catalog == null) {
      return const Center(child: CircularProgressIndicator());
    }
    _ensureIndex(catalog);
    final selectedId = _selectedEntityId;
    final selected = selectedId == null ? null : _entitiesById[selectedId];
    if (selected != null) {
      return _buildDetail(context, selected);
    }
    return _buildList(context, catalog);
  }

  Widget _buildList(BuildContext context, DocumentaryCatalog catalog) {
    final terms = foldDocumentarySearchText(_query)
        .split(RegExp(r'\s+'))
        .where((term) => term.isNotEmpty)
        .toList();
    final filtered = <DocumentaryEntity>[];
    for (final entity in catalog.entities) {
      if (_kindFilter != null && entity.kind != _kindFilter) {
        continue;
      }
      final calculable = isDocumentaryEntityCalculable(entity);
      if (_availabilityFilter == CarteraAvailabilityFilter.calculable &&
          !calculable) {
        continue;
      }
      if (_availabilityFilter == CarteraAvailabilityFilter.pending &&
          calculable) {
        continue;
      }
      if (terms.isNotEmpty) {
        final searchText = _searchByEntity[entity.entityId] ?? '';
        if (!terms.every(searchText.contains)) {
          continue;
        }
      }
      filtered.add(entity);
    }
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            key: const ValueKey('cartera_search'),
            controller: _searchController,
            onChanged: (value) => setState(() {
              _query = value.trim();
            }),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Buscar por nombre o alias',
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      key: const ValueKey('cartera_clear_search'),
                      tooltip: 'Limpiar búsqueda',
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                      icon: const Icon(Icons.close),
                    ),
            ),
          ),
        ),
        _chipRow(context, [
          _filterChip(
            key: const ValueKey('cartera_filter_kind_all'),
            label: 'Todos',
            selected: _kindFilter == null,
            onSelected: () => setState(() => _kindFilter = null),
          ),
          for (final kind in DocumentaryEntityKind.values)
            _filterChip(
              key: ValueKey('cartera_filter_kind_${kind.code}'),
              label: documentaryKindFilterLabel(kind),
              selected: _kindFilter == kind,
              onSelected: () => setState(() => _kindFilter = kind),
            ),
        ]),
        _chipRow(context, [
          _filterChip(
            key: const ValueKey('cartera_filter_availability_all'),
            label: 'Todas',
            selected: _availabilityFilter == null,
            onSelected: () => setState(() => _availabilityFilter = null),
          ),
          _filterChip(
            key: const ValueKey('cartera_filter_availability_calculable'),
            label: 'Calculables',
            selected:
                _availabilityFilter == CarteraAvailabilityFilter.calculable,
            onSelected: () => setState(
              () => _availabilityFilter = CarteraAvailabilityFilter.calculable,
            ),
          ),
          _filterChip(
            key: const ValueKey('cartera_filter_availability_pending'),
            label: 'Pendientes',
            selected: _availabilityFilter == CarteraAvailabilityFilter.pending,
            onSelected: () => setState(
              () => _availabilityFilter = CarteraAvailabilityFilter.pending,
            ),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            'Mostrando ${filtered.length} de ${catalog.entityCount} fichas',
            key: const ValueKey('cartera_result_count'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No hay fichas que coincidan con tu búsqueda.'),
                  ),
                )
              : ListView.builder(
                  key: const PageStorageKey('cartera_list'),
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final entity = filtered[index];
                    return _CarteraCard(
                      key: ValueKey('cartera_card_${entity.entityId}'),
                      entity: entity,
                      inPlan: entity.appIds.any(
                        (id) => (widget.planBatches[id] ?? 0) > 0,
                      ),
                      onTap: () => setState(() {
                        _selectedEntityId = entity.entityId;
                        FocusScope.of(context).unfocus();
                      }),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _chipRow(BuildContext context, List<Widget> chips) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          for (var index = 0; index < chips.length; index++) ...[
            if (index > 0) const SizedBox(width: 8),
            chips[index],
          ],
        ],
      ),
    );
  }

  Widget _filterChip({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    return ChoiceChip(
      key: key,
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }

  Widget _buildDetail(BuildContext context, DocumentaryEntity entity) {
    final pages = documentaryEntityPagesLabel(entity);
    final entityPending = _pendingReasons(entity.pending, entity.name);
    final calculable = isDocumentaryEntityCalculable(entity);
    final statusColor = _reviewStatusColor(entity.reviewStatus);
    final children = <Widget>[
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('cartera_detail_back'),
          onPressed: () => setState(() => _selectedEntityId = null),
          icon: const Icon(Icons.arrow_back),
          label: const Text('Volver a la lista'),
        ),
      ),
      const SizedBox(height: 4),
      Text(
        entity.name,
        style: Theme.of(context).textTheme.headlineSmall
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          _InfoChip(
            label: documentaryKindLabel(entity.kind),
            color: AppColors.blueGreen,
          ),
          _InfoChip(
            label:
                'Estado documental: '
                '${documentaryReviewStatusLabel(entity.reviewStatus)}',
            color: statusColor,
          ),
          if (entity.hasOperationalRecipe)
            const _InfoChip(
              label: 'Con versión calculable',
              color: AppColors.green,
            )
          else if (entity.appKind != null)
            const _InfoChip(
              label: 'Disponible en la app',
              color: AppColors.green,
            )
          else
            const _InfoChip(
              label: 'Sin versión calculable',
              color: AppColors.terracotta,
            ),
        ],
      ),
      if (entity.aliases.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text(
          'También conocido como: ${entity.aliases.join(', ')}',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
      if (pages.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
          'Páginas en la guía: $pages',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
      if (entity.quantities.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text(
          'Cantidades originales',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        for (var index = 0; index < entity.quantities.length; index++)
          _QuantityLine(
            key: ValueKey('cartera_quantity_${entity.entityId}_$index'),
            text: documentaryOriginalQuantityText(
              kind: entity.quantities[index].kind,
              raw: entity.quantities[index].raw,
              amountFraction: entity.quantities[index].amountFraction,
              unit: entity.quantities[index].unit,
              sharedComponent: entity.quantities[index].sharedComponent,
            ),
          ),
      ],
      if (entityPending.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text(
          'Motivos pendientes',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        for (final reason in entityPending) _BulletLine(text: reason),
      ],
      if (entity.recipeVariants.isNotEmpty) ...[
        const SizedBox(height: 18),
        Text(
          'Versiones documentadas',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        for (var index = 0; index < entity.recipeVariants.length; index++) ...[
          if (index > 0) const SizedBox(height: 10),
          _VariantCard(
            key: ValueKey('cartera_variant_${entity.entityId}_$index'),
            entityName: entity.name,
            variant: entity.recipeVariants[index],
            recipe: _recipeForVariant(entity.recipeVariants[index]),
            onAddToPlan: widget.onAddToPlan,
            onOpenRecipe: (recipe) => _showRecipePreview(context, recipe),
            inPlanFor: (recipeId) => (widget.planBatches[recipeId] ?? 0) > 0,
          ),
        ],
      ] else if (!calculable) ...[
        const SizedBox(height: 18),
        const Text('Sin versión calculable; no se puede añadir al plan.'),
      ],
      const SizedBox(height: 24),
    ];
    return SingleChildScrollView(
      key: PageStorageKey('cartera_detail_${entity.entityId}'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Recipe? _recipeForVariant(DocumentaryRecipeVariant variant) {
    final appRecipeId = variant.appRecipeId;
    if (appRecipeId == null) {
      return null;
    }
    return widget.recipes[appRecipeId];
  }

  Future<void> _showRecipePreview(BuildContext context, Recipe recipe) {
    final batches = widget.planBatches[recipe.id] ?? 0;
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        key: ValueKey('cartera_recipe_dialog_${recipe.id}'),
        scrollable: true,
        title: Text(recipe.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Versión calculable del catálogo de la app.'),
            const SizedBox(height: 4),
            Text('${servingCountLabel(recipe.baseServings)} por lote'),
            const SizedBox(height: 12),
            const Text(
              'Ingredientes',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            for (final item in recipe.ingredients)
              Builder(
                builder: (context) {
                  final ingredient = widget.ingredients[item.ingredientId];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            ingredient?.name ?? 'Ingrediente sin datos',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          ingredient == null
                              ? '${item.quantity.amount}'
                              : quantityLabel(ingredient, item.quantity.amount),
                          textAlign: TextAlign.end,
                        ),
                      ],
                    ),
                  );
                },
              ),
            const Divider(),
            const SizedBox(height: 8),
            Text(recipe.instructions),
            if (batches > 0) ...[
              const SizedBox(height: 10),
              Text(
                'En tu plan: ${servingCountLabel(batches * recipe.baseServings)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }
}

List<String> _pendingReasons(List<String> pending, String entityName) {
  final seen = <String>{};
  final result = <String>[];
  for (final raw in pending) {
    final label = documentaryPendingReasonLabel(raw, entityName: entityName);
    if (label.isNotEmpty && seen.add(label)) {
      result.add(label);
    }
  }
  return result;
}

Color _reviewStatusColor(DocumentaryReviewStatus status) => switch (status) {
  DocumentaryReviewStatus.approved => AppColors.green,
  DocumentaryReviewStatus.pendingReview => AppColors.ochre,
  DocumentaryReviewStatus.documentaryOnly => AppColors.terracotta,
};

Color _variantStatusColor(DocumentaryVariantStatus status) => switch (status) {
  DocumentaryVariantStatus.approved => AppColors.green,
  DocumentaryVariantStatus.operational => AppColors.blueGreen,
  DocumentaryVariantStatus.pending => AppColors.terracotta,
};

final class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

final class _CarteraCard extends StatelessWidget {
  const _CarteraCard({
    super.key,
    required this.entity,
    required this.inPlan,
    required this.onTap,
  });

  final DocumentaryEntity entity;
  final bool inPlan;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pages = documentaryShortPagesLabel(entity);
    final statusColor = _reviewStatusColor(entity.reviewStatus);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      entity.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 5,
                children: [
                  _InfoChip(
                    label: documentaryKindLabel(entity.kind),
                    color: AppColors.blueGreen,
                  ),
                  _InfoChip(
                    label: documentaryReviewStatusLabel(entity.reviewStatus),
                    color: statusColor,
                  ),
                  if (entity.hasOperationalRecipe)
                    const _InfoChip(
                      label: 'Versión calculable',
                      color: AppColors.green,
                    )
                  else if (entity.appKind != null)
                    const _InfoChip(
                      label: 'Disponible en la app',
                      color: AppColors.green,
                    ),
                  if (inPlan)
                    const _InfoChip(
                      label: 'En el plan',
                      color: AppColors.terracotta,
                    ),
                ],
              ),
              if (entity.aliases.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'También: ${entity.aliases.join(', ')}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (pages.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(pages, style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

final class _VariantCard extends StatelessWidget {
  const _VariantCard({
    super.key,
    required this.entityName,
    required this.variant,
    required this.recipe,
    required this.onAddToPlan,
    required this.onOpenRecipe,
    required this.inPlanFor,
  });

  final String entityName;
  final DocumentaryRecipeVariant variant;
  final Recipe? recipe;
  final Future<void> Function(Recipe recipe) onAddToPlan;
  final ValueChanged<Recipe> onOpenRecipe;
  final bool Function(String recipeId) inPlanFor;

  @override
  Widget build(BuildContext context) {
    final blockLines = documentaryVariantBlockLines(variant);
    final pending = _pendingReasons(variant.pending, entityName);
    final linkedRecipe = variant.hasOperationalRecipe ? recipe : null;
    final inPlan = linkedRecipe != null && inPlanFor(linkedRecipe.id);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.creamSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                variant.title,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              _InfoChip(
                label: documentaryVariantStatusLabel(variant.status),
                color: _variantStatusColor(variant.status),
              ),
            ],
          ),
          if (variant.sourceTitle != variant.title) ...[
            const SizedBox(height: 4),
            Text(
              'Título en la guía: ${variant.sourceTitle}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (blockLines.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final line in blockLines)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.book_outlined,
                        size: 15,
                        color: AppColors.mutedInk,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        line,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (variant.items.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text(
              'Cantidades originales',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            const SizedBox(height: 4),
            for (final item in variant.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Text(item.label)),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        documentaryOriginalQuantityText(
                          kind: item.kind,
                          raw: item.raw,
                          amountFraction: item.amountFraction,
                          unit: item.unit,
                        ),
                        textAlign: TextAlign.end,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (pending.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text(
              'Motivos pendientes',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            const SizedBox(height: 4),
            for (final reason in pending) _BulletLine(text: reason),
          ],
          const SizedBox(height: 10),
          if (linkedRecipe != null)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: ValueKey('cartera_open_recipe_${linkedRecipe.id}'),
                  onPressed: () => onOpenRecipe(linkedRecipe),
                  icon: const Icon(Icons.menu_book_outlined, size: 18),
                  label: const Text('Abrir'),
                ),
                FilledButton.icon(
                  key: ValueKey('cartera_add_plan_${linkedRecipe.id}'),
                  onPressed: inPlan ? null : () => onAddToPlan(linkedRecipe),
                  icon: Icon(
                    inPlan ? Icons.check_circle_outline : Icons.add,
                    size: 18,
                  ),
                  label: Text(inPlan ? 'Ya está en el plan' : 'Añadir al plan'),
                ),
              ],
            )
          else
            Text(
              variant.hasOperationalRecipe
                  ? 'La receta vinculada no está disponible en el catálogo.'
                  : 'Sin versión calculable; no se puede añadir al plan.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}

final class _QuantityLine extends StatelessWidget {
  const _QuantityLine({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Icon(Icons.circle, size: 5, color: AppColors.mutedInk),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

final class _BulletLine extends StatelessWidget {
  const _BulletLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Icon(Icons.circle, size: 5, color: AppColors.ochre),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
