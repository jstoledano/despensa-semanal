import 'package:despensa_optimizer/despensa_optimizer.dart';

import 'validation.dart';

final class UserPreferences {
  factory UserPreferences({
    Iterable<OptimizationPriority> priorityOrder =
        defaultOptimizationPriorities,
    Iterable<String> preferredIngredientIds = const [],
    Iterable<String> vetoedIngredientIds = const [],
    int? defaultDiners,
  }) {
    final vetoed = _normalizeIds(
      vetoedIngredientIds,
      field: 'vetoed_ingredient_ids',
    );
    final preferred = _normalizeIds(
      preferredIngredientIds,
      field: 'preferred_ingredient_ids',
    )..removeAll(vetoed);
    final diners = defaultDiners;
    if (diners != null && diners <= 0) {
      throw ArgumentError.value(
        diners,
        'default_diners',
        'must be positive',
      );
    }
    return UserPreferences._(
      priorityOrder: OptimizationPriority.normalizeOrder(priorityOrder),
      preferredIngredientIds: Set.unmodifiable(preferred),
      vetoedIngredientIds: Set.unmodifiable(vetoed),
      defaultDiners: diners,
    );
  }

  const UserPreferences._({
    required this.priorityOrder,
    required this.preferredIngredientIds,
    required this.vetoedIngredientIds,
    required this.defaultDiners,
  });

  final List<OptimizationPriority> priorityOrder;
  final Set<String> preferredIngredientIds;
  final Set<String> vetoedIngredientIds;
  final int? defaultDiners;

  UserPreferences copyWith({
    Iterable<OptimizationPriority>? priorityOrder,
    Iterable<String>? preferredIngredientIds,
    Iterable<String>? vetoedIngredientIds,
    int? defaultDiners,
    bool clearDefaultDiners = false,
  }) {
    return UserPreferences(
      priorityOrder: priorityOrder ?? this.priorityOrder,
      preferredIngredientIds:
          preferredIngredientIds ?? this.preferredIngredientIds,
      vetoedIngredientIds: vetoedIngredientIds ?? this.vetoedIngredientIds,
      defaultDiners: clearDefaultDiners
          ? null
          : defaultDiners ?? this.defaultDiners,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is UserPreferences &&
      listsEqual(other.priorityOrder, priorityOrder) &&
      _setsEqual(other.preferredIngredientIds, preferredIngredientIds) &&
      _setsEqual(other.vetoedIngredientIds, vetoedIngredientIds) &&
      other.defaultDiners == defaultDiners;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(priorityOrder),
    Object.hashAll(preferredIngredientIds.toList()..sort()),
    Object.hashAll(vetoedIngredientIds.toList()..sort()),
    defaultDiners,
  );
}

Set<String> _normalizeIds(Iterable<String> values, {required String field}) {
  final result = <String>{};
  for (final value in values) {
    validateStableId(value, field: field);
    result.add(value);
  }
  final sorted = result.toList()..sort();
  return {...sorted};
}

bool _setsEqual(Set<String> first, Set<String> second) =>
    first.length == second.length && first.containsAll(second);
