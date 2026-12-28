import 'package:despensa_optimizer/despensa_optimizer.dart';
import 'package:despensa_semanal/application/user_data_providers.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/presentation/formatting.dart';
import 'package:despensa_semanal/presentation/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

final class OptimizerSection extends ConsumerStatefulWidget {
  const OptimizerSection({
    super.key,
    required this.ingredients,
    required this.recipes,
    required this.snapshot,
    required this.leftoverRecipeIds,
  });

  final Map<String, Ingredient> ingredients;
  final Map<String, Recipe> recipes;
  final UserDataSnapshot snapshot;
  final Set<String> leftoverRecipeIds;

  @override
  ConsumerState<OptimizerSection> createState() => _OptimizerSectionState();
}

final class _OptimizerSectionState extends ConsumerState<OptimizerSection> {
  final Set<String> _dismissed = {};
  String? _planSignature;

  String _signature(Map<String, int> plan) {
    final ids = plan.keys.toList()..sort();
    return [for (final id in ids) '$id=${plan[id]}'].join('|');
  }

  @override
  void didUpdateWidget(covariant OptimizerSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextSignature = _signature(widget.snapshot.planBatches);
    if (_planSignature != null && _planSignature != nextSignature) {
      _dismissed.clear();
    }
    _planSignature = nextSignature;
  }

  @override
  Widget build(BuildContext context) {
    _planSignature = _signature(widget.snapshot.planBatches);
    final result = optimizeOfflinePlan(
      recipes: widget.recipes,
      ingredients: widget.ingredients,
      planBatches: widget.snapshot.planBatches,
      movements: widget.snapshot.movements,
      prices: widget.snapshot.prices,
      presentations: widget.snapshot.presentations,
      budgetMxn: widget.snapshot.budgetMxn,
      preferences: widget.snapshot.preferences,
      leftoverRecipeIds: widget.leftoverRecipeIds,
    );
    final proposals = [
      for (final proposal in result.proposals)
        if (!_dismissed.contains(proposal.id)) proposal,
    ];
    final preferences = widget.snapshot.preferences;
    return Card(
      key: const ValueKey('optimizer_section'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Optimizador offline',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Propone cambios explicables según tus prioridades. Tu plan no '
              'cambia hasta que confirmas una propuesta.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Prioridades: '
              '${preferences.priorityOrder.map(optimizationPriorityLabel).join(' → ')}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (preferences.vetoedIngredientIds.isNotEmpty)
              Text(
                'Vetados: ${_vetoedLabel(preferences.vetoedIngredientIds)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const SizedBox(height: AppSpacing.sm),
            Container(
              key: const ValueKey('optimizer_current_metrics'),
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _metricsText('Plan actual', result.currentMetrics),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (proposals.isEmpty)
              const Text(
                'No hay cambios que mejoren tus prioridades con los datos '
                'actuales. Si faltan precios o tiempos, no se usan para '
                'decidir.',
                key: ValueKey('optimizer_no_proposals'),
              )
            else
              for (final proposal in proposals)
                _ProposalCard(
                  proposal: proposal,
                  recipes: widget.recipes,
                  onDiscard: () =>
                      setState(() => _dismissed.add(proposal.id)),
                  onAccept: () => _confirmAndApply(context, proposal),
                ),
          ],
        ),
      ),
    );
  }

  String _vetoedLabel(Set<String> ids) {
    final names = [
      for (final id in ids) widget.ingredients[id]?.name ?? id,
    ]..sort();
    return names.join(', ');
  }

  Future<void> _confirmAndApply(
    BuildContext context,
    OptimizationProposal proposal,
  ) async {
    final action = _actionText(proposal, widget.recipes);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('optimizer_confirm_dialog'),
        scrollable: true,
        title: const Text('¿Aplicar cambio al plan?'),
        content: Text(
          '$action.\n\n'
          'Antes: ${_metricsText('', proposal.before).replaceFirst(':', '')}\n'
          'Después: ${_metricsText('', proposal.after).replaceFirst(':', '')}',
        ),
        actions: [
          TextButton(
            key: const ValueKey('optimizer_cancel_apply'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const ValueKey('optimizer_confirm_apply'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) {
      return;
    }
    try {
      await ref
          .read(userDataProvider.notifier)
          .replacePlan(proposal.proposedPlan);
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cambio aplicado al plan.')),
      );
    } on Object catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo aplicar el cambio: $error')),
      );
    }
  }
}

final class _ProposalCard extends StatelessWidget {
  const _ProposalCard({
    required this.proposal,
    required this.recipes,
    required this.onDiscard,
    required this.onAccept,
  });

  final OptimizationProposal proposal;
  final Map<String, Recipe> recipes;
  final VoidCallback onDiscard;
  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) {
    final action = _actionText(proposal, recipes);
    final improved = proposal.improvedPriorities
        .map(optimizationPriorityLabel)
        .join(', ');
    final unknown = proposal.unknownPriorities
        .map(optimizationPriorityLabel)
        .join(', ');
    return Card(
      key: ValueKey('optimizer_proposal_${proposal.id}'),
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              action,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              _metricsText('Antes', proposal.before),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Text(
              _metricsText('Después', proposal.after),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Text(
              'Mejora: $improved. Decide: '
              '${optimizationPriorityLabel(proposal.decidingPriority)}.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (proposal.unknownPriorities.isNotEmpty)
              Text(
                'Sin datos suficientes para comparar: $unknown. '
                'No se usa para decidir.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: ValueKey('optimizer_discard_${proposal.id}'),
                    onPressed: onDiscard,
                    child: const Text('Descartar'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: ValueKey('optimizer_accept_${proposal.id}'),
                    onPressed: onAccept,
                    child: const Text('Aceptar'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _actionText(
  OptimizationProposal proposal,
  Map<String, Recipe> recipes,
) {
  final toName =
      recipes[proposal.toRecipeId]?.name ?? proposal.toRecipeId;
  final batches = proposal.movedBatches == 1
      ? '1 lote'
      : '${proposal.movedBatches} lotes';
  final fromId = proposal.fromRecipeId;
  if (fromId == null) {
    return 'Añade $batches de $toName';
  }
  final fromName = recipes[fromId]?.name ?? fromId;
  return 'Sustituye $batches de $fromName por $batches de $toName';
}

String _metricsText(String label, PlanMetrics metrics) {
  final missingPriceLabel = metrics.missingPriceCount == 1
      ? 'falta 1 precio'
      : 'faltan ${metrics.missingPriceCount} precios';
  final cost = metrics.isCostPartial
      ? 'Costo parcial ${optimizerMoneyLabel(metrics.costMxn)} '
            '($missingPriceLabel)'
      : 'Costo ${optimizerMoneyLabel(metrics.costMxn)}';
  final active = metrics.activeMinutes == null
      ? 'Tiempo activo sin datos'
      : 'Tiempo activo ${metrics.activeMinutes} min';
  final total = metrics.totalMinutes == null
      ? 'Tiempo total sin datos'
      : 'Tiempo total ${metrics.totalMinutes} min';
  final prefix = label.isEmpty ? '' : '$label: ';
  return '$prefix$cost · Por comprar ${metrics.ingredientsToBuyCount} · '
      'Inventario usado ${metrics.inventoryUsedCount} '
      '(cubiertos ${metrics.inventoryCoveredCount}) · '
      'Sobrantes ${metrics.leftoverMatchCount} · $active · $total';
}
