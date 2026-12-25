import 'package:flutter/widgets.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app.dart';
import 'services/clipboard_store.dart';
import 'services/files.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();
  try {
    await WorkFiles.cleanUp();
  } catch (_) {
    // Không dọn được cache thì vẫn phải mở được app.
  }
  runApp(ToolkitApp(clipboard: ClipboardStore(DeviceSecureKv())));
}
