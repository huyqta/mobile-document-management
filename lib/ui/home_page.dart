import 'package:material_ui/material_ui.dart';

import '../services/clipboard_store.dart';
import 'tools/clipboard_page.dart';
import 'tools/data_pages.dart';
import 'tools/generator_pages.dart';
import 'tools/image_page.dart';
import 'tools/metadata_page.dart';
import 'tools/ocr_page.dart';
import 'tools/pdf_page.dart';
import 'tools/regex_page.dart';
import 'tools/text_page.dart';

class Tool {
  const Tool(this.name, this.hint, this.icon, this.build);
  final String name;
  final String hint;
  final IconData icon;
  final Widget Function() build;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.clipboard});
  final ClipboardStore clipboard;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String _query = '';

  late final Map<String, List<Tool>> _groups = {
    'Tài liệu': [
      Tool('PDF Toolkit', 'Ghép, tách, xoay, nén', Icons.picture_as_pdf_outlined, PdfPageTool.new),
      Tool('OCR', 'Lấy chữ từ ảnh và PDF', Icons.document_scanner_outlined, OcrPageTool.new),
    ],
    'Ảnh': [
      Tool(
        'Nén ảnh',
        'Image compressor',
        Icons.compress,
        () => const ImagePage(ImageMode.compress),
      ),
      Tool(
        'Đổi định dạng',
        'PNG, JPG, WebP, HEIC',
        Icons.swap_horiz,
        () => const ImagePage(ImageMode.convert),
      ),
      Tool(
        'Đổi kích thước',
        'Image resizer',
        Icons.photo_size_select_large,
        () => const ImagePage(ImageMode.resize),
      ),
      Tool('Metadata', 'EXIF, GPS, thông tin PDF', Icons.info_outline, MetadataPage.new),
    ],
    'Văn bản và dữ liệu': [
      Tool('Văn bản', 'Đếm từ, đổi hoa/thường', Icons.text_fields, TextPage.new),
      Tool('JSON', 'Format, validate', Icons.data_object, JsonPage.new),
      Tool('CSV', 'Đọc và xem bảng', Icons.table_chart_outlined, CsvPage.new),
      Tool('Regex', 'Thử biểu thức chính quy', Icons.manage_search, RegexPage.new),
      Tool(
        'Clipboard',
        'Lịch sử sao chép',
        Icons.content_paste,
        () => ClipboardPage(store: widget.clipboard),
      ),
    ],
    'Mã hóa và tạo mã': [
      Tool('Base64', 'Encode, decode', Icons.code, Base64Page.new),
      Tool('Hash', 'MD5, SHA-256, SHA-512', Icons.tag, HashPage.new),
      Tool('UUID', 'v4, v7', Icons.fingerprint, UuidPage.new),
      Tool('Timestamp', 'Unix time', Icons.schedule, TimestampPage.new),
      Tool('Mật khẩu', 'Password generator', Icons.password, PasswordPage.new),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Pocket Toolkit')),
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              sliver: SliverToBoxAdapter(
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Tìm công cụ',
                  ),
                ),
              ),
            ),
            for (final MapEntry(key: title, value: tools) in _groups.entries)
              if (tools.where((t) => '${t.name} ${t.hint}'.toLowerCase().contains(q)).toList()
                  case final shown when shown.isNotEmpty) ...[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                  sliver: SliverToBoxAdapter(
                    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 220,
                      // Cỡ chữ hệ thống lớn thì ô cũng phải cao lên theo.
                      mainAxisExtent: 60 + MediaQuery.textScalerOf(context).scale(56),
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                    ),
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final t = shown[i];
                      return Card.filled(
                        margin: EdgeInsets.zero,
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(builder: (_) => t.build()),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(t.icon, color: scheme.primary),
                                const Spacer(),
                                Text(
                                  t.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                Text(
                                  t.hint,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
          ],
        ),
      ),
    );
  }
}
