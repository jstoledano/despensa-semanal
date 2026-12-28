import 'package:despensa_optimizer/despensa_optimizer.dart';

import '../domain/domain.dart';

String? exactCups(Decimal milliliters) {
  final text = milliliters.toString();
  final dot = text.indexOf('.');
  final fractionDigits = dot == -1 ? 0 : text.length - dot - 1;
  final digits = fractionDigits == 0 ? text : text.replaceFirst('.', '');
  final numerator = BigInt.parse(digits);
  final denominator = BigInt.from(240) * BigInt.from(10).pow(fractionDigits);
  if (numerator % denominator != BigInt.zero) return null;
  final cups = numerator ~/ denominator;
  return cups == BigInt.one ? '1 taza' : '$cups tazas';
}

String unitAmountLabel(Decimal amount, CanonicalUnit unit) {
  if (unit == CanonicalUnit.piece) {
    return '$amount ${amount == Decimal.fromInt(1) ? "pieza" : "piezas"}';
  }
  return '$amount ${unit.code}';
}

String quantityLabel(Ingredient ingredient, Decimal amount) {
  final unit = ingredient.canonicalUnit;
  final base = unitAmountLabel(amount, unit);
  if (ingredient.id == 'lettuce' && unit == CanonicalUnit.milliliter) {
    final cups = exactCups(amount);
    if (cups != null) {
      return '$base = $cups de lechuga rebanada';
    }
  }
  return base;
}

String moneyLabel(Decimal amount) => '\$$amount MXN';

String optimizerMoneyLabel(OptimizerDecimal amount) =>
    moneyLabel(Decimal.parse(amount.toString()));

String optimizationPriorityLabel(OptimizationPriority priority) {
  return switch (priority) {
    OptimizationPriority.cost => 'Gasto estimado',
    OptimizationPriority.activeTime => 'Tiempo activo',
    OptimizationPriority.totalTime => 'Tiempo total',
    OptimizationPriority.ingredientsToBuy => 'Ingredientes por comprar',
    OptimizationPriority.inventoryUse => 'Aprovechamiento de inventario',
    OptimizationPriority.leftovers => 'Sobrantes',
    OptimizationPriority.variety => 'Variedad',
    OptimizationPriority.preferences => 'Preferencias',
  };
}

String unitPriceLabel(CanonicalUnit unit) {
  return unit == CanonicalUnit.piece ? 'pieza' : unit.code;
}

String portionAmountLabel(Decimal amount) {
  return amount == Decimal.fromInt(1) ? '1 porción' : '$amount porciones';
}

String servingCountLabel(int servings) {
  return servings == 1 ? '1 ración' : '$servings raciones';
}

String ingredientCountLabel(int count) {
  return count == 1 ? '1 ingrediente' : '$count ingredientes';
}

const _weekdayShort = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const _monthShort = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

String shortSpanishDate(DateTime date) {
  return '${_weekdayShort[date.weekday - 1]} ${date.day} '
      '${_monthShort[date.month - 1]}';
}

String calendarDayLabel(DateTime date, {required DateTime today}) {
  final day = dateOnly(date);
  final base = dateOnly(today);
  final difference = day.difference(base).inDays;
  final short = shortSpanishDate(day);
  if (difference == 0) {
    return 'Hoy · $short';
  }
  if (difference == 1) {
    return 'Mañana · $short';
  }
  return '${short[0].toUpperCase()}${short.substring(1)}';
}
