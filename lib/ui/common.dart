import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:share_plus/share_plus.dart';

import '../core/json_format.dart';
import '../services/files.dart';
import '../services/native_clipboard.dart';

const mono = TextStyle(
  fontFamily: 'monospace',
  fontFamilyFallback: ['Menlo', 'Courier'],
  fontSize: 13,
  height: 1.45,
);

void toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String describeError(Object e) => switch (e) {
  PdfPasswordException() => 'Sai mật khẩu hoặc đã bỏ qua nhập mật khẩu',
  PdfException(:final message) => 'Không xử lý được PDF: $message',
  JsonError() => '$e',
  FormatException(:final message) => message,
  FileSystemException(:final osError) when osError?.errorCode == 28 =>
    'Máy đã hết dung lượng trống',
  StateError(:final message) => message,
  _ => '$e',
};

Future<void> copyText(BuildContext context, String text, {bool sensitive = false}) async {
  await NativeClipboard.write(text, sensitive: sensitive);
  if (!context.mounted) return;
  toast(
    context,
    sensitive
        ? 'Đã sao chép, tự xóa sau ${NativeClipboard.sensitiveLifetime.inSeconds} giây'
        : 'Đã sao chép',
  );
}

class CopyButton extends StatelessWidget {
  const CopyButton(this.text, {super.key, this.sensitive = false});
  final String text;
  final bool sensitive;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Sao chép',
    icon: const Icon(Icons.copy_rounded, size: 20),
    onPressed: text.isEmpty ? null : () => copyText(context, text, sensitive: sensitive),
  );
}

/// Quản lý trạng thái "đang chạy" và báo lỗi thống nhất cho các công cụ.
mixin Busy<T extends StatefulWidget> on State<T> {
  bool busy = false;
  double? progress;

  void report(int done, int total) {
    if (mounted) setState(() => progress = total == 0 ? null : done / total);
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      progress = null;
    });
    try {
      await task();
    } catch (e, s) {
      debugPrint('$e\n$s');
      if (mounted) toast(context, describeError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget busyBar() =>
      SizedBox(height: 4, child: busy ? LinearProgressIndicator(value: progress) : null);
}

/// Khung chung: nội dung cuộn, giới hạn bề ngang để không bị dàn trải trên
/// máy tính bảng.
class ToolBody extends StatelessWidget {
  const ToolBody({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView.separated(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(16),
          itemCount: children.length,
          separatorBuilder: (_, _) => const SizedBox(height: 16),
          itemBuilder: (_, i) => children[i],
        ),
      ),
    ),
  );
}

class ToolScaffold extends StatelessWidget {
  const ToolScaffold({super.key, required this.title, required this.children, this.actions});
  final String title;
  final List<Widget> children;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title), actions: actions),
    body: ToolBody(children: children),
  );
}

/// Một dòng nhãn – giá trị có nút sao chép.
class ValueRow extends StatelessWidget {
  const ValueRow(this.label, this.value, {super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.labelMedium),
              SelectableText(value, style: mono),
            ],
          ),
        ),
        CopyButton(value),
      ],
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.icon, this.message, {super.key, this.action});
  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary),
          Text(message, textAlign: TextAlign.center),
          ?action,
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------- chọn tệp

const imageExtensions = ['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif'];

Future<List<String>> pickPaths(List<String>? extensions, {bool multiple = true}) async {
  final files = multiple
      ? await FilePicker.pickFiles(
          type: extensions == null ? FileType.any : FileType.custom,
          allowedExtensions: extensions,
        )
      : [
          ?await FilePicker.pickFile(
            type: extensions == null ? FileType.any : FileType.custom,
            allowedExtensions: extensions,
          ),
        ];
  return [for (final f in files) await WorkFiles.materialize(f)];
}

/// iOS tách thư viện ảnh và ứng dụng Tệp thành hai nơi, nên phải hỏi trước.
Future<List<String>> pickImages(BuildContext context, {bool multiple = true}) async {
  final gallery = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Thư viện ảnh'),
            onTap: () => Navigator.pop(c, true),
          ),
          ListTile(
            leading: const Icon(Icons.folder_outlined),
            title: const Text('Tệp'),
            onTap: () => Navigator.pop(c, false),
          ),
        ],
      ),
    ),
  );
  if (gallery == null) return [];
  if (!gallery) return pickPaths(imageExtensions, multiple: multiple);
  final files = multiple
      ? await FilePicker.pickFiles(type: FileType.image)
      : [?await FilePicker.pickFile(type: FileType.image)];
  return [for (final f in files) await WorkFiles.materialize(f)];
}

/// PDF đang mở kèm mật khẩu đã nhập, để mở lại không phải hỏi lần nữa.
class OpenPdf {
  OpenPdf(this.path, this.doc, this.password);
  final String path;
  final PdfDocument doc;
  final String? password;

  String get name => p.basename(path);
}

Future<OpenPdf> openPdf(BuildContext context, String path) async {
  String? password;
  final doc = await PdfDocument.openFile(
    path,
    passwordProvider: () async {
      if (!context.mounted) return null;
      return password = await askPassword(context, p.basename(path), retry: password != null);
    },
  );
  return OpenPdf(path, doc, password);
}

Future<String?> askPassword(BuildContext context, String name, {bool retry = false}) {
  var value = '';
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('PDF có mật khẩu'),
      content: TextField(
        autofocus: true,
        obscureText: true,
        onChanged: (v) => value = v,
        onSubmitted: (v) => Navigator.pop(c, v),
        decoration: InputDecoration(labelText: name, errorText: retry ? 'Sai mật khẩu' : null),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
        FilledButton(onPressed: () => Navigator.pop(c, value), child: const Text('Mở')),
      ],
    ),
  );
}

// ---------------------------------------------------------------- kết quả

Future<void> shareFiles(BuildContext context, List<String> paths) async {
  // iPad cần vị trí neo cho popover, thiếu nó thì app sẽ crash.
  final box = context.findRenderObject() as RenderBox?;
  await SharePlus.instance.share(
    ShareParams(
      files: [for (final x in paths) XFile(x)],
      sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ),
  );
}

class ResultTile extends StatelessWidget {
  const ResultTile({super.key, required this.path, required this.subtitle});
  final String path;
  final String subtitle;

  bool get _isImage =>
      imageExtensions.contains(p.extension(path).replaceFirst('.', '').toLowerCase());

  Future<void> _guard(BuildContext context, Future<String?> Function() action) async {
    try {
      final message = await action();
      if (message != null && context.mounted) toast(context, message);
    } on GalException catch (e) {
      if (context.mounted) toast(context, 'Không lưu được vào thư viện: ${e.type.message}');
    } catch (e) {
      if (context.mounted) toast(context, describeError(e));
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(p.basename(path), style: Theme.of(context).textTheme.titleSmall),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          Wrap(
            children: [
              if (_isImage)
                TextButton.icon(
                  icon: const Icon(Icons.photo_outlined),
                  label: const Text('Lưu vào Ảnh'),
                  onPressed: () => _guard(context, () async {
                    await Gal.putImage(path);
                    return 'Đã lưu vào thư viện ảnh';
                  }),
                ),
              TextButton.icon(
                icon: const Icon(Icons.save_alt),
                label: const Text('Lưu tệp'),
                onPressed: () => _guard(context, () async {
                  final uri = await FilePicker.saveFile(
                    fileName: p.basename(path),
                    bytes: await File(path).readAsBytes(),
                  );
                  return uri == null ? null : 'Đã lưu';
                }),
              ),
              Builder(
                builder: (c) => TextButton.icon(
                  icon: const Icon(Icons.ios_share),
                  label: const Text('Chia sẻ'),
                  onPressed: () => _guard(c, () async {
                    await shareFiles(c, [path]);
                    return null;
                  }),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Hiển thị văn bản dài theo từng dòng; chỉ dựng dòng đang thấy nên JSON hay
/// kết quả OCR vài MB vẫn cuộn mượt.
class CodeView extends StatelessWidget {
  CodeView(String text, {super.key, this.height = 360}) : lines = text.split('\n');
  final List<String> lines;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
    ),
    child: SelectionArea(
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: lines.length,
        itemBuilder: (_, i) => Text(lines[i], style: mono),
      ),
    ),
  );
}
