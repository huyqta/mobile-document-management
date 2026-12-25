import 'dart:async';
import 'dart:isolate';

class RegexHit {
  const RegexHit(this.start, this.end, this.groups);
  final int start;
  final int end;

  /// Nhãn (số hoặc tên) và nội dung của từng capture group.
  final List<(String, String?)> groups;
}

class RegexResult {
  const RegexResult(this.hits, this.truncated, this.replaced);
  final List<RegexHit> hits;
  final bool truncated;
  final String? replaced;
}

class RegexTimeout implements Exception {
  @override
  String toString() =>
      'Biểu thức chạy quá lâu nên đã bị dừng. Có thể do backtracking, ví dụ (a+)+b.';
}

const _maxHits = 1000;

/// Chạy regex trong isolate riêng và hủy isolate khi quá hạn.
///
/// Regex do người dùng nhập có thể backtrack theo cấp số mũ. Chạy trên UI
/// isolate thì app sẽ treo và không có cách nào ngắt; isolate thì hủy được.
Future<RegexResult> runRegex({
  required String pattern,
  required String input,
  String? replacement,
  bool caseSensitive = true,
  bool multiLine = false,
  bool dotAll = false,
  bool unicode = true,
  Duration timeout = const Duration(seconds: 2),
}) async {
  // Biên dịch trước ở đây để lỗi cú pháp (FormatException) ném thẳng cho UI.
  RegExp(pattern, unicode: unicode);

  final port = ReceivePort();
  final isolate = await Isolate.spawn(_run, (
    port.sendPort,
    pattern,
    input,
    replacement,
    (caseSensitive, multiLine, dotAll, unicode),
  ), onError: port.sendPort);
  try {
    final msg = await port.first.timeout(timeout, onTimeout: () => throw RegexTimeout());
    if (msg is RegexResult) return msg;
    throw StateError('${(msg as List).first}');
  } finally {
    isolate.kill(priority: Isolate.immediate);
    port.close();
  }
}

void _run((SendPort, String, String, String?, (bool, bool, bool, bool)) m) {
  final (port, pattern, input, replacement, (cs, ml, da, uni)) = m;
  final re = RegExp(pattern, caseSensitive: cs, multiLine: ml, dotAll: da, unicode: uni);
  final hits = <RegexHit>[];
  var truncated = false;
  for (final x in re.allMatches(input)) {
    if (hits.length == _maxHits) {
      truncated = true;
      break;
    }
    final names = x.groupNames.toList();
    hits.add(
      RegexHit(x.start, x.end, [
        for (var g = 1; g <= x.groupCount; g++) ('$g', x.group(g)),
        for (final n in names) (n, x.namedGroup(n)),
      ]),
    );
  }
  final replaced = replacement == null
      ? null
      : input.replaceAllMapped(re, (x) => expandReplacement(replacement, x as RegExpMatch));
  Isolate.exit(port, RegexResult(hits, truncated, replaced));
}

/// Hỗ trợ `$1`, `$&`, `$$` và `$<tên>` như JavaScript. Tham chiếu lạ giữ nguyên văn.
String expandReplacement(String template, RegExpMatch m) =>
    template.replaceAllMapped(RegExp(r'\$(\$|&|\d{1,2}|<([^>]+)>)'), (t) {
      final key = t[1]!;
      if (key == r'$') return r'$';
      if (key == '&') return m[0]!;
      if (t[2] case final name?) {
        return m.groupNames.contains(name) ? m.namedGroup(name) ?? '' : t[0]!;
      }
      final g = int.parse(key);
      return g >= 1 && g <= m.groupCount ? m[g] ?? '' : t[0]!;
    });
