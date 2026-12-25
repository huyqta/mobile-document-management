import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

String encodeBase64(List<int> bytes, {bool urlSafe = false}) =>
    urlSafe ? base64Url.encode(bytes).replaceAll('=', '') : base64.encode(bytes);

/// Chấp nhận cả dạng chuẩn, URL-safe, thiếu padding, có xuống dòng và data URI.
Uint8List decodeBase64(String input) {
  var s = input.trim();
  final comma = s.indexOf(',');
  if (s.startsWith('data:') && comma > 0) s = s.substring(comma + 1);
  return base64.decode(base64.normalize(s.replaceAll(RegExp(r'\s'), '')));
}

/// Trả về chuỗi nếu bytes là UTF-8 hợp lệ, ngược lại null (dữ liệu nhị phân).
String? tryUtf8(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return null;
  }
}

class Hashes {
  const Hashes(this.md5Hex, this.sha256Hex, this.sha512Hex);
  final String md5Hex;
  final String sha256Hex;
  final String sha512Hex;

  Map<String, String> get asMap => {'MD5': md5Hex, 'SHA-256': sha256Hex, 'SHA-512': sha512Hex};

  static Hashes ofText(String text) {
    final b = utf8.encode(text);
    return Hashes('${md5.convert(b)}', '${sha256.convert(b)}', '${sha512.convert(b)}');
  }

  /// Đọc file theo từng khối trong isolate riêng, tính cả 3 hash trong một lượt
  /// đọc. Bộ nhớ dùng không phụ thuộc kích thước file.
  static Future<Hashes> ofFile(String path) => Isolate.run(() {
    final outs = [_DigestSink(), _DigestSink(), _DigestSink()];
    final ins = [
      md5.startChunkedConversion(outs[0]),
      sha256.startChunkedConversion(outs[1]),
      sha512.startChunkedConversion(outs[2]),
    ];
    final file = File(path).openSync();
    try {
      final buffer = Uint8List(1 << 18);
      int n;
      while ((n = file.readIntoSync(buffer)) > 0) {
        final chunk = Uint8List.sublistView(buffer, 0, n);
        for (final s in ins) {
          s.add(chunk);
        }
      }
    } finally {
      file.closeSync();
    }
    for (final s in ins) {
      s.close();
    }
    return Hashes('${outs[0].value}', '${outs[1].value}', '${outs[2].value}');
  });
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
