import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/sensitive.dart';
import 'native_clipboard.dart';

/// Kho khóa–giá trị được mã hóa. Tách interface để test không cần thiết bị.
abstract interface class SecureKv {
  Future<Map<String, String>> readAll();
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// iOS Keychain / Android Keystore (AES-GCM). `unlocked_this_device`: chỉ đọc
/// được khi máy đang mở khóa, không theo bản sao lưu sang máy khác.
class DeviceSecureKv implements SecureKv {
  static const _s = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
      accountName: 'clipboard_history',
    ),
  );
  @override
  Future<Map<String, String>> readAll() => _s.readAll();
  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _s.delete(key: key);
}

class ClipItem {
  const ClipItem({
    required this.id,
    required this.text,
    required this.at,
    this.pinned = false,
    this.sensitiveReason,
  });

  final String id;
  final String text;
  final DateTime at;
  final bool pinned;
  final String? sensitiveReason;

  bool get sensitive => sensitiveReason != null;

  ClipItem copyWith({bool? pinned, DateTime? at}) => ClipItem(
    id: id,
    text: text,
    at: at ?? this.at,
    pinned: pinned ?? this.pinned,
    sensitiveReason: sensitiveReason,
  );

  String encode() =>
      jsonEncode({'t': text, 'a': at.millisecondsSinceEpoch, 'p': pinned, 's': sensitiveReason});

  static ClipItem? decode(String id, String raw) {
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return ClipItem(
        id: id,
        text: m['t'] as String,
        at: DateTime.fromMillisecondsSinceEpoch(m['a'] as int),
        pinned: m['p'] as bool,
        sensitiveReason: m['s'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

class ClipSettings {
  const ClipSettings({
    this.autoCapture = false,
    this.maxItems = 50,
    this.ttlDays = 7,
    this.keepSensitive = false,
    this.requireAuth = false,
  });

  final bool autoCapture;
  final int maxItems;
  final int ttlDays;
  final bool keepSensitive;
  final bool requireAuth;

  ClipSettings copyWith({
    bool? autoCapture,
    int? maxItems,
    int? ttlDays,
    bool? keepSensitive,
    bool? requireAuth,
  }) => ClipSettings(
    autoCapture: autoCapture ?? this.autoCapture,
    maxItems: maxItems ?? this.maxItems,
    ttlDays: ttlDays ?? this.ttlDays,
    keepSensitive: keepSensitive ?? this.keepSensitive,
    requireAuth: requireAuth ?? this.requireAuth,
  );

  String encode() => jsonEncode([autoCapture, maxItems, ttlDays, keepSensitive, requireAuth]);

  static ClipSettings decode(String? raw) {
    if (raw == null) return const ClipSettings();
    try {
      final [a, m, t, k, r] = jsonDecode(raw) as List;
      return ClipSettings(
        autoCapture: a as bool,
        maxItems: m as int,
        ttlDays: t as int,
        keepSensitive: k as bool,
        requireAuth: r as bool,
      );
    } catch (_) {
      // Không đọc được cấu hình thì chọn phương án an toàn nhất.
      return const ClipSettings(requireAuth: true);
    }
  }
}

enum AddResult { added, duplicate, skippedSensitive, tooLong, empty }

class ClipboardStore extends ChangeNotifier {
  ClipboardStore(this._kv, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const maxLength = 10000;
  static const sensitiveTtl = Duration(minutes: 5);
  static const _prefix = 'clip_';
  static const _settingsKey = 'settings';
  static const _tokenKey = 'last_token';

  final SecureKv _kv;
  final DateTime Function() _now;
  final List<ClipItem> _items = [];
  ClipSettings _settings = const ClipSettings();
  String? _lastToken;
  Future<void>? _loading;
  int _seq = 0;

  ClipSettings get settings => _settings;

  /// Mục ghim lên đầu, sau đó mới nhất trước.
  List<ClipItem> get items =>
      [..._items]
        ..sort((a, b) => a.pinned != b.pinned ? (a.pinned ? -1 : 1) : b.at.compareTo(a.at));

  /// Nạp một lần. Nếu lỗi (ví dụ Keychain bị khóa) thì lần gọi sau thử lại.
  Future<void> load() => _loading ??= _load().onError<Object>((e, s) {
    _loading = null;
    Error.throwWithStackTrace(e, s);
  });

  Future<void> _load() async {
    final all = await _kv.readAll();
    _settings = ClipSettings.decode(all[_settingsKey]);
    _lastToken = all[_tokenKey];
    _items.clear();
    for (final e in all.entries) {
      if (!e.key.startsWith(_prefix)) continue;
      final item = ClipItem.decode(e.key, e.value);
      if (item != null) _items.add(item);
    }
    await prune();
    notifyListeners();
  }

  /// Tự ghi khi app được mở lên, nếu người dùng đã bật.
  Future<AddResult?> captureIfChanged() async {
    await load();
    if (!_settings.autoCapture) return null;
    final token = await NativeClipboard.changeToken();
    if (token == null || token == _lastToken) return null;
    _lastToken = token;
    await _kv.write(_tokenKey, token);
    return captureNow();
  }

  Future<AddResult> captureNow() async {
    final c = await NativeClipboard.read();
    if (c == null) return AddResult.empty;
    return add(c.text, markedSensitive: c.markedSensitive);
  }

  Future<AddResult> add(String text, {bool markedSensitive = false}) async {
    await load();
    if (text.trim().isEmpty) return AddResult.empty;
    final reason = markedSensitive ? 'Được đánh dấu nhạy cảm' : detectSensitive(text);
    if (reason != null && !_settings.keepSensitive) return AddResult.skippedSensitive;
    if (text.length > maxLength) return AddResult.tooLong;

    final existing = _items.indexWhere((i) => i.text == text);
    if (existing >= 0) {
      // Không gia hạn mục nhạy cảm, nếu không nó có thể sống mãi.
      if (!_items[existing].sensitive) {
        _items[existing] = _items[existing].copyWith(at: _now());
        await _save(_items[existing]);
        notifyListeners();
      }
      return AddResult.duplicate;
    }
    final now = _now();
    final item = ClipItem(
      id: '$_prefix${now.microsecondsSinceEpoch}_${_seq++}',
      text: text,
      at: now,
      sensitiveReason: reason,
    );
    _items.add(item);
    await _save(item);
    await prune();
    notifyListeners();
    return AddResult.added;
  }

  Future<void> togglePin(ClipItem item) async {
    final i = _items.indexWhere((x) => x.id == item.id);
    if (i < 0 || item.sensitive) return; // mục nhạy cảm luôn phải hết hạn
    _items[i] = _items[i].copyWith(pinned: !_items[i].pinned);
    await _save(_items[i]);
    await prune();
    notifyListeners();
  }

  Future<void> remove(ClipItem item) async {
    _items.removeWhere((x) => x.id == item.id);
    await _kv.delete(item.id);
    notifyListeners();
  }

  Future<void> clear({bool keepPinned = false}) async {
    for (final i in _items.toList()) {
      if (keepPinned && i.pinned) continue;
      _items.remove(i);
      await _kv.delete(i.id);
    }
    notifyListeners();
  }

  Future<void> updateSettings(ClipSettings s) async {
    _settings = s;
    await _kv.write(_settingsKey, s.encode());
    if (!s.keepSensitive) {
      for (final i in _items.where((i) => i.sensitive).toList()) {
        _items.remove(i);
        await _kv.delete(i.id);
      }
    }
    await prune();
    notifyListeners();
  }

  /// Xóa mục hết hạn và mục cũ nhất vượt giới hạn. Mục ghim được giữ lại.
  Future<void> prune() async {
    final now = _now();
    bool expired(ClipItem i) => i.sensitive
        ? now.difference(i.at) >= sensitiveTtl
        : !i.pinned && now.difference(i.at) >= Duration(days: _settings.ttlDays);
    final drop = _items.where(expired).toSet();
    final loose = _items.where((i) => !i.pinned && !drop.contains(i)).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    drop.addAll(loose.skip(_settings.maxItems));
    if (drop.isEmpty) return;
    _items.removeWhere(drop.contains);
    for (final i in drop) {
      await _kv.delete(i.id);
    }
    notifyListeners();
  }

  Future<void> _save(ClipItem i) => _kv.write(i.id, i.encode());
}
