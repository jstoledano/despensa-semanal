import 'dart:convert';

import 'package:despensa_semanal/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Ingredient validIngredient() => Ingredient(
    id: 'chicken_breast',
    name: 'Pechuga de pollo',
    category: 'protein',
    canonicalUnit: CanonicalUnit.gram,
    aliases: const ['pechuga'],
    tags: const ['poultry'],
  );

  group('CanonicalUnit', () {
    test('convierte códigos canónicos desde JSON', () {
      expect(CanonicalUnit.fromCode('g'), CanonicalUnit.gram);
      expect(CanonicalUnit.fromCode('ml'), CanonicalUnit.milliliter);
      expect(CanonicalUnit.fromCode('piece'), CanonicalUnit.piece);
      expect(() => CanonicalUnit.fromCode('kg'), throwsFormatException);
    });
  });

  group('Ingredient', () {
    test('construye un ingrediente válido con listas inmutables', () {
      final ingredient = validIngredient();

      expect(ingredient.id, 'chicken_breast');
      expect(ingredient.canonicalUnit, CanonicalUnit.gram);
      expect(ingredient.aliases, ['pechuga']);
      expect(ingredient.tags, ['poultry']);
      expect(() => ingredient.aliases.add('otro'), throwsUnsupportedError);
      expect(() => ingredient.tags.add('otro'), throwsUnsupportedError);
    });

    test('serializa y deserializa JSON completo', () {
      final ingredient = validIngredient();
      final decoded = jsonDecode(jsonEncode(ingredient.toJson()));
      final roundTrip = Ingredient.fromJson(
        Map<String, Object?>.from(decoded as Map),
      );

      expect(roundTrip, ingredient);
    });

    test('omite listas opcionales vacías y acepta JSON mínimo', () {
      const json = {
        'id': 'water',
        'name': 'Agua',
        'category': 'beverage',
        'canonical_unit': 'ml',
      };

      final ingredient = Ingredient.fromJson(json);

      expect(ingredient.aliases, isEmpty);
      expect(ingredient.tags, isEmpty);
      expect(ingredient.toJson(), json);
    });

    test('rechaza identificadores y textos inválidos', () {
      expect(
        () => Ingredient(
          id: 'Chicken-Breast',
          name: 'Pechuga',
          category: 'protein',
          canonicalUnit: CanonicalUnit.gram,
        ),
        throwsArgumentError,
      );
      expect(
        () => Ingredient(
          id: '1_chicken',
          name: 'Pechuga',
          category: 'protein',
          canonicalUnit: CanonicalUnit.gram,
        ),
        throwsArgumentError,
      );
      expect(
        () => Ingredient(
          id: 'chicken',
          name: '   ',
          category: 'protein',
          canonicalUnit: CanonicalUnit.gram,
        ),
        throwsArgumentError,
      );
      expect(
        () => Ingredient(
          id: 'chicken',
          name: 'Pechuga',
          category: '',
          canonicalUnit: CanonicalUnit.gram,
        ),
        throwsArgumentError,
      );
      expect(
        () => Ingredient(
          id: 'chicken',
          name: 'Pechuga',
          category: 'protein',
          canonicalUnit: CanonicalUnit.gram,
          aliases: const [''],
        ),
        throwsArgumentError,
      );
      expect(
        () => Ingredient(
          id: 'chicken',
          name: 'Pechuga',
          category: 'protein',
          canonicalUnit: CanonicalUnit.gram,
          tags: const ['  '],
        ),
        throwsArgumentError,
      );
    });

    test('rechaza JSON malformado o unitario inválido', () {
      expect(
        () => Ingredient.fromJson(const {
          'id': 'chicken',
          'name': 'Pechuga',
          'category': 'protein',
        }),
        throwsFormatException,
      );
      expect(
        () => Ingredient.fromJson(const {
          'id': 'chicken',
          'name': 'Pechuga',
          'category': 'protein',
          'canonical_unit': 'kg',
        }),
        throwsFormatException,
      );
      expect(
        () => Ingredient.fromJson(const {
          'id': 123,
          'name': 'Pechuga',
          'category': 'protein',
          'canonical_unit': 'g',
        }),
        throwsFormatException,
      );
      expect(
        () => Ingredient.fromJson(const {
          'id': 'chicken',
          'name': 'Pechuga',
          'category': 'protein',
          'canonical_unit': 'g',
          'aliases': 'pechuga',
        }),
        throwsFormatException,
      );
      expect(
        () => Ingredient.fromJson(const {
          'id': 'chicken',
          'name': ' ',
          'category': 'protein',
          'canonical_unit': 'g',
        }),
        throwsFormatException,
      );
    });
  });
}
