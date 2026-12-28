import 'decimal.dart';
import 'validation.dart';

enum PurchaseSaleMode {
  exact('exact', 'Venta exacta'),
  package('package', 'Paquete cerrado');

  const PurchaseSaleMode(this.code, this.label);

  final String code;
  final String label;

  static PurchaseSaleMode fromCode(String code) {
    for (final mode in values) {
      if (mode.code == code) {
        return mode;
      }
    }
    throw FormatException('Unknown purchase sale mode: $code');
  }
}

final class PurchasePresentation {
  PurchasePresentation({
    required this.ingredientId,
    required this.mode,
    this.packageAmount,
    this.packagePriceMxn,
  }) {
    validateStableId(ingredientId, field: 'ingredient_id');
    switch (mode) {
      case PurchaseSaleMode.exact:
        if (packageAmount != null || packagePriceMxn != null) {
          throw ArgumentError(
            'Exact sale presentation cannot include package fields',
          );
        }
      case PurchaseSaleMode.package:
        final amount = packageAmount;
        if (amount == null || !amount.isPositive) {
          throw ArgumentError.value(
            amount?.toString(),
            'package_amount',
            'must be positive for package sale',
          );
        }
        final price = packagePriceMxn;
        if (price != null && !price.isPositive) {
          throw ArgumentError.value(
            price.toString(),
            'package_price_mxn',
            'must be positive',
          );
        }
    }
  }

  final String ingredientId;
  final PurchaseSaleMode mode;
  final Decimal? packageAmount;
  final Decimal? packagePriceMxn;

  bool get isPackage => mode == PurchaseSaleMode.package;

  @override
  bool operator ==(Object other) =>
      other is PurchasePresentation &&
      other.ingredientId == ingredientId &&
      other.mode == mode &&
      other.packageAmount == packageAmount &&
      other.packagePriceMxn == packagePriceMxn;

  @override
  int get hashCode =>
      Object.hash(ingredientId, mode, packageAmount, packagePriceMxn);
}
