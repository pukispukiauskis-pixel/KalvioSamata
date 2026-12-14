String formatDecimal(double value, {int decimals = 2}) {
  return value.toStringAsFixed(decimals).replaceAll('.', ',');
}

String formatCompactNumber(double value) {
  if (value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  final formatted = value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  return formatted.replaceFirst(RegExp(r'\.$'), '').replaceAll('.', ',');
}

String formatDate(DateTime date) {
  final year = date.year.toString().padLeft(4, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

double parseNonNegativeDouble(String raw, {double fallback = 0.0}) {
  final normalized = raw.trim().replaceAll(',', '.');
  if (normalized.isEmpty) {
    return fallback;
  }
  final parsed = double.tryParse(normalized);
  if (parsed == null || parsed.isNaN || parsed.isInfinite || parsed < 0) {
    return fallback;
  }
  return parsed;
}
