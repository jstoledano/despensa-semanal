enum CanonicalUnit {
  gram('g'),
  milliliter('ml'),
  piece('piece');

  const CanonicalUnit(this.code);

  final String code;

  static CanonicalUnit fromCode(String code) {
    for (final unit in values) {
      if (unit.code == code) {
        return unit;
      }
    }
    throw FormatException('Unknown canonical unit: $code');
  }
}
