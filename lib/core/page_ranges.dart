/// Phân tích chuỗi như "1-3, 5, 8-" thành các nhóm trang (đánh số từ 1).
/// Mỗi phần giữa dấu phẩy là một nhóm. Ném [FormatException] nếu sai.
List<List<int>> parsePageRanges(String input, int pageCount) {
  final groups = <List<int>>[];
  for (final part in input.split(RegExp('[,;]'))) {
    final p = part.trim();
    if (p.isEmpty) continue;
    final m = RegExp(r'^(\d+)?\s*(-)?\s*(\d+)?$').firstMatch(p);
    if (m == null || (m[1] == null && m[3] == null)) throw FormatException('Không hiểu "$p"');
    final hasDash = m[2] != null;
    if (!hasDash && m[1] != null && m[3] != null) throw FormatException('Không hiểu "$p"');
    final from = int.parse(m[1] ?? (hasDash ? '1' : m[3]!));
    final to = hasDash ? int.parse(m[3] ?? '$pageCount') : from;
    if (from < 1 || to > pageCount || from > to) {
      throw FormatException('"$p" nằm ngoài khoảng 1–$pageCount');
    }
    groups.add([for (var i = from; i <= to; i++) i]);
  }
  if (groups.isEmpty) throw const FormatException('Chưa nhập trang nào');
  return groups;
}

/// Tên ngắn cho một nhóm trang: liền nhau thì "2-4", rời thì "2_4".
String pageLabel(List<int> pages) {
  if (pages.length == 1) return '${pages.first}';
  final contiguous = pages.last - pages.first == pages.length - 1;
  if (contiguous) return '${pages.first}-${pages.last}';
  return pages.length <= 6 ? pages.join('_') : '${pages.first}_va_${pages.length - 1}_trang_khac';
}

List<List<int>> everyN(int n, int pageCount) => [
  for (var s = 1; s <= pageCount; s += n) [for (var i = s; i < s + n && i <= pageCount; i++) i],
];
