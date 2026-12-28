import 'package:despensa_optimizer/despensa_optimizer.dart';
import 'package:flutter_test/flutter_test.dart';

PlanMetrics _metrics({
  String cost = '10',
  bool partial = false,
  int toBuy = 2,
  int inventoryUsed = 0,
  int covered = 0,
  int leftovers = 0,
  int preferred = 0,
  int vetoed = 0,
  int variety = 1,
  int repetitions = 0,
  int? active = 10,
  int? total = 20,
}) {
  return PlanMetrics(
    costMxn: OptimizerDecimal.parse(cost),
    isCostPartial: partial,
    missingPriceCount: partial ? 1 : 0,
    ingredientsToBuyCount: toBuy,
    inventoryUsedCount: inventoryUsed,
    inventoryCoveredCount: covered,
    leftoverMatchCount: leftovers,
    preferredIngredientCount: preferred,
    vetoedIngredientCount: vetoed,
    varietyCount: variety,
    repetitionCount: repetitions,
    activeMinutes: active,
    totalMinutes: total,
    totalBatches: variety + repetitions,
  );
}

Map<String, PlanMetrics> _catalog({
  required PlanMetrics a,
  required PlanMetrics b,
  required PlanMetrics c,
}) => {
  'a=1': a,
  'b=1': b,
  'c=1': c,
  'a=1|b=1': _metrics(cost: '15', toBuy: 4),
  'a=1|c=1': _metrics(cost: '12', toBuy: 3),
};

void main() {
  final options = [
    OptimizerRecipeOption(recipeId: 'a', ingredientIds: ['x']),
    OptimizerRecipeOption(recipeId: 'b', ingredientIds: ['y']),
    OptimizerRecipeOption(recipeId: 'c', ingredientIds: ['z']),
  ];

  test('es determinista y ordena por prioridades configuradas', () {
    PlanMetrics evaluate(Map<String, int> plan) {
      final key = [for (final id in plan.keys.toList()..sort()) '$id=${plan[id]}']
          .join('|');
      return _catalog(
        a: _metrics(cost: '10', toBuy: 3, variety: 1),
        b: _metrics(cost: '8', toBuy: 3, variety: 1),
        c: _metrics(cost: '5', toBuy: 4, variety: 1),
      )[key]!;
    }

    final optimizer = PlanOptimizer(maxProposals: 3);
    final first = optimizer.optimize(
      currentPlan: const {'a': 1},
      options: options,
      evaluate: evaluate,
    );
    final second = optimizer.optimize(
      currentPlan: const {'a': 1},
      options: options,
      evaluate: evaluate,
    );

    expect(first.proposals.map((p) => p.toRecipeId), ['c', 'b']);
    expect(
      second.proposals.map((p) => p.id),
      first.proposals.map((p) => p.id),
    );
    expect(first.proposals.first.decidingPriority, OptimizationPriority.cost);
  });

  test('respeta prioridades alternativas y desempates estables', () {
    PlanMetrics evaluate(Map<String, int> plan) {
      final key = [for (final id in plan.keys.toList()..sort()) '$id=${plan[id]}']
          .join('|');
      return {
        'a=1': _metrics(cost: '10', toBuy: 3, active: 10),
        'b=1': _metrics(cost: '12', toBuy: 1, active: 10),
        'c=1': _metrics(cost: '12', toBuy: 1, active: 10),
      }[key]!;
    }

    final optimizer = PlanOptimizer();
    final result = optimizer.optimize(
      currentPlan: const {'a': 1},
      options: options,
      evaluate: evaluate,
      priorityOrder: const [
        OptimizationPriority.ingredientsToBuy,
        OptimizationPriority.cost,
      ],
    );
    expect(result.proposals.map((p) => p.toRecipeId), ['b', 'c']);
    expect(
      result.proposals.first.decidingPriority,
      OptimizationPriority.ingredientsToBuy,
    );
  });

  test('excluye recetas con ingredientes vetados', () {
    final result = PlanOptimizer().optimize(
      currentPlan: const {'a': 1},
      options: options,
      evaluate: (plan) => _metrics(
        cost: plan.containsKey('b') ? '1' : '10',
      ),
      vetoedIngredientIds: const ['y'],
    );
    expect(result.proposals.map((p) => p.toRecipeId), isNot(contains('b')));
  });

  test('no compara costos parciales y marca incertidumbre', () {
    PlanMetrics evaluate(Map<String, int> plan) {
      final key = [for (final id in plan.keys.toList()..sort()) '$id=${plan[id]}']
          .join('|');
      return {
        'a=1': _metrics(cost: '10', partial: true, toBuy: 3),
        'b=1': _metrics(cost: '1', partial: false, toBuy: 2),
        'c=1': _metrics(cost: '100', partial: true, toBuy: 2),
      }[key]!;
    }

    final result = PlanOptimizer().optimize(
      currentPlan: const {'a': 1},
      options: options,
      evaluate: evaluate,
    );
    expect(result.proposals.map((p) => p.toRecipeId), ['b', 'c']);
    final proposal = result.proposals.firstWhere((p) => p.toRecipeId == 'c');
    expect(
      proposal.unknownPriorities,
      contains(OptimizationPriority.cost),
    );
    expect(
      proposal.decidingPriority,
      OptimizationPriority.ingredientsToBuy,
    );
  });

  test('no compara tiempos ausentes y propone añadir desde plan vacío', () {
    final fromEmpty = PlanOptimizer().optimize(
      currentPlan: const {},
      options: options,
      priorityOrder: const [
        OptimizationPriority.variety,
        OptimizationPriority.cost,
      ],
      evaluate: (plan) => plan.isEmpty
          ? _metrics(
              cost: '0',
              toBuy: 0,
              active: 0,
              total: 0,
              variety: 0,
            )
          : _metrics(
              cost: plan.containsKey('b') ? '5' : '10',
              toBuy: 1,
              active: null,
              total: null,
            ),
    );
    expect(fromEmpty.proposals.map((p) => p.toRecipeId), ['b', 'a', 'c']);
    expect(
      fromEmpty.proposals.first.unknownPriorities,
      containsAll([
        OptimizationPriority.activeTime,
        OptimizationPriority.totalTime,
      ]),
    );
    expect(
      fromEmpty.proposals.first.decidingPriority,
      OptimizationPriority.variety,
    );
  });

  test('limita propuestas y evaluaciones de forma determinista', () {
    final result = PlanOptimizer(
      maxProposals: 1,
      maxEvaluations: 1,
    ).optimize(
      currentPlan: const {'a': 1},
      options: options,
      evaluate: (plan) => _metrics(
        cost: plan.containsKey('b')
            ? '5'
            : plan.containsKey('c')
            ? '1'
            : '10',
      ),
    );
    expect(result.evaluatedCandidates, 1);
    expect(result.truncated, isTrue);
    expect(result.proposals, hasLength(1));
  });
}
