import 'dart:convert';

import 'package:despensa_semanal/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Decimal', () {
    test('realiza aritmética exacta sin artefactos binarios', () {
      expect(Decimal.parse('0.1') + Decimal.parse('0.2'), Decimal.parse('0.3'));
      expect(Decimal.parse('60') * Decimal.parse('6'), Decimal.parse('360'));
      expect(
        Decimal.parse('2.5') - Decimal.parse('0.25'),
        Decimal.parse('2.25'),
      );
    });

    test('normaliza ceros finales y exponentes', () {
      expect(Decimal.parse('60.0').toString(), '60');
      expect(Decimal.parse('0.250').toString(), '0.25');
      expect(Decimal.parse('1e-3').toString(), '0.001');
      expect(Decimal.parse('-0.5').toString(), '-0.5');
      expect(Decimal.parse('0.000').toString(), '0');
    });

    test('expone signo y comparación consistentes', () {
      final value = Decimal.parse('0.3');
      expect(value.isPositive, isTrue);
      expect(value.isNegative, isFalse);
      expect(Decimal.parse('0').isZero, isTrue);
      expect(Decimal.parse('-1').isNegative, isTrue);
      expect(Decimal.parse('0.1') + Decimal.parse('0.2') >= value, isTrue);
      expect(Decimal.parse('2') > Decimal.parse('1.99'), isTrue);
    });

    test('serializa como cadena decimal y acepta números al leer', () {
      expect(Decimal.fromJson(60), Decimal.fromInt(60));
      expect(Decimal.fromInt(60).toJson(), '60');
      expect(Decimal.fromJson(2.5), Decimal.parse('2.5'));
      expect(Decimal.parse('2.5').toJson(), '2.5');
      expect(Decimal.fromJson('0.250'), Decimal.parse('0.25'));
      expect(Decimal.fromJson(1e-8), Decimal.parse('0.00000001'));
      expect(
        Decimal.fromJson(Decimal.parse('1.125').toJson()),
        Decimal.parse('1.125'),
      );
    });

    test('recupera exactamente valores vía JSON estándar', () {
      const rawValues = [
        '0.1',
        '0.00000001',
        '123456789012345678901234567890.123456789',
      ];

      for (final raw in rawValues) {
        final value = Decimal.parse(raw);
        final decoded = Decimal.fromJson(
          jsonDecode(jsonEncode(value.toJson())),
        );

        expect(decoded, value);
        expect(decoded.toString(), raw);
        expect(jsonEncode(value.toJson()), '"$raw"');
      }
    });

    test('rechaza representaciones inválidas', () {
      expect(() => Decimal.parse(''), throwsFormatException);
      expect(() => Decimal.parse('1,5'), throwsFormatException);
      expect(() => Decimal.parse('abc'), throwsFormatException);
      expect(() => Decimal.parse('1e999'), throwsFormatException);
      expect(() => Decimal.fromJson(null), throwsFormatException);
      expect(() => Decimal.fromJson(double.nan), throwsFormatException);
      expect(() => Decimal.fromJson(double.infinity), throwsFormatException);
    });

    test('divide hacia arriba con precisión decimal exacta', () {
      expect(Decimal.fromInt(360).ceilDivide(Decimal.fromInt(375)), 1);
      expect(Decimal.fromInt(360).ceilDivide(Decimal.fromInt(300)), 2);
      expect(Decimal.fromInt(600).ceilDivide(Decimal.fromInt(250)), 3);
      expect(Decimal.fromInt(0).ceilDivide(Decimal.fromInt(250)), 0);
      expect(Decimal.parse('1.01').ceilDivide(Decimal.parse('0.5')), 3);
      expect(
        () => Decimal.fromInt(1).ceilDivide(Decimal.fromInt(0)),
        throwsArgumentError,
      );
      expect(
        () => Decimal.parse('-1').ceilDivide(Decimal.fromInt(1)),
        throwsArgumentError,
      );
    });

    test('mantiene precisión para el ejemplo de compras escaladas', () {
      final perServing = Quantity(
        amount: Decimal.fromInt(60),
        unit: CanonicalUnit.gram,
      );
      final total = perServing.amount * Decimal.fromInt(3) * Decimal.fromInt(2);
      expect(total, Decimal.fromInt(360));
    });
  });
}
