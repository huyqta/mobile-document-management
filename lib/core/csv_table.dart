import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:csv/csv.dart';

class CsvTable {
  const CsvTable(this.header, this.rows, this.columnCount);
  final List<String> header;
  final List<List<String>> rows;
  final int columnCount;

  /// Đọc file ở isolate riêng để file lớn không làm khựng giao diện.
  static Future<CsvTable> load(String path) =>
      Isolate.run(() => parse(decodeText(File(path).readAsBytesSync())));

  static CsvTable parse(String text) {
    final raw = Csv().decode(text);
    final rows = [
      for (final r in raw) [for (final cell in r) '${cell ?? ''}'],
    ];
    if (rows.isEmpty) return const CsvTable([], [], 0);
    // Các dòng có thể lệch số cột; lấy số cột lớn nhất để không mất dữ liệu.
    final columns = rows.fold(0, (m, r) => r.length > m ? r.length : m);
    return CsvTable(rows.first, rows.sublist(1), columns);
  }

  String headerAt(int c) => c < header.length ? header[c] : 'Cột ${c + 1}';

  /// Chỉ số các dòng khớp [query], sắp theo [sortColumn] nếu có.
  List<int> view({String query = '', int? sortColumn, bool ascending = true}) {
    final q = query.toLowerCase();
    final idx = [
      for (var i = 0; i < rows.length; i++)
        if (q.isEmpty || rows[i].any((c) => c.toLowerCase().contains(q))) i,
    ];
    if (sortColumn != null) {
      final sign = ascending ? 1 : -1;
      String cell(int r) => sortColumn < rows[r].length ? rows[r][sortColumn] : '';
      // Parse số một lần cho mỗi dòng thay vì trong từng phép so sánh.
      final numbers = {for (final r in idx) r: num.tryParse(cell(r).trim())};
      idx.sort((a, b) {
        final x = numbers[a], y = numbers[b];
        final int c;
        if (x != null && y != null) {
          c = x.compareTo(y);
        } else if (x != null || y != null) {
          c = x != null ? -1 : 1; // số đứng trước chữ, để thứ tự luôn nhất quán
        } else {
          c = cell(a).toLowerCase().compareTo(cell(b).toLowerCase());
        }
        return c != 0 ? c * sign : a.compareTo(b);
      });
    }
    return idx;
  }
}

/// Đoán bảng mã: BOM UTF-8/UTF-16, rồi UTF-8, cuối cùng Latin-1.
String decodeText(Uint8List b) {
  if (b.length >= 2 && ((b[0] == 0xFF && b[1] == 0xFE) || (b[0] == 0xFE && b[1] == 0xFF))) {
    final data = ByteData.sublistView(b, 2);
    final endian = b[0] == 0xFF ? Endian.little : Endian.big;
    return String.fromCharCodes([
      for (var i = 0; i + 1 < data.lengthInBytes; i += 2) data.getUint16(i, endian),
    ]);
  }
  try {
    final s = utf8.decode(b);
    return s.startsWith('\uFEFF') ? s.substring(1) : s;
  } on FormatException {
    return latin1.decode(b);
  }
}
