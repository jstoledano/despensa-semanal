import 'domain.dart';

Map<String, Decimal> totals(Map<Recipe, int> batches) {
  final result = <String, Decimal>{};
  for (final entry in batches.entries) {
    if (entry.value < 0) throw ArgumentError.value(entry.value);
    if (entry.value == 0) continue;
    for (final item in entry.key.ingredients) {
      final amount = item.quantity.amount * Decimal.fromInt(entry.value);
      result.update(
        item.ingredientId,
        (old) => old + amount,
        ifAbsent: () => amount,
      );
    }
  }
  return result;
}
