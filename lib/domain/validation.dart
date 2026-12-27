final RegExp _stableIdPattern = RegExp(r'^[a-z][a-z0-9]*(?:_[a-z0-9]+)*$');

void validateStableId(String value, {String field = 'id'}) {
  if (value.isEmpty ||
      value.length > 100 ||
      !_stableIdPattern.hasMatch(value)) {
    throw ArgumentError.value(
      value,
      field,
      'must be a stable snake_case identifier',
    );
  }
}

void validateNonEmptyText(String value, {String field = 'value'}) {
  if (value.trim().isEmpty) {
    throw ArgumentError.value(value, field, 'must not be empty');
  }
}

List<String> validateStringList(
  Iterable<String> values, {
  required String field,
}) {
  final result = <String>[];
  for (final value in values) {
    validateNonEmptyText(value, field: field);
    result.add(value);
  }
  return List.unmodifiable(result);
}

String readString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String) {
    throw FormatException('Field "$key" must be a string');
  }
  return value;
}

String? readOptionalString(Map<String, Object?> json, String key) {
  if (!json.containsKey(key) || json[key] == null) {
    return null;
  }
  return readString(json, key);
}

int readRequiredInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! int) {
    throw FormatException('Field "$key" must be an integer');
  }
  return value;
}

int? readOptionalInt(Map<String, Object?> json, String key) {
  if (!json.containsKey(key) || json[key] == null) {
    return null;
  }
  final value = json[key];
  if (value is! int) {
    throw FormatException('Field "$key" must be an integer');
  }
  return value;
}

List<String> readStringList(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) {
    return const [];
  }
  if (value is! List) {
    throw FormatException('Field "$key" must be a list of strings');
  }
  final result = <String>[];
  for (final item in value) {
    if (item is! String) {
      throw FormatException('Field "$key" must contain only strings');
    }
    if (item.trim().isEmpty) {
      throw FormatException('Field "$key" must not contain empty strings');
    }
    result.add(item);
  }
  return result;
}

bool listsEqual<T>(List<T> first, List<T> second) {
  if (identical(first, second)) {
    return true;
  }
  if (first.length != second.length) {
    return false;
  }
  for (var index = 0; index < first.length; index++) {
    if (first[index] != second[index]) {
      return false;
    }
  }
  return true;
}
