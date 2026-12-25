import 'dart:async';

import 'package:flutter/services.dart';

class ClipContent {
  const ClipContent(this.text, {this.markedSensitive = false});
  final String text;

  /// App nguồn (hoặc chính app này) đã đánh dấu nội dung là nhạy cảm.
  final bool markedSensitive;
}

/// Cầu nối tới clipboard của hệ điều hành. Phải tự viết vì API clipboard của
/// Flutter không đọc/ghi được cờ "nhạy cảm" và không đặt được thời hạn.
class NativeClipboard {
  NativeClipboard._();
  static const _channel = MethodChannel('pocket_toolkit/clipboard');

  static const sensitiveLifetime = Duration(seconds: 60);
  static DateTime? _clearAt;
  static String? _pendingToken;
  static Timer? _timer;

  static Future<ClipContent?> read() async {
    final m = await _channel.invokeMapMethod<String, Object?>('read');
    final text = m?['text'] as String?;
    if (text == null || text.isEmpty) return null;
    return ClipContent(text, markedSensitive: m?['sensitive'] == true);
  }

  /// Giá trị đổi mỗi khi clipboard đổi. Đọc nó không lấy nội dung nên không
  /// làm iOS/Android hiện thông báo "đã dán từ…".
  static Future<String?> changeToken() => _channel.invokeMethod<String>('changeToken');

  static Future<void> write(String text, {bool sensitive = false}) async {
    await _channel.invokeMethod<void>('write', {
      'text': text,
      'sensitive': sensitive,
      'expireSeconds': sensitive ? sensitiveLifetime.inSeconds : 0,
    });
    _timer?.cancel();
    _clearAt = null;
    if (sensitive) {
      _pendingToken = await changeToken();
      _clearAt = DateTime.now().add(sensitiveLifetime);
      _timer = Timer(sensitiveLifetime, clearIfDue);
    }
  }

  /// Xóa nội dung nhạy cảm đã quá hạn, trừ khi người dùng đã copy thứ khác.
  ///
  /// iOS tự hủy theo hạn đã đặt. Android 10+ cấm app nền đụng vào clipboard,
  /// nên hàm này còn được gọi mỗi khi app quay lại màn hình.
  static Future<void> clearIfDue() async {
    final due = _clearAt;
    if (due == null || DateTime.now().isBefore(due)) return;
    final token = await changeToken();
    if (token == null) return; // chưa có quyền đọc, thử lại ở lần sau
    _clearAt = null;
    if (token == _pendingToken) await _channel.invokeMethod<void>('clear');
  }

  /// Chặn chụp màn hình (Android) và che màn hình khi chuyển app (cả hai).
  static Future<void> setSecureScreen(bool on) async {
    try {
      await _channel.invokeMethod<void>('setSecure', on);
    } on MissingPluginException {
      // Chạy trong test hoặc nền tảng khác.
    }
  }
}
