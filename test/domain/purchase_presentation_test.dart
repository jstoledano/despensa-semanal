import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/domain/shopping.dart';
import 'package:flutter_test/flutter_test.dart';

IngredientPrice _unitPrice(String ingredientId, String price) {
  return IngredientPrice(
    ingredientId: ingredientId,
    brand: 'Dato del usuario',
    unitPriceMxn: Decimal.parse(price),
  );
}

PurchasePresentation _package(
  String ingredientId, {
  required String amount,
  String? price,
}) {
  return PurchasePresentation(
    ingredientId: ingredientId,
    mode: PurchaseSaleMode.package,
    packageAmount: Decimal.parse(amount),
    packagePriceMxn: price == null ? null : Decimal.parse(price),
  );
}

void main() {
  group('PurchasePresentation', () {
    test('valida modo, cantidad y precio explícitos', () {
      expect(
        () => PurchasePresentation(
          ingredientId: 'chicken',
          mode: PurchaseSaleMode.package,
        ),
        throwsArgumentError,
      );
      expect(
        () => PurchasePresentation(
          ingredientId: 'chicken',
          mode: PurchaseSaleMode.package,
          packageAmount: Decimal.fromInt(0),
        ),
        throwsArgumentError,
      );
      expect(
        () => PurchasePresentation(
          ingredientId: 'chicken',
          mode: PurchaseSaleMode.package,
          packageAmount: Decimal.fromInt(375),
          packagePriceMxn: Decimal.fromInt(0),
        ),
        throwsArgumentError,
      );
      expect(
        () => PurchasePresentation(
          ingredientId: 'chicken',
          mode: PurchaseSaleMode.exact,
          packageAmount: Decimal.fromInt(375),
        ),
        throwsArgumentError,
      );
      expect(
        () => PurchasePresentation(
          ingredientId: ' ',
          mode: PurchaseSaleMode.exact,
        ),
        throwsArgumentError,
      );
      expect(
        PurchasePresentation(
          ingredientId: 'chicken',
          mode: PurchaseSaleMode.package,
          packageAmount: Decimal.fromInt(375),
        ).isPackage,
        isTrue,
      );
    });
  });

  group('Presentación comercial en compras', () {
    test('redondea 360 g a un paquete de 375 g con excedente de 15 g', () {
      final lines = buildShoppingLines(
        requiredAmounts: {'chicken': Decimal.fromInt(360)},
        units: const {'chicken': CanonicalUnit.gram},
        availableAmounts: const {},
        prices: const {},
        presentations: {
          'chicken': _package('chicken', amount: '375', price: '50'),
        },
      );
      final line = lines.single;
      expect(line.netAmount, Decimal.fromInt(360));
      expect(line.packageCount, 1);
      expect(line.purchaseAmount, Decimal.fromInt(375));
      expect(line.surplusAmount, Decimal.fromInt(15));
      expect(line.subtotalMxn, Decimal.fromInt(50));
      expect(line.isMissingPrice, isFalse);
      expect(line.usesPackage, isTrue);
    });

    test('redondea hacia arriba a paquetes enteros y conserva costo real', () {
      final lines = buildShoppingLines(
        requiredAmounts: {'chicken': Decimal.fromInt(360)},
        units: const {'chicken': CanonicalUnit.gram},
        availableAmounts: const {},
        prices: {'chicken': _unitPrice('chicken', '0.05')},
        presentations: {
          'chicken': _package('chicken', amount: '300', price: '40'),
        },
      );
      final line = lines.single;
      expect(line.packageCount, 2);
      expect(line.purchaseAmount, Decimal.fromInt(600));
      expect(line.surplusAmount, Decimal.fromInt(240));
      expect(line.subtotalMxn, Decimal.fromInt(80));
      expect(summarizeShopping(lines).knownTotalMxn, Decimal.fromInt(80));
    });

    test('no agrega excedente cuando la cantidad es múltiplo exacto', () {
      final lines = buildShoppingLines(
        requiredAmounts: {'egg': Decimal.fromInt(10)},
        units: const {'egg': CanonicalUnit.piece},
        availableAmounts: const {},
        prices: const {},
        presentations: {'egg': _package('egg', amount: '12', price: '48')},
      );
      final line = lines.single;
      expect(line.packageCount, 1);
      expect(line.purchaseAmount, Decimal.fromInt(12));
      expect(line.surplusAmount, Decimal.fromInt(2));
      expect(line.subtotalMxn, Decimal.fromInt(48));

      final exactMultiple = buildShoppingLines(
        requiredAmounts: {'egg': Decimal.fromInt(24)},
        units: const {'egg': CanonicalUnit.piece},
        availableAmounts: const {},
        prices: const {},
        presentations: {'egg': _package('egg', amount: '12', price: '48')},
      );
      expect(exactMultiple.single.packageCount, 2);
      expect(exactMultiple.single.surplusAmount, Decimal.fromInt(0));
    });

    test('descuenta inventario antes de redondear paquetes', () {
      final lines = buildShoppingLines(
        requiredAmounts: {'chicken': Decimal.fromInt(360)},
        units: const {'chicken': CanonicalUnit.gram},
        availableAmounts: {'chicken': Decimal.fromInt(100)},
        prices: const {},
        presentations: {
          'chicken': _package('chicken', amount: '375', price: '50'),
        },
      );
      final line = lines.single;
      expect(line.netAmount, Decimal.fromInt(260));
      expect(line.packageCount, 1);
      expect(line.purchaseAmount, Decimal.fromInt(375));
      expect(line.surplusAmount, Decimal.fromInt(115));
      expect(line.subtotalMxn, Decimal.fromInt(50));
    });

    test('inventario suficiente cubre sin paquetes ni precio faltante', () {
      final lines = buildShoppingLines(
        requiredAmounts: {'chicken': Decimal.fromInt(360)},
        units: const {'chicken': CanonicalUnit.gram},
        availableAmounts: {'chicken': Decimal.fromInt(400)},
        prices: const {},
        presentations: {'chicken': _package('chicken', amount: '375')},
      );
      final line = lines.single;
      expect(line.isCovered, isTrue);
      expect(line.usesPackage, isFalse);
      expect(line.packageCount, 0);
      expect(line.purchaseAmount, Decimal.fromInt(0));
      expect(line.surplusAmount, Decimal.fromInt(0));
      expect(line.isMissingPrice, isFalse);
      expect(line.subtotalMxn, Decimal.fromInt(0));
    });

    test(
      'paquete sin precio produce total parcial y presupuesto desconocido',
      () {
        final lines = buildShoppingLines(
          requiredAmounts: {
            'chicken': Decimal.fromInt(360),
            'egg': Decimal.fromInt(4),
          },
          units: const {
            'chicken': CanonicalUnit.gram,
            'egg': CanonicalUnit.piece,
          },
          availableAmounts: const {},
          prices: {'egg': _unitPrice('egg', '3')},
          presentations: {'chicken': _package('chicken', amount: '375')},
        );
        final chicken = lines.firstWhere(
          (line) => line.ingredientId == 'chicken',
        );
        expect(chicken.isMissingPrice, isTrue);
        expect(chicken.subtotalMxn, isNull);
        expect(chicken.packageCount, 1);
        final summary = summarizeShopping(
          lines,
          budgetMxn: Decimal.fromInt(100),
        );
        expect(summary.isTotalPartial, isTrue);
        expect(summary.knownTotalMxn, Decimal.fromInt(12));
        expect(summary.budgetStatus, BudgetStatus.unknown);
      },
    );

    test('mezcla venta exacta y paquetes sumando costos reales', () {
      final lines = buildShoppingLines(
        requiredAmounts: {
          'chicken': Decimal.fromInt(360),
          'egg': Decimal.fromInt(4),
        },
        units: const {
          'chicken': CanonicalUnit.gram,
          'egg': CanonicalUnit.piece,
        },
        availableAmounts: const {},
        prices: {
          'chicken': _unitPrice('chicken', '0.05'),
          'egg': _unitPrice('egg', '3'),
        },
        presentations: {
          'chicken': _package('chicken', amount: '375', price: '50'),
          'egg': PurchasePresentation(
            ingredientId: 'egg',
            mode: PurchaseSaleMode.exact,
          ),
        },
      );
      final chicken = lines.firstWhere(
        (line) => line.ingredientId == 'chicken',
      );
      final egg = lines.firstWhere((line) => line.ingredientId == 'egg');
      expect(chicken.subtotalMxn, Decimal.fromInt(50));
      expect(egg.usesPackage, isFalse);
      expect(egg.subtotalMxn, Decimal.fromInt(12));
      final summary = summarizeShopping(lines, budgetMxn: Decimal.fromInt(62));
      expect(summary.isTotalPartial, isFalse);
      expect(summary.knownTotalMxn, Decimal.fromInt(62));
      expect(summary.budgetStatus, BudgetStatus.withinBudget);
    });
  });

  group('purchaseQuantityFor', () {
    test('devuelve cantidad exacta o paquete redondeado', () {
      expect(
        purchaseQuantityFor(netAmount: Decimal.fromInt(360)),
        Decimal.fromInt(360),
      );
      expect(
        purchaseQuantityFor(
          netAmount: Decimal.fromInt(360),
          presentation: PurchasePresentation(
            ingredientId: 'chicken',
            mode: PurchaseSaleMode.exact,
          ),
        ),
        Decimal.fromInt(360),
      );
      expect(
        purchaseQuantityFor(
          netAmount: Decimal.fromInt(360),
          presentation: _package('chicken', amount: '375'),
        ),
        Decimal.fromInt(375),
      );
      expect(
        purchaseQuantityFor(
          netAmount: Decimal.fromInt(0),
          presentation: _package('chicken', amount: '375'),
        ),
        Decimal.fromInt(0),
      );
      expect(
        () => purchaseQuantityFor(netAmount: Decimal.parse('-1')),
        throwsArgumentError,
      );
    });
  });
}
