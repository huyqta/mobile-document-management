import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'services/clipboard_store.dart';
import 'services/native_clipboard.dart';
import 'ui/home_page.dart';

class ToolkitApp extends StatefulWidget {
  const ToolkitApp({super.key, required this.clipboard});
  final ClipboardStore clipboard;

  @override
  State<ToolkitApp> createState() => _ToolkitAppState();
}

class _ToolkitAppState extends State<ToolkitApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    _onResume();
  }

  /// Android chỉ cho đọc clipboard khi cửa sổ đã có focus, mà focus đến sau sự
  /// kiện resume một chút.
  Future<void> _onResume() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    try {
      await NativeClipboard.clearIfDue();
      await widget.clipboard.captureIfChanged();
    } catch (e) {
      debugPrint('clipboard: $e');
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Pocket Toolkit',
    debugShowCheckedModeBanner: false,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    home: HomePage(clipboard: widget.clipboard),
  );

  ThemeData _theme(Brightness b) => ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B6E5F), brightness: b),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
