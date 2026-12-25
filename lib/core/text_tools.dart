import 'package:characters/characters.dart';

/// Thống kê văn bản. Ký tự được đếm theo grapheme (thứ người dùng nhìn thấy),
/// nên "ế" dạng tổ hợp hay emoji 👨‍👩‍👧 đều chỉ tính là 1.
class TextStats {
  const TextStats({
    required this.characters,
    required this.charactersNoSpaces,
    required this.words,
    required this.lines,
    required this.sentences,
  });

  final int characters;
  final int charactersNoSpaces;
  final int words;
  final int lines;
  final int sentences;

  static final _space = RegExp(r'^\s+$');
  static final _word = RegExp(
    r"[\p{L}\p{N}][\p{L}\p{M}\p{N}]*(?:['’\-_.][\p{L}\p{N}][\p{L}\p{M}\p{N}]*)*",
    unicode: true,
  );
  static final _sentenceEnd = RegExp(r'[.!?…]+(?=\s|$)');
  static final _lineBreak = RegExp(r'\r\n|\r|\n');

  factory TextStats.of(String text) {
    var total = 0;
    var spaces = 0;
    for (final c in text.characters) {
      total++;
      if (_space.hasMatch(c)) spaces++;
    }
    // Đoạn cuối không có dấu kết câu vẫn là một câu.
    final sentences = text.split(_sentenceEnd).where(_word.hasMatch).length;
    return TextStats(
      characters: total,
      charactersNoSpaces: total - spaces,
      words: _word.allMatches(text).length,
      lines: text.isEmpty ? 0 : _lineBreak.allMatches(text).length + 1,
      sentences: sentences,
    );
  }
}

/// Cắt khoảng trắng đầu/cuối mỗi dòng và gộp nhiều khoảng trắng thành một.
String collapseSpaces(String s) =>
    s.split('\n').map((l) => l.trim().replaceAll(RegExp(r'[^\S\n]+'), ' ')).join('\n').trim();

String removeAllSpaces(String s) => s.replaceAll(RegExp(r'\s+'), '');

String removeBlankLines(String s) =>
    s.split(RegExp(r'\r\n|\r|\n')).where((l) => l.trim().isNotEmpty).join('\n');

String toTitleCase(String s) => s.replaceAllMapped(RegExp(r'\S+'), (m) => _capitalize(m[0]!));

/// Viết hoa chữ cái đầu mỗi câu, phần còn lại viết thường.
String toSentenceCase(String s) => s.toLowerCase().replaceAllMapped(
  RegExp(r'(^|[.!?…]\s+|\n\s*)(\p{L}\p{M}*)', unicode: true),
  (m) => '${m[1]}${m[2]!.toUpperCase()}',
);

String _capitalize(String word) {
  final c = word.characters;
  return c.first.toUpperCase() + c.skip(1).toString().toLowerCase();
}
