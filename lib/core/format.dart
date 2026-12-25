String formatBytes(int b) {
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
  return '${(b / 1024 / 1024).toStringAsFixed(2)} MB';
}

/// Ví dụ "−42%" hoặc "+5%".
String formatChange(int before, int after) {
  if (before == 0) return '';
  final p = ((after - before) * 100 / before).round();
  return p > 0 ? '+$p%' : '−${p.abs()}%';
}
