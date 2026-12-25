import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_toolkit/services/clipboard_store.dart';

class MemoryKv implements SecureKv {
  final data = <String, String>{};
  @override
  Future<Map<String, String>> readAll() async => Map.of(data);
  @override
  Future<void> write(String k, String v) async => data[k] = v;
  @override
  Future<void> delete(String k) async => data.remove(k);
}

void main() {
  late MemoryKv kv;
  late DateTime now;
  late ClipboardStore store;
  ClipboardStore open() => ClipboardStore(kv, now: () => now);

  setUp(() {
    kv = MemoryKv();
    now = DateTime(2026);
    store = open();
  });

  test('lưu, chống trùng, đọc lại sau khi mở app', () async {
    expect(await store.add('xin chào'), AddResult.added);
    now = now.add(const Duration(minutes: 1));
    await store.add('hai');
    now = now.add(const Duration(minutes: 1));
    expect(await store.add('xin chào'), AddResult.duplicate);
    final again = open();
    await again.load();
    expect(again.items.map((i) => i.text), ['xin chào', 'hai']);
  });

  test('mặc định không ghi dữ liệu nhạy cảm xuống bộ nhớ', () async {
    expect(await store.add('Abcd1234!'), AddResult.skippedSensitive);
    expect(await store.add('bình thường', markedSensitive: true), AddResult.skippedSensitive);
    expect(kv.data, isEmpty);
  });

  test('nếu cho phép, mục nhạy cảm hết hạn sau 5 phút, không ghim hay gia hạn được', () async {
    await store.updateSettings(const ClipSettings(keepSensitive: true));
    await store.add('123456');
    await store.togglePin(store.items.single);
    expect(store.items.single.pinned, isFalse);
    now = now.add(const Duration(minutes: 4));
    await store.add('123456');
    now = now.add(const Duration(minutes: 1));
    await store.prune();
    expect(store.items, isEmpty);
    expect(kv.data.keys, ['settings']);
  });

  test('tắt lưu nhạy cảm thì xóa ngay các mục đã có', () async {
    await store.updateSettings(const ClipSettings(keepSensitive: true));
    await store.add('123456');
    await store.updateSettings(const ClipSettings());
    expect(store.items, isEmpty);
  });

  test('giới hạn số mục, mục ghim được giữ', () async {
    await store.updateSettings(const ClipSettings(maxItems: 3));
    await store.add('mục ghim');
    await store.togglePin(store.items.single);
    for (var i = 0; i < 6; i++) {
      now = now.add(const Duration(seconds: 1));
      await store.add('dòng $i');
    }
    expect(store.items.map((i) => i.text), ['mục ghim', 'dòng 5', 'dòng 4', 'dòng 3']);
    expect(kv.data.length, 5);
  });

  test('hết hạn theo ngày, quá dài, xóa hết', () async {
    expect(await store.add('a ' * 6000), AddResult.tooLong);
    await store.add('cũ rồi');
    now = now.add(const Duration(days: 7));
    await store.prune();
    expect(store.items, isEmpty);
    await store.add('mới');
    await store.clear();
    expect(kv.data, isEmpty);
  });

  test('cấu hình hỏng thì bật khóa để an toàn', () {
    expect(ClipSettings.decode('hỏng').requireAuth, isTrue);
  });
}
