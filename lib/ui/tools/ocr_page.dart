import 'dart:convert';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../services/files.dart';
import '../../services/ocr_service.dart';
import '../common.dart';

class OcrPageTool extends StatefulWidget {
  const OcrPageTool({super.key});
  @override
  State<OcrPageTool> createState() => _OcrPageToolState();
}

class _OcrPageToolState extends State<OcrPageTool> with Busy {
  final _ocr = OcrService();
  final _text = TextEditingController();
  final _notes = <String>[];
  String _name = 'ocr';
  bool _cancel = false;
  bool _done = false;

  @override
  void dispose() {
    _cancel = true;
    // Nếu còn trang đang nhận dạng thì _recognize sẽ tự đóng khi dừng.
    if (!busy) _ocr.close();
    _text.dispose();
    super.dispose();
  }

  Future<void> _recognize(Future<void> Function(void Function(String) emit) task) => run(() async {
    _cancel = false;
    _text.clear();
    setState(() {
      _notes.clear();
      _done = false;
    });
    final parts = <String>[];
    try {
      await task((t) {
        parts.add(t);
        if (mounted) _text.text = parts.join('\n\n');
      });
      if (mounted) setState(() => _done = true);
    } finally {
      if (!mounted) await _ocr.close();
    }
  });

  Future<void> _images(List<String> paths) async {
    if (paths.isEmpty) return;
    _name = baseName(paths.first);
    await _recognize((emit) async {
      for (final (i, path) in paths.indexed) {
        if (_cancel) return;
        emit(await _ocr.image(path));
        report(i + 1, paths.length);
      }
    });
  }

  Future<void> _camera() async {
    try {
      final shot = await ImagePicker().pickImage(source: ImageSource.camera);
      if (shot != null) await _images([shot.path]);
    } catch (e) {
      if (mounted) toast(context, 'Không mở được máy ảnh: ${describeError(e)}');
    }
  }

  Future<void> _pdf() async {
    final paths = await pickPaths(['pdf'], multiple: false);
    if (paths.isEmpty) return;
    _name = baseName(paths.first);
    await _recognize((emit) async {
      if (!mounted) return;
      final f = await openPdf(context, paths.first);
      try {
        final total = f.doc.pages.length;
        var layer = 0;
        await for (final page in _ocr.pdf(f.doc)) {
          if (page.fromTextLayer) layer++;
          emit('— Trang ${page.number} —\n${page.text}');
          report(page.number, total);
          if (_cancel) break;
        }
        if (layer > 0) {
          _notes.add('$layer trang có sẵn lớp chữ nên được lấy trực tiếp, không cần OCR.');
        }
      } finally {
        await f.doc.dispose();
      }
    });
  }

  Future<void> _share(BuildContext c) async {
    final path = await WorkFiles.newPath('$_name.txt');
    await File(path).writeAsString(_text.text, encoding: utf8);
    if (c.mounted) await shareFiles(c, [path]);
  }

  @override
  Widget build(BuildContext context) => ToolScaffold(
    title: 'OCR',
    children: [
      const Text(
        'Nhận dạng ngay trên máy, dùng được khi không có mạng. '
        'Hỗ trợ tiếng Việt, tiếng Anh và các ngôn ngữ dùng chữ Latin.',
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('Chụp'),
            onPressed: busy ? null : _camera,
          ),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.image_outlined),
            label: const Text('Ảnh'),
            onPressed: busy ? null : () async => _images(await pickImages(context)),
          ),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('PDF'),
            onPressed: busy ? null : _pdf,
          ),
        ],
      ),
      busyBar(),
      if (busy) OutlinedButton(onPressed: () => _cancel = true, child: const Text('Dừng')),
      for (final n in _notes) Text(n),
      if (_done && _text.text.trim().isEmpty)
        const Text('Không tìm thấy chữ. Hãy thử ảnh rõ nét, đủ sáng và chụp thẳng góc hơn.'),
      if (_text.text.isNotEmpty) ...[
        TextField(
          controller: _text,
          minLines: 8,
          maxLines: 18,
          decoration: InputDecoration(labelText: 'Kết quả (sửa được) – ${p.basename(_name)}'),
        ),
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.copy_rounded),
                label: const Text('Sao chép'),
                onPressed: () => copyText(context, _text.text),
              ),
            ),
            Expanded(
              child: Builder(
                builder: (c) => OutlinedButton.icon(
                  icon: const Icon(Icons.ios_share),
                  label: const Text('Xuất .txt'),
                  onPressed: () => _share(c),
                ),
              ),
            ),
          ],
        ),
      ],
    ],
  );
}
