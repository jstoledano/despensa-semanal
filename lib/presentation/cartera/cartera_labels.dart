import 'package:despensa_semanal/domain/domain.dart';

String documentaryKindLabel(DocumentaryEntityKind kind) => switch (kind) {
  DocumentaryEntityKind.dish => 'Platillo',
  DocumentaryEntityKind.ingredient => 'Ingrediente',
  DocumentaryEntityKind.preparation => 'Preparación',
  DocumentaryEntityKind.beverage => 'Bebida',
};

String documentaryKindFilterLabel(DocumentaryEntityKind kind) => switch (kind) {
  DocumentaryEntityKind.dish => 'Platillos',
  DocumentaryEntityKind.ingredient => 'Ingredientes',
  DocumentaryEntityKind.preparation => 'Preparaciones',
  DocumentaryEntityKind.beverage => 'Bebidas',
};

String documentaryReviewStatusLabel(DocumentaryReviewStatus status) =>
    switch (status) {
      DocumentaryReviewStatus.approved => 'Aprobada',
      DocumentaryReviewStatus.pendingReview => 'Revisión pendiente',
      DocumentaryReviewStatus.documentaryOnly => 'Solo documental',
    };

String documentaryVariantStatusLabel(DocumentaryVariantStatus status) =>
    switch (status) {
      DocumentaryVariantStatus.approved => 'Aprobada',
      DocumentaryVariantStatus.operational => 'Operativa',
      DocumentaryVariantStatus.pending => 'Pendiente',
    };

bool isDocumentaryEntityCalculable(DocumentaryEntity entity) =>
    entity.hasOperationalRecipe || entity.appKind != null;

String documentaryEntityPagesLabel(DocumentaryEntity entity) =>
    _pagesLabelText(entity.pagesPrinted, entity.pagesPhysical);

String documentaryVariantPagesLabel(DocumentaryRecipeVariant variant) {
  if (variant.blocks.isNotEmpty) {
    return _pagesLabelText(
      [for (final block in variant.blocks) block.pagePrinted],
      [for (final block in variant.blocks) block.pagePhysical],
    );
  }
  final itemPages = {
    for (final item in variant.items) item.pagePhysical,
  }.toList()..sort();
  if (itemPages.isEmpty) {
    return '';
  }
  return 'PDF: ${formatPageList(itemPages)}';
}

List<String> documentaryVariantBlockLines(DocumentaryRecipeVariant variant) {
  if (variant.blocks.isEmpty) {
    final pages = documentaryVariantPagesLabel(variant);
    return [if (pages.isNotEmpty) pages];
  }
  return [for (final block in variant.blocks) _blockLabel(block)];
}

String _blockLabel(DocumentaryVariantBlock block) {
  final parts = <String>[];
  if (block.menuNumber != null) {
    parts.add('Menú ${block.menuNumber}');
  }
  final mealSlot = block.mealSlot?.trim();
  if (mealSlot != null && mealSlot.isNotEmpty) {
    parts.add(_capitalize(mealSlot));
  }
  parts.add(_pagesLabelText([block.pagePrinted], [block.pagePhysical]));
  return parts.join(' · ');
}

String documentaryShortPagesLabel(DocumentaryEntity entity) {
  final parts = <String>[];
  final printed = _shortPageList(entity.pagesPrinted);
  if (printed.isNotEmpty) {
    final label = entity.pagesPrinted.toSet().length == 1
        ? 'Página impresa'
        : 'Páginas impresas';
    parts.add('$label: $printed');
  }
  final physical = _shortPageList(entity.pagesPhysical);
  if (physical.isNotEmpty) {
    parts.add('PDF: $physical');
  }
  return parts.join(' · ');
}

String formatPageList(Iterable<int> pages, {int maxRanges = 0}) {
  final sorted = pages.toSet().toList()..sort();
  if (sorted.isEmpty) {
    return '';
  }
  final ranges = <String>[];
  var start = sorted.first;
  var previous = start;
  for (final page in sorted.skip(1)) {
    if (page == previous + 1) {
      previous = page;
      continue;
    }
    ranges.add(start == previous ? '$start' : '$start–$previous');
    start = page;
    previous = page;
  }
  ranges.add(start == previous ? '$start' : '$start–$previous');
  if (maxRanges > 0 && ranges.length > maxRanges) {
    return '${ranges.take(maxRanges).join(', ')}…';
  }
  return ranges.join(', ');
}

String _shortPageList(Iterable<int> pages) {
  final sorted = pages.toSet().toList()..sort();
  if (sorted.isEmpty) {
    return '';
  }
  final ranges = <String>[];
  var start = sorted.first;
  var previous = start;
  for (final page in sorted.skip(1)) {
    if (page == previous + 1) {
      previous = page;
      continue;
    }
    ranges.add(start == previous ? '$start' : '$start–$previous');
    start = page;
    previous = page;
  }
  ranges.add(start == previous ? '$start' : '$start–$previous');
  if (ranges.length > 2) {
    return '${ranges.take(2).join(', ')}…';
  }
  return ranges.join(', ');
}

String _pagesLabelText(List<int> printed, List<int> physical) {
  final parts = <String>[];
  if (printed.isNotEmpty) {
    final label = printed.toSet().length == 1
        ? 'Página impresa'
        : 'Páginas impresas';
    parts.add('$label: ${formatPageList(printed)}');
  }
  if (physical.isNotEmpty) {
    parts.add('PDF: ${formatPageList(physical)}');
  }
  return parts.join(' · ');
}

String documentaryOriginalQuantityText({
  required DocumentaryQuantityKind kind,
  String? raw,
  String? amountFraction,
  String? unit,
  bool sharedComponent = false,
}) {
  final cleanRaw = raw?.trim();
  String base;
  switch (kind) {
    case DocumentaryQuantityKind.exact:
      if (cleanRaw != null && cleanRaw.isNotEmpty) {
        base = cleanRaw;
      } else if (amountFraction != null && unit != null) {
        base = '$amountFraction ${_friendlyUnit(unit)}';
      } else {
        base = 'Cantidad exacta documentada';
      }
    case DocumentaryQuantityKind.toTaste:
      base = cleanRaw != null && cleanRaw.isNotEmpty
          ? _capitalize(cleanRaw)
          : 'Al gusto';
    case DocumentaryQuantityKind.missing:
      base = 'Sin cantidad documentada';
  }
  if (sharedComponent) {
    return '$base · componente de mezcla';
  }
  return base;
}

String documentaryPendingReasonLabel(String rawText, {String? entityName}) {
  var text = rawText.trim();
  if (text.isEmpty) {
    return '';
  }
  final codeMatch = _pendingCodePattern.firstMatch(text);
  if (codeMatch != null) {
    final code = codeMatch.group(1)!;
    final detail = codeMatch.group(2)!.trim();
    return _humanizePendingCode(code, detail);
  }
  if (entityName != null && entityName.isNotEmpty) {
    final ownPrefix = RegExp(
      '^${RegExp.escape(entityName)}(?: \\([^)]*\\))?:\\s*',
      caseSensitive: false,
    );
    text = text.replaceFirst(ownPrefix, '');
  }
  final colon = text.indexOf(': ');
  if (colon > 0 && colon < 180) {
    final rest = text.substring(colon + 2).trim();
    if (rest.isNotEmpty) {
      text = rest;
    }
  }
  return _cleanTechnicalText(text);
}

final RegExp _pendingCodePattern = RegExp(
  r'(to_taste|missing_quantity|non_representable_fraction|'
  r'without_canonical_unit|unit_mismatch|component_only|incompatible_unit|'
  r'mixed_units|preparation_block_pending|duplicate_ingredient):\s*(.*)$',
  dotAll: true,
);

String _humanizePendingCode(String code, String detail) {
  switch (code) {
    case 'to_taste':
      final parts = _splitItemNote(detail);
      if (parts != null) {
        return '${parts.item}: documentado como «al gusto», '
            'sin cantidad numérica';
      }
      return 'Documentado como «al gusto», sin cantidad numérica';
    case 'missing_quantity':
      final parts = _splitItemNote(detail);
      if (parts != null) {
        return '${parts.item}: sin cantidad documentada';
      }
      final lower = detail.toLowerCase();
      if (lower.contains('sin cantidad') || lower.contains('ocurrencia')) {
        return 'Sin cantidad documentada';
      }
      return _cleanTechnicalText(detail);
    case 'non_representable_fraction':
      final parts = _splitItemNote(detail);
      final fractionMatch = RegExp(
        r'fracción no representable exactamente:\s*([^;]+)',
        caseSensitive: false,
      ).firstMatch(detail);
      final fraction = fractionMatch?.group(1)?.trim();
      final body = fraction != null && fraction.isNotEmpty
          ? '$fraction no se puede representar exactamente; no se redondea'
          : 'Fracción que no se puede representar exactamente; no se redondea';
      final item = parts?.item;
      return item == null ? _capitalize(body) : '$item: $body';
    case 'without_canonical_unit':
      return 'Sin unidad de medida válida para calcular en la app';
    case 'unit_mismatch':
      final parts = _splitItemNote(detail);
      final match = RegExp(
        r'^(.+?);\s*convertido a [^,]+,\s*unidad canónica ([^)]+)$',
      ).firstMatch(parts?.note ?? detail);
      final original = match?.group(1)?.trim();
      final unit = match?.group(2)?.trim();
      final item = parts?.item;
      if (original != null && unit != null) {
        final body =
            'la medida original ($original) no coincide con la unidad '
            'de la app (${_friendlyUnit(unit)})';
        return item == null ? _capitalize(body) : '$item: $body';
      }
      return _cleanTechnicalText(detail);
    case 'component_only':
      return 'Solo documentado como parte de una preparación o mezcla; '
          'sin cantidad propia';
    case 'incompatible_unit':
      final parts = _splitItemNote(detail);
      final unitMatch = RegExp('unidad «([^»]+)»').firstMatch(detail);
      final unit = unitMatch?.group(1)?.trim() ?? 'documentada';
      final body =
          'la unidad «$unit» no tiene equivalencia validada a g, ml o piezas';
      final item = parts?.item;
      return item == null ? _capitalize(body) : '$item: $body';
    case 'mixed_units':
      final unitMatch = RegExp(
        'se elige «([^»]+)»',
        caseSensitive: false,
      ).firstMatch(detail);
      final unit = unitMatch?.group(1)?.trim();
      if (unit != null && unit.isNotEmpty) {
        return 'Unidades mixtas en el documento; se conserva $unit y no se '
            'convierten las demás medidas sin equivalencia validada';
      }
      return 'Unidades mixtas en el documento; no se convierten las demás '
          'medidas sin equivalencia validada';
    case 'preparation_block_pending':
      return 'Preparación documentada como ingrediente; el menú no genera '
          'una receta calculable';
    case 'duplicate_ingredient':
      return detail.isEmpty
          ? 'Ingrediente repetido en la preparación; revisión pendiente'
          : _cleanTechnicalText(detail);
    default:
      return _cleanTechnicalText(detail);
  }
}

({String item, String note})? _splitItemNote(String detail) {
  final match = RegExp(
    r'^(.+?) \((.+)\)$',
    dotAll: true,
  ).firstMatch(detail.trim());
  if (match == null) {
    return null;
  }
  return (item: match.group(1)!.trim(), note: match.group(2)!.trim());
}

String _friendlyUnit(String unit) {
  final normalized = unit.trim();
  if (normalized == 'piece') {
    return 'piezas';
  }
  return normalized;
}

String _cleanTechnicalText(String input) {
  var text = input.trim();
  text = text.replaceAll('ingredients.json', 'el catálogo de ingredientes');
  text = text.replaceAll('unidad canónica', 'unidad de la app');
  text = text.replaceAll('ocurrencia', 'entrada');
  text = text.replaceAll('convertido a piece', 'convertido a piezas');
  text = text.replaceAll(RegExp(r'\bpiece\b'), 'piezas');
  text = text.replaceAll(RegExp(r'g/ml/piezas?'), 'g, ml o piezas');
  text = text.replaceAll(RegExp(r'[a-z]+_[a-z]+'), '');
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  text = text.replaceAllMapped(
    RegExp(r'\s+([,;.])'),
    (match) => match.group(1)!,
  );
  if (text.startsWith(':')) {
    text = text.substring(1).trim();
  }
  return _capitalize(text);
}

String _capitalize(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) {
    return trimmed;
  }
  return '${trimmed[0].toUpperCase()}${trimmed.substring(1)}';
}
