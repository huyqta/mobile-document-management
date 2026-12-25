enum TimeUnit {
  seconds('giây'),
  milliseconds('mili giây'),
  microseconds('micro giây'),
  nanoseconds('nano giây');

  const TimeUnit(this.label);
  final String label;
}

class ParsedTime {
  const ParsedTime(this.utc, this.unit);
  final DateTime utc;

  /// null nếu đầu vào là chuỗi ngày giờ thay vì số.
  final TimeUnit? unit;
}

/// Nhận Unix timestamp (tự đoán đơn vị theo độ lớn) hoặc chuỗi ISO-8601.
/// Trả về null nếu không hiểu được hoặc ngoài phạm vi DateTime.
ParsedTime? parseTime(String input) {
  final s = input.trim();
  if (RegExp(r'^[+-]?\d+(\.\d+)?$').hasMatch(s)) {
    // Phần thập phân chỉ có nghĩa với giây, ví dụ 1700000000.5
    if (s.contains('.')) {
      final v = double.parse(s);
      if (v.abs() > 8e12) return null;
      return ParsedTime(
        DateTime.fromMicrosecondsSinceEpoch((v * 1e6).round(), isUtc: true),
        TimeUnit.seconds,
      );
    }
    final v = int.tryParse(s);
    if (v == null) return null;
    final a = v.abs();
    final (unit, micros) = switch (a) {
      < 100000000000 => (TimeUnit.seconds, v * 1000000),
      < 100000000000000 => (TimeUnit.milliseconds, v * 1000),
      < 100000000000000000 => (TimeUnit.microseconds, v),
      _ => (TimeUnit.nanoseconds, v ~/ 1000),
    };
    return ParsedTime(DateTime.fromMicrosecondsSinceEpoch(micros, isUtc: true), unit);
  }
  final d = DateTime.tryParse(s);
  return d == null ? null : ParsedTime(d.toUtc(), null);
}

/// ISO-8601 kèm độ lệch múi giờ, ví dụ 2026-01-02T03:04:05+07:00
String isoWithOffset(DateTime d) {
  final base = d.toIso8601String();
  if (d.isUtc) return base;
  final o = d.timeZoneOffset;
  String two(int n) => n.toString().padLeft(2, '0');
  final m = o.inMinutes.abs();
  return '$base${o.isNegative ? '-' : '+'}${two(m ~/ 60)}:${two(m % 60)}';
}
