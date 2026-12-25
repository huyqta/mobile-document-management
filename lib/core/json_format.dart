import 'dart:convert';

class JsonError implements Exception {
  const JsonError(this.message, this.line, this.column);
  final String message;
  final int line;
  final int column;
  @override
  String toString() => 'Dòng $line, cột $column: $message';
}

/// Kiểm tra cú pháp; ném [JsonError] kèm vị trí dòng/cột nếu sai.
void validateJson(String source) {
  try {
    jsonDecode(source);
  } on FormatException catch (e) {
    final offset = (e.offset ?? source.length).clamp(0, source.length);
    final before = source.substring(0, offset);
    final line = '\n'.allMatches(before).length + 1;
    final column = offset - (before.lastIndexOf('\n') + 1) + 1;
    throw JsonError(e.message, line, column);
  }
}

/// Định dạng lại JSON bằng cách duyệt token thay vì decode rồi encode.
///
/// Decode/encode sẽ làm hỏng dữ liệu một cách âm thầm: số lớn hơn 64-bit mất
/// chính xác, `1e2` thành `100.0`, khóa trùng bị mất. Ở đây mọi token giữ
/// nguyên văn, chỉ khoảng trắng thay đổi. [indent] = 0 nghĩa là minify.
String formatJson(String source, {int indent = 2}) {
  validateJson(source);
  final out = StringBuffer();
  var depth = 0;
  var i = 0;

  void newline() {
    if (indent == 0) return;
    out.write('\n');
    out.write(' ' * (indent * depth));
  }

  int skipSpace(int p) {
    while (p < source.length && ' \t\r\n'.contains(source[p])) {
      p++;
    }
    return p;
  }

  while ((i = skipSpace(i)) < source.length) {
    final ch = source[i];
    switch (ch) {
      case '{' || '[':
        final next = skipSpace(i + 1);
        // Object/array rỗng giữ trên một dòng.
        if (source[next] == '}' || source[next] == ']') {
          out.write(ch + source[next]);
          i = next + 1;
        } else {
          out.write(ch);
          depth++;
          newline();
          i++;
        }
      case '}' || ']':
        depth--;
        newline();
        out.write(ch);
        i++;
      case ',':
        out.write(ch);
        newline();
        i++;
      case ':':
        out.write(indent == 0 ? ':' : ': ');
        i++;
      case '"':
        final start = i++;
        while (source[i] != '"') {
          i += source[i] == r'\' ? 2 : 1;
        }
        i++;
        out.write(source.substring(start, i));
      default: // số, true, false, null
        final start = i;
        while (i < source.length && !' \t\r\n,:]}'.contains(source[i])) {
          i++;
        }
        out.write(source.substring(start, i));
    }
  }
  return out.toString();
}
