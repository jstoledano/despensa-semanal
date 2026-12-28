import 'optimization_priority.dart';
import 'plan_metrics.dart';

typedef PlanEvaluator = PlanMetrics Function(Map<String, int> plan);

final class OptimizerRecipeOption {
  OptimizerRecipeOption({
    required this.recipeId,
    required Iterable<String> ingredientIds,
  }) : ingredientIds = Set.unmodifiable(ingredientIds);

  final String recipeId;
  final Set<String> ingredientIds;
}

final class OptimizationProposal {
  OptimizationProposal({
    required this.id,
    required this.fromRecipeId,
    required this.toRecipeId,
    required this.movedBatches,
    required Map<String, int> proposedPlan,
    required this.before,
    required this.after,
    required this.decidingPriority,
    required Iterable<OptimizationPriority> improvedPriorities,
    required Iterable<OptimizationPriority> unknownPriorities,
  }) : proposedPlan = Map.unmodifiable(proposedPlan),
       improvedPriorities = List.unmodifiable(improvedPriorities),
       unknownPriorities = List.unmodifiable(unknownPriorities);

  final String id;
  final String? fromRecipeId;
  final String toRecipeId;
  final int movedBatches;
  final Map<String, int> proposedPlan;
  final PlanMetrics before;
  final PlanMetrics after;
  final OptimizationPriority decidingPriority;
  final List<OptimizationPriority> improvedPriorities;
  final List<OptimizationPriority> unknownPriorities;
}

final class OptimizationResult {
  OptimizationResult({
    required this.currentMetrics,
    required Iterable<OptimizationProposal> proposals,
    required this.evaluatedCandidates,
    required this.truncated,
  }) : proposals = List.unmodifiable(proposals);

  final PlanMetrics currentMetrics;
  final List<OptimizationProposal> proposals;
  final int evaluatedCandidates;
  final bool truncated;
}

class PlanOptimizer {
  PlanOptimizer({this.maxProposals = 3, this.maxEvaluations = 250}) {
    if (maxProposals <= 0) {
      throw ArgumentError.value(maxProposals, 'max_proposals', 'must be > 0');
    }
    if (maxEvaluations <= 0) {
      throw ArgumentError.value(
        maxEvaluations,
        'max_evaluations',
        'must be > 0',
      );
    }
  }

  final int maxProposals;
  final int maxEvaluations;

  OptimizationResult optimize({
    required Map<String, int> currentPlan,
    required Iterable<OptimizerRecipeOption> options,
    required PlanEvaluator evaluate,
    Iterable<OptimizationPriority> priorityOrder =
        defaultOptimizationPriorities,
    Iterable<String> vetoedIngredientIds = const [],
  }) {
    final order = OptimizationPriority.normalizeOrder(priorityOrder);
    final vetoed = vetoedIngredientIds.toSet();
    final current = _normalizePlan(currentPlan);
    final before = evaluate(Map.unmodifiable(current));

    final sortedOptions = [...options]
      ..sort((a, b) => a.recipeId.compareTo(b.recipeId));
    final allowed = [
      for (final option in sortedOptions)
        if (!option.ingredientIds.any(vetoed.contains)) option,
    ];

    final drafts = <_CandidateDraft>[];
    if (current.isEmpty) {
      for (final option in allowed) {
        drafts.add(
          _CandidateDraft(
            fromRecipeId: null,
            toRecipeId: option.recipeId,
            plan: {option.recipeId: 1},
          ),
        );
      }
    } else {
      final currentIds = current.keys.toList()..sort();
      for (final fromId in currentIds) {
        final batches = current[fromId]!;
        for (final option in allowed) {
          if (option.recipeId == fromId) {
            continue;
          }
          final next = Map<String, int>.from(current);
          if (batches == 1) {
            next.remove(fromId);
          } else {
            next[fromId] = batches - 1;
          }
          next[option.recipeId] = (next[option.recipeId] ?? 0) + 1;
          drafts.add(
            _CandidateDraft(
              fromRecipeId: fromId,
              toRecipeId: option.recipeId,
              plan: _normalizePlan(next),
            ),
          );
        }
      }
    }

    final seen = <String>{};
    final unique = <_CandidateDraft>[];
    for (final draft in drafts) {
      if (seen.add(_planKey(draft.plan))) {
        unique.add(draft);
      }
    }
    final truncated = unique.length > maxEvaluations;
    final bounded = truncated ? unique.take(maxEvaluations) : unique;

    final accepted = <OptimizationProposal>[];
    var evaluated = 0;
    for (final draft in bounded) {
      final after = evaluate(Map.unmodifiable(draft.plan));
      evaluated++;
      final decision = _decide(order, after, before);
      if (!decision.accepted) {
        continue;
      }
      final improved = <OptimizationPriority>[];
      final unknown = <OptimizationPriority>[];
      for (final priority in order) {
        final outcome = _comparePriority(priority, after, before);
        if (outcome == _Outcome.unknown) {
          unknown.add(priority);
        } else if (outcome == _Outcome.better) {
          improved.add(priority);
        }
      }
      accepted.add(
        OptimizationProposal(
          id: draft.fromRecipeId == null
              ? 'add:${draft.toRecipeId}'
              : 'replace:${draft.fromRecipeId}:${draft.toRecipeId}',
          fromRecipeId: draft.fromRecipeId,
          toRecipeId: draft.toRecipeId,
          movedBatches: 1,
          proposedPlan: draft.plan,
          before: before,
          after: after,
          decidingPriority: decision.decidingPriority!,
          improvedPriorities: improved,
          unknownPriorities: unknown,
        ),
      );
    }

    accepted.sort((a, b) {
      for (final priority in order) {
        final outcome = _comparePriority(priority, a.after, b.after);
        if (outcome == _Outcome.better) {
          return -1;
        }
        if (outcome == _Outcome.worse) {
          return 1;
        }
      }
      final fromComparison = (a.fromRecipeId ?? '').compareTo(
        b.fromRecipeId ?? '',
      );
      if (fromComparison != 0) {
        return fromComparison;
      }
      final toComparison = a.toRecipeId.compareTo(b.toRecipeId);
      if (toComparison != 0) {
        return toComparison;
      }
      return a.id.compareTo(b.id);
    });

    final limited = accepted.length > maxProposals
        ? accepted.sublist(0, maxProposals)
        : accepted;
    return OptimizationResult(
      currentMetrics: before,
      proposals: limited,
      evaluatedCandidates: evaluated,
      truncated: truncated || accepted.length > maxProposals,
    );
  }
}

final class _CandidateDraft {
  _CandidateDraft({
    required this.fromRecipeId,
    required this.toRecipeId,
    required this.plan,
  });

  final String? fromRecipeId;
  final String toRecipeId;
  final Map<String, int> plan;
}

final class _Decision {
  const _Decision({required this.accepted, this.decidingPriority});

  final bool accepted;
  final OptimizationPriority? decidingPriority;
}

enum _Outcome { better, worse, equal, unknown }

_Decision _decide(
  List<OptimizationPriority> order,
  PlanMetrics candidate,
  PlanMetrics base,
) {
  for (final priority in order) {
    final outcome = _comparePriority(priority, candidate, base);
    if (outcome == _Outcome.unknown || outcome == _Outcome.equal) {
      continue;
    }
    if (outcome == _Outcome.better) {
      return _Decision(accepted: true, decidingPriority: priority);
    }
    return const _Decision(accepted: false);
  }
  return const _Decision(accepted: false);
}

_Outcome _comparePriority(
  OptimizationPriority priority,
  PlanMetrics a,
  PlanMetrics b,
) {
  switch (priority) {
    case OptimizationPriority.cost:
      if (a.isCostPartial || b.isCostPartial) {
        return _Outcome.unknown;
      }
      return _lowerIsBetter(a.costMxn.compareTo(b.costMxn));
    case OptimizationPriority.activeTime:
      if (a.activeMinutes == null || b.activeMinutes == null) {
        return _Outcome.unknown;
      }
      return _lowerIsBetter(a.activeMinutes!.compareTo(b.activeMinutes!));
    case OptimizationPriority.totalTime:
      if (a.totalMinutes == null || b.totalMinutes == null) {
        return _Outcome.unknown;
      }
      return _lowerIsBetter(a.totalMinutes!.compareTo(b.totalMinutes!));
    case OptimizationPriority.ingredientsToBuy:
      return _lowerIsBetter(
        a.ingredientsToBuyCount.compareTo(b.ingredientsToBuyCount),
      );
    case OptimizationPriority.inventoryUse:
      final byUsed = _higherIsBetter(
        a.inventoryUsedCount.compareTo(b.inventoryUsedCount),
      );
      if (byUsed != _Outcome.equal) {
        return byUsed;
      }
      return _higherIsBetter(
        a.inventoryCoveredCount.compareTo(b.inventoryCoveredCount),
      );
    case OptimizationPriority.leftovers:
      return _higherIsBetter(
        a.leftoverMatchCount.compareTo(b.leftoverMatchCount),
      );
    case OptimizationPriority.variety:
      final byVariety = _higherIsBetter(
        a.varietyCount.compareTo(b.varietyCount),
      );
      if (byVariety != _Outcome.equal) {
        return byVariety;
      }
      return _lowerIsBetter(
        a.repetitionCount.compareTo(b.repetitionCount),
      );
    case OptimizationPriority.preferences:
      final byVetoed = _lowerIsBetter(
        a.vetoedIngredientCount.compareTo(b.vetoedIngredientCount),
      );
      if (byVetoed != _Outcome.equal) {
        return byVetoed;
      }
      return _higherIsBetter(
        a.preferredIngredientCount.compareTo(b.preferredIngredientCount),
      );
  }
}

_Outcome _lowerIsBetter(int comparison) {
  if (comparison < 0) return _Outcome.better;
  if (comparison > 0) return _Outcome.worse;
  return _Outcome.equal;
}

_Outcome _higherIsBetter(int comparison) {
  if (comparison > 0) return _Outcome.better;
  if (comparison < 0) return _Outcome.worse;
  return _Outcome.equal;
}

Map<String, int> _normalizePlan(Map<String, int> plan) {
  final result = <String, int>{};
  for (final entry in plan.entries) {
    if (entry.value < 0) {
      throw ArgumentError.value(
        entry.value,
        'plan[${entry.key}]',
        'must be >= 0',
      );
    }
    if (entry.value > 0) {
      result[entry.key] = entry.value;
    }
  }
  return result;
}

String _planKey(Map<String, int> plan) {
  final ids = plan.keys.toList()..sort();
  return [for (final id in ids) '$id=${plan[id]}'].join('|');
}
