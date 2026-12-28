import 'canonical_unit.dart';
import 'decimal.dart';
import 'validation.dart';

final class Quantity {
  Quantity({required this.amount, required this.unit}) {
    if (!amount.isPositive) {
      throw ArgumentError.value(
        amount.toString(),
        'amount',
        'must be positive',
      );
    }
  }

  factory Quantity.fromJson(Map<String, Object?> json) {
    try {
      return Quantity(
        amount: Decimal.fromJson(json['amount']),
        unit: CanonicalUnit.fromCode(readString(json, 'unit')),
      );
    } on ArgumentError catch (error) {
      throw FormatException('Invalid quantity: ${error.message}');
    }
  }

  final Decimal amount;
  final CanonicalUnit unit;

  Map<String, Object?> toJson() => {
    'amount': amount.toJson(),
    'unit': unit.code,
  };

  @override
  bool operator ==(Object other) =>
      other is Quantity && other.amount == amount && other.unit == unit;

  @override
  int get hashCode => Object.hash(amount, unit);

  @override
  String toString() => '${amount.toString()} ${unit.code}';
}
