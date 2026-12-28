final class OptimizerDecimal implements Comparable<OptimizerDecimal> {
  OptimizerDecimal._(this._unscaled, this._scale);

  factory OptimizerDecimal.fromInt(int value) =>
      OptimizerDecimal._(BigInt.from(value), 0);

  factory OptimizerDecimal.parse(String source) {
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
    return OptimizerDecimal._normalized(unscaled, scale);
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

  OptimizerDecimal operator -() => OptimizerDecimal._(-_unscaled, _scale);

  OptimizerDecimal operator +(OptimizerDecimal other) {
    final scale = _scale > other._scale ? _scale : other._scale;
    final left = _unscaled * _pow10(scale - _scale);
    final right = other._unscaled * _pow10(scale - other._scale);
    return OptimizerDecimal._normalized(left + right, scale);
  }

  OptimizerDecimal operator -(OptimizerDecimal other) => this + (-other);

  OptimizerDecimal operator *(OptimizerDecimal other) =>
      OptimizerDecimal._normalized(
        _unscaled * other._unscaled,
        _scale + other._scale,
      );

  @override
  int compareTo(OptimizerDecimal other) {
    final scale = _scale > other._scale ? _scale : other._scale;
    final left = _unscaled * _pow10(scale - _scale);
    final right = other._unscaled * _pow10(scale - other._scale);
    return left.compareTo(right);
  }

  bool operator <(OptimizerDecimal other) => compareTo(other) < 0;
  bool operator <=(OptimizerDecimal other) => compareTo(other) <= 0;
  bool operator >(OptimizerDecimal other) => compareTo(other) > 0;
  bool operator >=(OptimizerDecimal other) => compareTo(other) >= 0;

  static OptimizerDecimal _normalized(BigInt unscaled, int scale) {
    if (scale < 0) {
      unscaled *= _pow10(-scale);
      scale = 0;
    }
    if (unscaled == BigInt.zero) {
      return OptimizerDecimal._(BigInt.zero, 0);
    }
    while (scale > 0 && unscaled % _ten == BigInt.zero) {
      unscaled ~/= _ten;
      scale--;
    }
    return OptimizerDecimal._(unscaled, scale);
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
      other is OptimizerDecimal &&
      _unscaled == other._unscaled &&
      _scale == other._scale;

  @override
  int get hashCode => Object.hash(_unscaled, _scale);
}
