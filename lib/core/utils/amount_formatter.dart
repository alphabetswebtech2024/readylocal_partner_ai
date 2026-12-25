/// Formats a monetary amount for display rounded to the nearest whole rupee
/// (e.g. `215.2` → `'215'`, `215.6` → `'216'`).
String formatRoundedAmount(dynamic raw, {String fallback = '0'}) {
  if (raw == null) return fallback;
  final num? parsed = raw is num
      ? raw
      : double.tryParse(raw.toString().replaceAll(',', '').trim());
  if (parsed == null || parsed.isNaN || parsed.isInfinite) {
    final text = raw.toString().trim();
    return text.isEmpty ? fallback : text;
  }
  return parsed.round().toString();
}
