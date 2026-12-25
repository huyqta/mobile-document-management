import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Quản lý file tạm. Mọi thứ nằm dưới một thư mục và bị xóa khi mở app, để
/// tài liệu của người dùng không tồn đọng trong cache.
class WorkFiles {
  WorkFiles._();

  static Directory? _root;
  static int _seq = 0;

  /// Dùng trong test, nơi không có path_provider.
  static set root(Directory d) => _root = d;

  static Future<Directory> _dir() async =>
      _root ??= Directory(p.join((await getTemporaryDirectory()).path, 'work'));

  static Future<void> cleanUp() async {
    final d = await _dir();
    if (d.existsSync()) await d.delete(recursive: true);
  }

  /// Đường dẫn mới, giữ nguyên [name] để file chia sẻ ra có tên dễ đọc.
  static Future<String> newPath(String name) async {
    final d = Directory(
      p.join((await _dir()).path, '${DateTime.now().microsecondsSinceEpoch}_${_seq++}'),
    );
    await d.create(recursive: true);
    return p.join(d.path, name.replaceAll(RegExp(r'[/\\:*?"<>|\x00]'), '_'));
  }

  /// Android trả về content:// thay vì đường dẫn, nên chép theo luồng ra file
  /// tạm; các thư viện native bên dưới đều cần đường dẫn thật.
  static Future<String> materialize(PlatformFile f) async {
    if (f.path case final path?) return path;
    final out = await newPath(f.name);
    await f.readAsByteStream().cast<List<int>>().pipe(File(out).openWrite());
    return out;
  }
}

String baseName(String path) => p.basenameWithoutExtension(path);
