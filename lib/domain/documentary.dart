import 'dart:convert';

import 'validation.dart';

const int supportedDocumentarySchemaVersion = 1;

enum DocumentaryEntityKind {
  dish('dish'),
  ingredient('ingredient'),
  preparation('preparation'),
  beverage('beverage');

  const DocumentaryEntityKind(this.code);
  final String code;

  static DocumentaryEntityKind fromCode(String code) {
    for (final value in values) {
      if (value.code == code) {
        return value;
      }
    }
    throw FormatException('Unknown documentary entity kind: $code');
  }
}

enum DocumentaryAppKind {
  ingredient('ingredient'),
  recipe('recipe');

  const DocumentaryAppKind(this.code);
  final String code;

  static DocumentaryAppKind fromCode(String code) {
    for (final value in values) {
      if (value.code == code) {
        return value;
      }
    }
    throw FormatException('Unknown documentary app kind: $code');
  }
}

enum DocumentaryReviewStatus {
  approved('approved'),
  pendingReview('pending_review'),
  documentaryOnly('documentary_only');

  const DocumentaryReviewStatus(this.code);
  final String code;

  static DocumentaryReviewStatus fromCode(String code) {
    for (final value in values) {
      if (value.code == code) {
        return value;
      }
    }
    throw FormatException('Unknown documentary review status: $code');
  }
}

enum DocumentaryQuantityKind {
  exact('exact'),
  toTaste('to_taste'),
  missing('missing');

  const DocumentaryQuantityKind(this.code);
  final String code;

  static DocumentaryQuantityKind fromCode(String code) {
    for (final value in values) {
      if (value.code == code) {
        return value;
      }
    }
    throw FormatException('Unknown documentary quantity kind: $code');
  }
}

enum DocumentaryVariantStatus {
  approved('approved'),
  operational('operational'),
  pending('pending');

  const DocumentaryVariantStatus(this.code);
  final String code;

  bool get hasOperationalRecipe =>
      this == approved || this == operational;

  static DocumentaryVariantStatus fromCode(String code) {
    for (final value in values) {
      if (value.code == code) {
        return value;
      }
    }
    throw FormatException('Unknown documentary variant status: $code');
  }
}

final class DocumentaryQuantity {
  DocumentaryQuantity({
    required this.kind,
    this.raw,
    this.amountFraction,
    this.unit,
    this.sharedComponent = false,
    required Iterable<int> pagesPhysical,
  }) : pagesPhysical = List.unmodifiable(pagesPhysical) {
    validateNonEmptyText(kind.code, field: 'kind');
    if (raw != null) {
      validateNonEmptyText(raw!, field: 'raw');
    }
    if (amountFraction != null) {
      validateNonEmptyText(amountFraction!, field: 'amount_fraction');
    }
    if (unit != null) {
      validateNonEmptyText(unit!, field: 'unit');
    }
  }

  factory DocumentaryQuantity.fromJson(Map<String, Object?> json) {
    return DocumentaryQuantity(
      kind: DocumentaryQuantityKind.fromCode(readString(json, 'kind')),
      raw: readOptionalString(json, 'raw'),
      amountFraction: readOptionalString(json, 'amount_fraction'),
      unit: readOptionalString(json, 'unit'),
      sharedComponent: json['shared_component'] == true,
      pagesPhysical: _readIntList(json, 'pages_physical'),
    );
  }

  final DocumentaryQuantityKind kind;
  final String? raw;
  final String? amountFraction;
  final String? unit;
  final bool sharedComponent;
  final List<int> pagesPhysical;
}

final class DocumentaryVariantBlock {
  DocumentaryVariantBlock({
    this.menuNumber,
    this.mealSlot,
    required this.pagePhysical,
    required this.pagePrinted,
    required this.titleOccurrenceId,
    required Iterable<String> occurrenceIds,
  }) : occurrenceIds = List.unmodifiable(occurrenceIds) {
    validateNonEmptyText(titleOccurrenceId, field: 'title_occurrence_id');
    if (pagePhysical <= 0 || pagePrinted <= 0) {
      throw ArgumentError('Documentary pages must be positive');
    }
  }

  factory DocumentaryVariantBlock.fromJson(Map<String, Object?> json) {
    return DocumentaryVariantBlock(
      menuNumber: readOptionalInt(json, 'menu_number'),
      mealSlot: readOptionalString(json, 'meal_slot'),
      pagePhysical: readRequiredInt(json, 'page_physical'),
      pagePrinted: readRequiredInt(json, 'page_printed'),
      titleOccurrenceId: readString(json, 'title_occurrence_id'),
      occurrenceIds: readStringList(json, 'occurrence_ids'),
    );
  }

  final int? menuNumber;
  final String? mealSlot;
  final int pagePhysical;
  final int pagePrinted;
  final String titleOccurrenceId;
  final List<String> occurrenceIds;
}

final class DocumentaryVariantItem {
  DocumentaryVariantItem({
    required this.entityId,
    required this.label,
    this.appIngredientId,
    required this.kind,
    this.raw,
    this.amountFraction,
    this.unit,
    required this.pagePhysical,
    required this.occurrenceId,
  }) {
    validateNonEmptyText(entityId, field: 'entity_id');
    validateNonEmptyText(label, field: 'label');
    validateNonEmptyText(occurrenceId, field: 'occurrence_id');
    if (appIngredientId != null) {
      validateNonEmptyText(appIngredientId!, field: 'app_ingredient_id');
    }
    if (raw != null) {
      validateNonEmptyText(raw!, field: 'raw');
    }
    if (amountFraction != null) {
      validateNonEmptyText(amountFraction!, field: 'amount_fraction');
    }
    if (unit != null) {
      validateNonEmptyText(unit!, field: 'unit');
    }
    if (pagePhysical <= 0) {
      throw ArgumentError.value(pagePhysical, 'page_physical');
    }
  }

  factory DocumentaryVariantItem.fromJson(Map<String, Object?> json) {
    return DocumentaryVariantItem(
      entityId: readString(json, 'entity_id'),
      label: readString(json, 'label'),
      appIngredientId: readOptionalString(json, 'app_ingredient_id'),
      kind: DocumentaryQuantityKind.fromCode(readString(json, 'kind')),
      raw: readOptionalString(json, 'raw'),
      amountFraction: readOptionalString(json, 'amount_fraction'),
      unit: readOptionalString(json, 'unit'),
      pagePhysical: readRequiredInt(json, 'page_physical'),
      occurrenceId: readString(json, 'occurrence_id'),
    );
  }

  final String entityId;
  final String label;
  final String? appIngredientId;
  final DocumentaryQuantityKind kind;
  final String? raw;
  final String? amountFraction;
  final String? unit;
  final int pagePhysical;
  final String occurrenceId;
}

final class DocumentaryVariantExample {
  DocumentaryVariantExample({
    required this.exampleId,
    required this.dishOccurrenceId,
    required this.pagePhysical,
    required this.pagePrinted,
    this.mealSlot,
  }) {
    validateNonEmptyText(exampleId, field: 'example_id');
    validateNonEmptyText(dishOccurrenceId, field: 'dish_occurrence_id');
  }

  factory DocumentaryVariantExample.fromJson(Map<String, Object?> json) {
    return DocumentaryVariantExample(
      exampleId: readString(json, 'example_id'),
      dishOccurrenceId: readString(json, 'dish_occurrence_id'),
      pagePhysical: readRequiredInt(json, 'page_physical'),
      pagePrinted: readRequiredInt(json, 'page_printed'),
      mealSlot: readOptionalString(json, 'meal_slot'),
    );
  }

  final String exampleId;
  final String dishOccurrenceId;
  final int pagePhysical;
  final int pagePrinted;
  final String? mealSlot;
}

final class DocumentaryRecipeVariant {
  DocumentaryRecipeVariant({
    required this.title,
    required this.sourceTitle,
    this.appRecipeId,
    required this.status,
    Iterable<DocumentaryVariantBlock> blocks = const [],
    required Iterable<DocumentaryVariantItem> items,
    this.example,
    List<String> pending = const [],
  }) : blocks = List.unmodifiable(blocks),
       items = List.unmodifiable(items),
       pending = validateStringList(pending, field: 'pending') {
    validateNonEmptyText(title, field: 'title');
    validateNonEmptyText(sourceTitle, field: 'source_title');
    final appId = appRecipeId;
    if (appId != null) {
      validateNonEmptyText(appId, field: 'app_recipe_id');
    }
    if (status == DocumentaryVariantStatus.pending) {
      if (appId != null) {
        throw ArgumentError('Pending documentary variant cannot link app recipe');
      }
      if (this.pending.isEmpty) {
        throw ArgumentError('Pending documentary variant needs a reason');
      }
    } else if (appId == null) {
      throw ArgumentError('Operational documentary variant needs app recipe id');
    }
  }

  factory DocumentaryRecipeVariant.fromJson(Map<String, Object?> json) {
    final exampleJson = json['example'];
    return DocumentaryRecipeVariant(
      title: readString(json, 'title'),
      sourceTitle: readString(json, 'source_title'),
      appRecipeId: readOptionalString(json, 'app_recipe_id'),
      status: DocumentaryVariantStatus.fromCode(readString(json, 'status')),
      blocks: _readObjectList(
        json,
        'blocks',
      ).map(DocumentaryVariantBlock.fromJson),
      items: _readObjectList(
        json,
        'items',
      ).map(DocumentaryVariantItem.fromJson),
      example: exampleJson == null
          ? null
          : DocumentaryVariantExample.fromJson(
              Map<String, Object?>.from(exampleJson as Map),
            ),
      pending: readStringList(json, 'pending'),
    );
  }

  final String title;
  final String sourceTitle;
  final String? appRecipeId;
  final DocumentaryVariantStatus status;
  final List<DocumentaryVariantBlock> blocks;
  final List<DocumentaryVariantItem> items;
  final DocumentaryVariantExample? example;
  final List<String> pending;

  bool get hasOperationalRecipe => status.hasOperationalRecipe;
}

final class DocumentaryEntity {
  DocumentaryEntity({
    required this.entityId,
    required this.kind,
    required this.name,
    required Iterable<String> sourceLabels,
    Iterable<String> aliases = const [],
    Iterable<String> sourceVariants = const [],
    this.appKind,
    Iterable<String> appIds = const [],
    required this.reviewStatus,
    required Iterable<int> pagesPhysical,
    required Iterable<int> pagesPrinted,
    Iterable<DocumentaryQuantity> quantities = const [],
    List<String> pending = const [],
    Iterable<String> ambiguityIds = const [],
    Iterable<String> occurrenceRefs = const [],
    Iterable<String> componentOccurrenceRefs = const [],
    Iterable<DocumentaryRecipeVariant> recipeVariants = const [],
  }) : sourceLabels = validateStringList(
         sourceLabels,
         field: 'source_labels',
       ),
       aliases = validateStringList(aliases, field: 'aliases'),
       sourceVariants = validateStringList(
         sourceVariants,
         field: 'source_variants',
       ),
       appIds = validateStringList(appIds, field: 'app_ids'),
       pagesPhysical = List.unmodifiable(pagesPhysical),
       pagesPrinted = List.unmodifiable(pagesPrinted),
       quantities = List.unmodifiable(quantities),
       pending = validateStringList(pending, field: 'pending'),
       ambiguityIds = validateStringList(ambiguityIds, field: 'ambiguity_ids'),
       occurrenceRefs = validateStringList(
         occurrenceRefs,
         field: 'occurrence_refs',
       ),
       componentOccurrenceRefs = validateStringList(
         componentOccurrenceRefs,
         field: 'component_occurrence_refs',
       ),
       recipeVariants = List.unmodifiable(recipeVariants) {
    validateNonEmptyText(entityId, field: 'entity_id');
    validateNonEmptyText(name, field: 'name');
    if (this.pagesPhysical.isEmpty) {
      throw ArgumentError.value(entityId, 'pages_physical', 'must not be empty');
    }
    final appKindValue = appKind;
    if (appKindValue == null) {
      if (this.appIds.isNotEmpty) {
        throw ArgumentError.value(
          entityId,
          'app_ids',
          'must be empty when app_kind is null',
        );
      }
    } else if (this.appIds.isEmpty) {
      throw ArgumentError.value(
        entityId,
        'app_ids',
        'must not be empty when app_kind is set',
      );
    }
    if (this.appIds.isNotEmpty || this.pending.isNotEmpty) {
      return;
    }
    throw ArgumentError.value(
      entityId,
      'pending',
      'needs an app link or a pending reason',
    );
  }

  factory DocumentaryEntity.fromJson(Map<String, Object?> json) {
    final appKindValue = readOptionalString(json, 'app_kind');
    final variantsValue = json['recipe_variants'];
    return DocumentaryEntity(
      entityId: readString(json, 'entity_id'),
      kind: DocumentaryEntityKind.fromCode(readString(json, 'kind')),
      name: readString(json, 'name'),
      sourceLabels: readStringList(json, 'source_labels'),
      aliases: readStringList(json, 'aliases'),
      sourceVariants: readStringList(json, 'source_variants'),
      appKind: appKindValue == null
          ? null
          : DocumentaryAppKind.fromCode(appKindValue),
      appIds: readStringList(json, 'app_ids'),
      reviewStatus: DocumentaryReviewStatus.fromCode(
        readString(json, 'review_status'),
      ),
      pagesPhysical: _readIntList(json, 'pages_physical'),
      pagesPrinted: _readIntList(json, 'pages_printed'),
      quantities: _readObjectList(
        json,
        'quantities',
      ).map(DocumentaryQuantity.fromJson),
      pending: readStringList(json, 'pending'),
      ambiguityIds: readStringList(json, 'ambiguity_ids'),
      occurrenceRefs: readStringList(json, 'occurrence_refs'),
      componentOccurrenceRefs: readStringList(
        json,
        'component_occurrence_refs',
      ),
      recipeVariants: variantsValue == null
          ? const []
          : _readObjectList(
              json,
              'recipe_variants',
            ).map(DocumentaryRecipeVariant.fromJson),
    );
  }

  final String entityId;
  final DocumentaryEntityKind kind;
  final String name;
  final List<String> sourceLabels;
  final List<String> aliases;
  final List<String> sourceVariants;
  final DocumentaryAppKind? appKind;
  final List<String> appIds;
  final DocumentaryReviewStatus reviewStatus;
  final List<int> pagesPhysical;
  final List<int> pagesPrinted;
  final List<DocumentaryQuantity> quantities;
  final List<String> pending;
  final List<String> ambiguityIds;
  final List<String> occurrenceRefs;
  final List<String> componentOccurrenceRefs;
  final List<DocumentaryRecipeVariant> recipeVariants;

  bool get hasOperationalRecipe =>
      recipeVariants.any((variant) => variant.hasOperationalRecipe);
}

final class DocumentaryExampleItem {
  DocumentaryExampleItem({
    required this.entityId,
    required this.label,
    this.appIngredientId,
    required this.kind,
    this.raw,
    this.amountFraction,
    this.unit,
    required this.pagePhysical,
    required this.occurrenceId,
  }) {
    validateNonEmptyText(entityId, field: 'entity_id');
    validateNonEmptyText(label, field: 'label');
    if (appIngredientId != null) {
      validateNonEmptyText(appIngredientId!, field: 'app_ingredient_id');
    }
    validateNonEmptyText(occurrenceId, field: 'occurrence_id');
  }

  factory DocumentaryExampleItem.fromJson(Map<String, Object?> json) {
    return DocumentaryExampleItem(
      entityId: readString(json, 'entity_id'),
      label: readString(json, 'label'),
      appIngredientId: readOptionalString(json, 'app_ingredient_id'),
      kind: DocumentaryQuantityKind.fromCode(readString(json, 'kind')),
      raw: readOptionalString(json, 'raw'),
      amountFraction: readOptionalString(json, 'amount_fraction'),
      unit: readOptionalString(json, 'unit'),
      pagePhysical: readRequiredInt(json, 'page_physical'),
      occurrenceId: readString(json, 'occurrence_id'),
    );
  }

  final String entityId;
  final String label;
  final String? appIngredientId;
  final DocumentaryQuantityKind kind;
  final String? raw;
  final String? amountFraction;
  final String? unit;
  final int pagePhysical;
  final String occurrenceId;
}

final class DocumentaryExample {
  DocumentaryExample({
    required this.id,
    required this.pagePhysical,
    required this.pagePrinted,
    this.mealSlot,
    this.kind,
    this.dishEntityId,
    this.dishOccurrenceId,
    this.appRecipeId,
    required Iterable<DocumentaryExampleItem> items,
  }) : items = List.unmodifiable(items) {
    validateNonEmptyText(id, field: 'id');
    if (this.items.isEmpty) {
      throw ArgumentError.value(id, 'items', 'must not be empty');
    }
  }

  factory DocumentaryExample.fromJson(Map<String, Object?> json) {
    return DocumentaryExample(
      id: readString(json, 'id'),
      pagePhysical: readRequiredInt(json, 'page_physical'),
      pagePrinted: readRequiredInt(json, 'page_printed'),
      mealSlot: readOptionalString(json, 'meal_slot'),
      kind: readOptionalString(json, 'kind'),
      dishEntityId: readOptionalString(json, 'dish_entity_id'),
      dishOccurrenceId: readOptionalString(json, 'dish_occurrence_id'),
      appRecipeId: readOptionalString(json, 'app_recipe_id'),
      items: _readObjectList(
        json,
        'items',
      ).map(DocumentaryExampleItem.fromJson),
    );
  }

  final String id;
  final int pagePhysical;
  final int pagePrinted;
  final String? mealSlot;
  final String? kind;
  final String? dishEntityId;
  final String? dishOccurrenceId;
  final String? appRecipeId;
  final List<DocumentaryExampleItem> items;
}

final class DocumentaryAmbiguity {
  DocumentaryAmbiguity({
    required this.id,
    required this.topic,
    required this.description,
    required Iterable<int> pagesPhysical,
    required Iterable<int> pagesPrinted,
    Iterable<String> occurrenceRefs = const [],
  }) : pagesPhysical = List.unmodifiable(pagesPhysical),
       pagesPrinted = List.unmodifiable(pagesPrinted),
       occurrenceRefs = validateStringList(
         occurrenceRefs,
         field: 'occurrence_refs',
       ) {
    validateNonEmptyText(id, field: 'id');
    validateNonEmptyText(topic, field: 'topic');
    validateNonEmptyText(description, field: 'description');
  }

  factory DocumentaryAmbiguity.fromJson(Map<String, Object?> json) {
    return DocumentaryAmbiguity(
      id: readString(json, 'id'),
      topic: readString(json, 'topic'),
      description: readString(json, 'description'),
      pagesPhysical: _readIntList(json, 'pages_physical'),
      pagesPrinted: _readIntList(json, 'pages_printed'),
      occurrenceRefs: readStringList(json, 'occurrence_refs'),
    );
  }

  final String id;
  final String topic;
  final String description;
  final List<int> pagesPhysical;
  final List<int> pagesPrinted;
  final List<String> occurrenceRefs;
}

final class DocumentaryCatalog {
  DocumentaryCatalog({
    required this.schemaVersion,
    required this.catalogVersion,
    required this.sourceInventorySchema,
    required this.sourceId,
    required Iterable<DocumentaryEntity> entities,
    Iterable<DocumentaryExample> examples = const [],
    Iterable<DocumentaryAmbiguity> ambiguities = const [],
  }) : entities = List.unmodifiable(entities),
       examples = List.unmodifiable(examples),
       ambiguities = List.unmodifiable(ambiguities) {
    if (schemaVersion != supportedDocumentarySchemaVersion) {
      throw FormatException(
        'documentary: unsupported schema_version $schemaVersion '
        '(expected $supportedDocumentarySchemaVersion)',
      );
    }
    if (catalogVersion <= 0) {
      throw FormatException(
        'documentary: catalog_version must be a positive integer',
      );
    }
    validateNonEmptyText(sourceInventorySchema, field: 'source_inventory_schema');
    validateNonEmptyText(sourceId, field: 'source_id');
    _validateUniqueIds(
      this.entities.map((entity) => entity.entityId),
      entityName: 'documentary entity',
    );
    _validateUniqueIds(
      this.examples.map((example) => example.id),
      entityName: 'documentary example',
    );
    _validateUniqueIds(
      this.ambiguities.map((ambiguity) => ambiguity.id),
      entityName: 'documentary ambiguity',
    );
    final entityIds = {for (final entity in this.entities) entity.entityId};
    final ambiguityIds = {
      for (final ambiguity in this.ambiguities) ambiguity.id,
    };
    final exampleIds = {for (final example in this.examples) example.id};
    for (final entity in this.entities) {
      for (final ambiguityId in entity.ambiguityIds) {
        if (!ambiguityIds.contains(ambiguityId)) {
          throw FormatException(
            'documentary entity "${entity.entityId}" references unknown '
            'ambiguity "$ambiguityId"',
          );
        }
      }
      for (final variant in entity.recipeVariants) {
        for (final item in variant.items) {
          if (!entityIds.contains(item.entityId)) {
            throw FormatException(
              'documentary variant in "${entity.entityId}" references unknown '
              'entity "${item.entityId}"',
            );
          }
        }
        final example = variant.example;
        if (example != null && !exampleIds.contains(example.exampleId)) {
          throw FormatException(
            'documentary variant in "${entity.entityId}" references unknown '
            'example "${example.exampleId}"',
          );
        }
      }
    }
    for (final example in this.examples) {
      final dishEntityId = example.dishEntityId;
      if (dishEntityId != null && !entityIds.contains(dishEntityId)) {
        throw FormatException(
          'documentary example "${example.id}" references unknown '
          'entity "$dishEntityId"',
        );
      }
      for (final item in example.items) {
        if (!entityIds.contains(item.entityId)) {
          throw FormatException(
            'documentary example "${example.id}" references unknown '
            'entity "${item.entityId}"',
          );
        }
      }
    }
  }

  factory DocumentaryCatalog.fromJsonString(String source) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException catch (error) {
      throw FormatException('Invalid documentary JSON: ${error.message}');
    }
    return DocumentaryCatalog.fromJson(decoded);
  }

  factory DocumentaryCatalog.fromJson(Object? json) {
    if (json is! Map) {
      throw const FormatException('documentary catalog must be a JSON object');
    }
    final document = Map<String, Object?>.from(json);
    final entityCount = readRequiredInt(document, 'entity_count');
    final entities = _readObjectList(
      document,
      'entities',
    ).map(DocumentaryEntity.fromJson).toList();
    if (entityCount != entities.length) {
      throw FormatException(
        'documentary entity_count $entityCount does not match '
        '${entities.length} entities',
      );
    }
    return DocumentaryCatalog(
      schemaVersion: readRequiredInt(document, 'schema_version'),
      catalogVersion: readRequiredInt(document, 'catalog_version'),
      sourceInventorySchema: readString(document, 'source_inventory_schema'),
      sourceId: readString(document, 'source_id'),
      entities: entities,
      examples: _readObjectList(
        document,
        'examples',
      ).map(DocumentaryExample.fromJson),
      ambiguities: _readObjectList(
        document,
        'ambiguities',
      ).map(DocumentaryAmbiguity.fromJson),
    );
  }

  final int schemaVersion;
  final int catalogVersion;
  final String sourceInventorySchema;
  final String sourceId;
  final List<DocumentaryEntity> entities;
  final List<DocumentaryExample> examples;
  final List<DocumentaryAmbiguity> ambiguities;

  int get entityCount => entities.length;

  DocumentaryEntity? findEntity(String entityId) {
    for (final entity in entities) {
      if (entity.entityId == entityId) {
        return entity;
      }
    }
    return null;
  }
}

List<Map<String, Object?>> _readObjectList(
  Map<String, Object?> json,
  String key,
) {
  final value = json[key];
  if (value is! List) {
    throw FormatException('Field "$key" must be a list');
  }
  final result = <Map<String, Object?>>[];
  for (final entry in value) {
    if (entry is! Map) {
      throw FormatException('Entries in "$key" must be objects');
    }
    result.add(Map<String, Object?>.from(entry));
  }
  return result;
}

List<int> _readIntList(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) {
    return const [];
  }
  if (value is! List) {
    throw FormatException('Field "$key" must be a list of integers');
  }
  final result = <int>[];
  for (final item in value) {
    if (item is! int) {
      throw FormatException('Field "$key" must contain only integers');
    }
    result.add(item);
  }
  return result;
}

void _validateUniqueIds(Iterable<String> ids, {required String entityName}) {
  final seen = <String>{};
  for (final id in ids) {
    if (!seen.add(id)) {
      throw FormatException('Duplicate $entityName id: $id');
    }
  }
}

String foldDocumentarySearchText(String input) {
  final lower = input.toLowerCase();
  final buffer = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_foldedChars[char] ?? char);
  }
  return buffer.toString();
}

const Map<String, String> _foldedChars = {
  'á': 'a',
  'à': 'a',
  'ä': 'a',
  'â': 'a',
  'é': 'e',
  'è': 'e',
  'ë': 'e',
  'ê': 'e',
  'í': 'i',
  'ì': 'i',
  'ï': 'i',
  'î': 'i',
  'ó': 'o',
  'ò': 'o',
  'ö': 'o',
  'ô': 'o',
  'ú': 'u',
  'ù': 'u',
  'ü': 'u',
  'û': 'u',
  'ñ': 'n',
};
