import 'canonical_unit.dart';
import 'validation.dart';

final class Ingredient {
  Ingredient({
    required this.id,
    required this.name,
    required this.category,
    required this.canonicalUnit,
    List<String> aliases = const [],
    List<String> tags = const [],
  }) : aliases = validateStringList(aliases, field: 'aliases'),
       tags = validateStringList(tags, field: 'tags') {
    validateStableId(id);
    validateNonEmptyText(name, field: 'name');
    validateNonEmptyText(category, field: 'category');
  }

  factory Ingredient.fromJson(Map<String, Object?> json) {
    try {
      return Ingredient(
        id: readString(json, 'id'),
        name: readString(json, 'name'),
        category: readString(json, 'category'),
        canonicalUnit: CanonicalUnit.fromCode(
          readString(json, 'canonical_unit'),
        ),
        aliases: readStringList(json, 'aliases'),
        tags: readStringList(json, 'tags'),
      );
    } on ArgumentError catch (error) {
      throw FormatException('Invalid ingredient: ${error.message}');
    }
  }

  final String id;
  final String name;
  final String category;
  final CanonicalUnit canonicalUnit;
  final List<String> aliases;
  final List<String> tags;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'canonical_unit': canonicalUnit.code,
    if (aliases.isNotEmpty) 'aliases': aliases,
    if (tags.isNotEmpty) 'tags': tags,
  };

  @override
  bool operator ==(Object other) =>
      other is Ingredient &&
      other.id == id &&
      other.name == name &&
      other.category == category &&
      other.canonicalUnit == canonicalUnit &&
      listsEqual(other.aliases, aliases) &&
      listsEqual(other.tags, tags);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    category,
    canonicalUnit,
    Object.hashAll(aliases),
    Object.hashAll(tags),
  );
}
