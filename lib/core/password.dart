import 'dart:math';

class PasswordOptions {
  const PasswordOptions({
    this.length = 16,
    this.lower = true,
    this.upper = true,
    this.digits = true,
    this.symbols = true,
    this.avoidAmbiguous = false,
  });

  final int length;
  final bool lower;
  final bool upper;
  final bool digits;
  final bool symbols;
  final bool avoidAmbiguous;

  List<String> get pools {
    String clean(String s) => avoidAmbiguous ? s.replaceAll(RegExp('[0O1lI|]'), '') : s;
    return [
      if (lower) clean('abcdefghijklmnopqrstuvwxyz'),
      if (upper) clean('ABCDEFGHIJKLMNOPQRSTUVWXYZ'),
      if (digits) clean('0123456789'),
      if (symbols) clean(r'!@#$%^&*()-_=+[]{};:,.?/|'),
    ];
  }

  /// Ước lượng entropy (bit): độ dài × log2(kích thước bảng ký tự).
  double get entropyBits {
    final n = pools.fold(0, (s, p) => s + p.length);
    return n == 0 ? 0 : length * log(n) / ln2;
  }
}

/// Sinh mật khẩu bằng nguồn ngẫu nhiên mật mã của hệ điều hành.
///
/// Dùng rejection sampling: bốc đều trên toàn bảng ký tự và bốc lại nếu thiếu
/// nhóm nào. Cách "đặt sẵn mỗi nhóm một ký tự rồi trộn" làm lệch phân bố.
String generatePassword(PasswordOptions o, {Random? random}) {
  final pools = o.pools;
  if (pools.isEmpty) throw ArgumentError('Chọn ít nhất một nhóm ký tự');
  if (o.length < pools.length) throw ArgumentError('Độ dài quá ngắn');
  final rnd = random ?? Random.secure();
  final all = pools.join();
  while (true) {
    final s = String.fromCharCodes([
      for (var i = 0; i < o.length; i++) all.codeUnitAt(rnd.nextInt(all.length)),
    ]);
    if (pools.every((p) => s.split('').any(p.contains))) return s;
  }
}
