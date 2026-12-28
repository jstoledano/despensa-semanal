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

String unitPriceLabel(CanonicalUnit unit) {
  return unit == CanonicalUnit.piece ? 'pieza' : unit.code;
}
