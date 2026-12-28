/// Exact decimal number represented as [BigInt] coefficient plus decimal scale.
///
/// Quantities are stored as unscaled integer units with a decimal scale, so
/// additions, subtractions and multiplications do not introduce binary
/// floating-point artifacts. Values are normalized (no trailing fractional
/// zeros) and serialized to JSON as decimal strings so JavaScript and other
/// IEEE-754 consumers do not lose precision. Deserialization accepts decimal
/// strings as well as JSON numbers for interoperability.
final class Decimal implements Comparable<Decimal> {
  Decimal._(this._unscaled, this._scale);

  factory Decimal.fromInt(int value) => Decimal._(BigInt.from(value), 0);

  factory Decimal.parse(String source) {
    if (source.isEmpty || source.length > 64) {
      throw FormatException('Invalid decimal: $source', source);
    }
    final match = _decimalPattern.firstMatch(source);
    if (match == null) {
      throw FormatException('Invalid decimal: $source', source);
    }

    final sign = match.group(1) == '-' ? -1 : 1;
    final integerPart = match.group(2)!;
    final fractionPart = match.group(3) ?? '';
    final exponentText = match.group(4);
    final exponent = exponentText == null ? 0 : int.tryParse(exponentText);
    if (exponent == null || exponent.abs() > 100) {
      throw FormatException('Invalid decimal exponent: $source', source);
    }

    var unscaled =
        BigInt.parse('$integerPart$fractionPart') * BigInt.from(sign);
    var scale = fractionPart.length - exponent;
    if (scale < 0) {
      unscaled *= _pow10(-scale);
      scale = 0;
    }
    return Decimal._normalized(unscaled, scale);
  }

  factory Decimal.fromJson(Object? value) {
    if (value is int) {
      return Decimal.fromInt(value);
    }
    if (value is double) {
      if (!value.isFinite) {
        throw const FormatException('Decimal cannot be non-finite');
      }
      return Decimal.parse(value.toString());
    }
    if (value is String) {
      return Decimal.parse(value);
    }
    throw FormatException('Expected a decimal value, got ${value.runtimeType}');
  }

  static final RegExp _decimalPattern = RegExp(
    r'^([+-]?)(\d+)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$',
  );
  static final BigInt _ten = BigInt.from(10);

  final BigInt _unscaled;
  final int _scale;

  bool get isZero => _unscaled == BigInt.zero;
  bool get isPositive => _unscaled > BigInt.zero;
  bool get isNegative => _unscaled < BigInt.zero;

  Decimal operator -() => Decimal._(-_unscaled, _scale);

  Decimal operator +(Decimal other) {
    final scale = _scale > other._scale ? _scale : other._scale;
    final left = _unscaled * _pow10(scale - _scale);
    final right = other._unscaled * _pow10(scale - other._scale);
    return Decimal._normalized(left + right, scale);
  }

  Decimal operator -(Decimal other) => this + (-other);

  Decimal operator *(Decimal other) =>
      Decimal._normalized(_unscaled * other._unscaled, _scale + other._scale);

  @override
  int compareTo(Decimal other) {
    final scale = _scale > other._scale ? _scale : other._scale;
    final left = _unscaled * _pow10(scale - _scale);
    final right = other._unscaled * _pow10(scale - other._scale);
    return left.compareTo(right);
  }

  bool operator <(Decimal other) => compareTo(other) < 0;
  bool operator <=(Decimal other) => compareTo(other) <= 0;
  bool operator >(Decimal other) => compareTo(other) > 0;
  bool operator >=(Decimal other) => compareTo(other) >= 0;

  double toDouble() => double.parse(toString());

  int ceilDivide(Decimal divisor) {
    if (!divisor.isPositive) {
      throw ArgumentError.value(
        divisor.toString(),
        'divisor',
        'must be positive',
      );
    }
    if (isNegative) {
      throw ArgumentError.value(toString(), 'dividend', 'must be >= 0');
    }
    final scale = _scale > divisor._scale ? _scale : divisor._scale;
    final numerator = _unscaled * _pow10(scale - _scale);
    final denominator = divisor._unscaled * _pow10(scale - divisor._scale);
    final quotient = numerator ~/ denominator;
    final remainder = numerator % denominator;
    return (remainder == BigInt.zero ? quotient : quotient + BigInt.one)
        .toInt();
  }

  String toJson() => toString();

  static Decimal _normalized(BigInt unscaled, int scale) {
    if (scale < 0) {
      unscaled *= _pow10(-scale);
      scale = 0;
    }
    if (unscaled == BigInt.zero) {
      return Decimal._(BigInt.zero, 0);
    }
    while (scale > 0 && unscaled % _ten == BigInt.zero) {
      unscaled ~/= _ten;
      scale--;
    }
    return Decimal._(unscaled, scale);
  }

  static BigInt _pow10(int exponent) => _ten.pow(exponent);

  @override
  String toString() {
    final negative = _unscaled.isNegative;
    final digits = _unscaled.abs().toString();
    final String body;
    if (_scale == 0) {
      body = digits;
    } else if (digits.length <= _scale) {
      body = '0.${'0' * (_scale - digits.length)}$digits';
    } else {
      final split = digits.length - _scale;
      body = '${digits.substring(0, split)}.${digits.substring(split)}';
    }
    return negative ? '-$body' : body;
  }

  @override
  bool operator ==(Object other) =>
      other is Decimal &&
      _unscaled == other._unscaled &&
      _scale == other._scale;

  @override
  int get hashCode => Object.hash(_unscaled, _scale);
}
