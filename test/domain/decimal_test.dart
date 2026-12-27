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

    test('serializa y deserializa números y cadenas decimales', () {
      expect(Decimal.fromJson(60), Decimal.fromInt(60));
      expect(Decimal.fromInt(60).toJson(), 60);
      expect(Decimal.fromJson(2.5), Decimal.parse('2.5'));
      expect(Decimal.parse('2.5').toJson(), 2.5);
      expect(Decimal.fromJson('0.250'), Decimal.parse('0.25'));
      expect(
        Decimal.fromJson(Decimal.parse('1.125').toJson()),
        Decimal.parse('1.125'),
      );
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
