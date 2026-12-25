import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocket_toolkit/app.dart';
import 'package:pocket_toolkit/services/clipboard_store.dart';

import 'clipboard_store_test.dart' show MemoryKv;

void main() {
  const channel = MethodChannel('pocket_toolkit/clipboard');
  final calls = <MethodCall>[];
  late ClipboardStore store;
  Map<String, Object?>? clip;

  setUp(() {
    calls.clear();
    clip = null;
    store = ClipboardStore(MemoryKv());
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (c) async {
        calls.add(c);
        return switch (c.method) {
          'read' => clip,
          'changeToken' => '1',
          _ => null,
        };
      },
    );
  });

  Future<void> open(WidgetTester t, String tool, {double textScale = 1, Size? size}) async {
    t.view.physicalSize = size ?? const Size(360, 640); // máy nhỏ để lộ lỗi tràn
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    await t.pumpWidget(ToolkitApp(clipboard: store));
    await t.pump(const Duration(seconds: 1));
    await t.enterText(find.byType(TextField), tool);
    await t.pump();
    await t.tap(find.widgetWithText(InkWell, tool).first);
    await t.pumpAndSettle();
  }

  // Mỗi màn hình phải dựng được, không tràn, cả khi người dùng phóng to chữ.
  for (final tool in [
    'PDF Toolkit', 'OCR', 'Nén ảnh', 'Đổi định dạng', 'Đổi kích thước', 'Metadata', 'Văn bản', //
    'JSON', 'CSV', 'Regex', 'Clipboard', 'Base64', 'Hash', 'UUID', 'Timestamp', 'Mật khẩu',
  ]) {
    for (final scale in [1.0, 1.6]) {
      testWidgets('mở $tool, cỡ chữ $scale', (t) async {
        await open(t, tool, textScale: scale);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('đếm từ và đổi hoa', (t) async {
    await open(t, 'Văn bản');
    await t.enterText(find.byType(TextField), 'xin  chào');
    await t.pump();
    expect(find.text('2'), findsOneWidget);
    await t.ensureVisible(find.text('Gộp khoảng trắng'));
    await t.tap(find.text('Gộp khoảng trắng'));
    await t.pump();
    expect(find.text('xin chào'), findsOneWidget);
  });

  testWidgets('base64 hai chiều', (t) async {
    await open(t, 'Base64');
    await t.enterText(find.byType(TextField), 'Việt');
    await t.pump();
    expect(find.text('Vmnhu4d0'), findsOneWidget);
    await t.tap(find.text('Giải mã'));
    await t.enterText(find.byType(TextField), 'Vmnhu4d0');
    await t.pump();
    expect(find.text('Việt'), findsOneWidget);
    await t.enterText(find.byType(TextField), '***');
    await t.pump();
    expect(find.text('Không phải Base64 hợp lệ'), findsOneWidget);
  });

  testWidgets('mật khẩu được sao chép kèm cờ nhạy cảm và tự xóa', (t) async {
    await open(t, 'Mật khẩu');
    expect(calls.any((c) => c.method == 'setSecure' && c.arguments == true), isTrue);
    await t.tap(find.text('Sao chép'));
    await t.pump();
    final w = calls.lastWhere((c) => c.method == 'write').arguments as Map;
    expect(w['sensitive'], isTrue);
    expect((w['text'] as String).length, 16);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(calls.any((c) => c.method == 'setSecure' && c.arguments == false), isTrue);
    await t.pump(const Duration(seconds: 61));
  });

  testWidgets('clipboard: lưu mục thường, từ chối mục nhạy cảm', (t) async {
    await open(t, 'Clipboard');
    clip = {'text': 'ghi chú họp', 'sensitive': false};
    await t.tap(find.text('Lưu clipboard'));
    await t.pumpAndSettle();
    expect(find.text('ghi chú họp'), findsOneWidget);
    clip = {'text': 'Abcd1234!', 'sensitive': false};
    await t.tap(find.text('Lưu clipboard'));
    await t.pumpAndSettle();
    expect(find.text('Trông như dữ liệu nhạy cảm nên không lưu'), findsOneWidget);
    expect(find.text('Abcd1234!'), findsNothing);
    await t.tap(find.byTooltip('Cài đặt'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('clipboard bị khóa không lộ nội dung', (t) async {
    await store.add('nội dung riêng');
    await store.updateSettings(const ClipSettings(requireAuth: true));
    await open(t, 'Clipboard');
    expect(find.text('Mở khóa'), findsOneWidget);
    expect(find.text('nội dung riêng'), findsNothing);
  });

  testWidgets('không đọc nội dung clipboard khi chưa được phép', (t) async {
    await open(t, 'UUID');
    expect(calls.where((c) => c.method == 'read'), isEmpty);
  });
}
