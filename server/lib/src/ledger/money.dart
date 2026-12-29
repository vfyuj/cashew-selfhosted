/// The wire format is the existing Drift number. Store its round-trip decimal
/// representation and sum at the most precise scale in the set. Do not round
/// historical fractional units (including FX conversions) to two places.
class DecimalSum {
  BigInt _units = BigInt.zero;
  int _scale = 0;
  void add(String raw) {
    final pieces = raw.toLowerCase().split('e');
    final exponent = pieces.length == 2 ? int.parse(pieces.last) : 0;
    final mantissa = pieces.first.split('.');
    final scale = (mantissa.length == 2 ? mantissa.last.length : 0) - exponent;
    if (_scale < scale) {
      _units *= BigInt.from(10).pow(scale - _scale);
      _scale = scale;
    }
    _units +=
        BigInt.parse(mantissa.join()) * BigInt.from(10).pow(_scale - scale);
  }

  @override
  String toString() {
    if (_scale == 0) return _units.toString();
    final digits = _units.abs().toString().padLeft(_scale + 1, '0');
    final point = digits.length - _scale;
    return '${_units.isNegative ? '-' : ''}${digits.substring(0, point)}.${digits.substring(point)}';
  }
}
