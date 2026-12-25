/// Đoán xem đoạn văn bản có phải dữ liệu nhạy cảm không.
/// Trả về lý do để hiển thị, hoặc null nếu trông bình thường.
///
/// Đây là heuristic: có thể sót và có thể nhầm. Nó nghiêng về phía coi là nhạy
/// cảm, vì bỏ sót một mục lịch sử đỡ hại hơn lưu nhầm mật khẩu.
String? detectSensitive(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;

  if (s.contains(RegExp(r'-----BEGIN [A-Z ]*PRIVATE KEY'))) return 'Khóa riêng tư';
  if (_token.hasMatch(s)) return 'Token / API key';
  if (_labelled.hasMatch(s)) return 'Có chứa mật khẩu';

  if (RegExp(r'^\d{4,8}$').hasMatch(s) || RegExp(r'^\d{3}[ -]\d{3}$').hasMatch(s)) {
    return 'Mã OTP / PIN';
  }
  for (final m in RegExp(r'(?<!\d)\d(?:[ -]?\d){12,18}(?!\d)').allMatches(s)) {
    if (_luhn(m[0]!.replaceAll(RegExp('[ -]'), ''))) return 'Số thẻ';
  }
  if (RegExp(r'^0\d{11}$').hasMatch(s)) return 'Số CCCD';

  final words = s.split(RegExp(r'\s+'));
  if (const {12, 15, 18, 21, 24}.contains(words.length) &&
      words.every(RegExp(r'^[a-z]{3,8}$').hasMatch)) {
    return 'Cụm từ khôi phục ví';
  }
  if (words.length == 1 && _looksLikePassword(s)) return 'Có thể là mật khẩu';
  return null;
}

final _token = RegExp(
  r'(\beyJ[\w-]{8,}\.[\w-]{8,}\.[\w-]*' // JWT
  r'|\bAKIA[0-9A-Z]{16}\b' // AWS
  r'|\bgh[pousr]_\w{20,}|\bgithub_pat_\w{20,}'
  r'|\bsk-[\w-]{16,}|\bsk_live_\w{16,}'
  r'|\bAIza[\w-]{30,}'
  r'|\bxox[abprs]-[\w-]{10,})',
);

final _labelled = RegExp(
  r'(password|passwd|pwd|passcode|mật khẩu|mat khau|secret|api[_ -]?key|otp|mã pin)\s*(là|is)?\s*[:=]\s*\S+',
  caseSensitive: false,
);

bool _looksLikePassword(String s) {
  if (s.length < 8 || s.length > 64) return false;
  // URL, email và đường dẫn cũng trộn nhiều loại ký tự nhưng không phải mật khẩu.
  if (RegExp(r'^[a-zA-Z][\w+.-]*://|^www\.|^[\w.+-]+@[\w-]+\.[\w.]+$|^[~.]?/').hasMatch(s)) {
    return false;
  }
  final classes = [
    RegExp('[a-z]'),
    RegExp('[A-Z]'),
    RegExp('[0-9]'),
    RegExp(r'[^\p{L}\p{N}]', unicode: true),
  ].where(s.contains).length;
  return classes >= 3 && s.contains(RegExp(r'\d'));
}

bool _luhn(String digits) {
  if (RegExp(r'^(\d)\1*$').hasMatch(digits)) return false;
  var sum = 0;
  for (var i = 0; i < digits.length; i++) {
    var d = digits.codeUnitAt(digits.length - 1 - i) - 48;
    if (i.isOdd && (d *= 2) > 9) d -= 9;
    sum += d;
  }
  return sum % 10 == 0;
}

/// Che nội dung, chỉ chừa 2 ký tự cuối nếu đủ dài.
String mask(String s) => s.length <= 6 ? '••••••' : '••••••${s.substring(s.length - 2)}';
