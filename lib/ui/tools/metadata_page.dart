import 'package:material_ui/material_ui.dart';

import '../../services/image_service.dart';
import '../../services/metadata_service.dart';
import '../common.dart';

class MetadataPage extends StatefulWidget {
  const MetadataPage({super.key});
  @override
  State<MetadataPage> createState() => _MetadataPageState();
}

class _MetadataPageState extends State<MetadataPage> with Busy {
  String? _path;
  FileMetadata? _meta;
  ImageResult? _clean;

  Future<void> _load(Future<List<String>> Function() pick) => run(() async {
    final files = await pick();
    if (files.isEmpty || !mounted) return;
    var asked = false;
    final m = await MetadataService.read(
      files.first,
      passwordProvider: () async {
        if (!mounted) return null;
        final v = await askPassword(context, 'Mật khẩu', retry: asked);
        asked = true;
        return v;
      },
    );
    if (!mounted) return;
    setState(() {
      _path = files.first;
      _meta = m;
      _clean = null;
    });
  });

  /// Mã hóa lại ảnh sẽ bỏ toàn bộ EXIF/XMP/GPS.
  Future<void> _strip() => run(() async {
    final r = await ImageService.convert(
      _path!,
      ImageFormat.fromPath(_path!) ?? ImageFormat.jpg,
      quality: 95,
    );
    if (mounted) setState(() => _clean = r);
  });

  @override
  Widget build(BuildContext context) {
    final meta = _meta;
    final isImage = _path != null && !_path!.toLowerCase().endsWith('.pdf');
    return ToolScaffold(
      title: 'Metadata',
      children: [
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: FilledButton(
                onPressed: busy ? null : () => _load(() => pickImages(context, multiple: false)),
                child: const Text('Chọn ảnh'),
              ),
            ),
            Expanded(
              child: OutlinedButton(
                onPressed: busy ? null : () => _load(() => pickPaths(['pdf'], multiple: false)),
                child: const Text('Chọn PDF'),
              ),
            ),
          ],
        ),
        busyBar(),
        if (meta != null) ...[
          if (meta.location case (final lat, final lng)?)
            Card.filled(
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                leading: const Icon(Icons.location_on_outlined),
                title: const Text('Ảnh có chứa vị trí chụp'),
                subtitle: Text('${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}'),
                trailing: CopyButton('$lat, $lng'),
              ),
            ),
          if (isImage)
            OutlinedButton(
              onPressed: busy ? null : _strip,
              child: const Text('Tạo bản sao không có metadata'),
            ),
          if (_clean case final c?) ResultTile(path: c.output, subtitle: 'Đã xóa metadata'),
          for (final MapEntry(key: title, value: rows) in meta.sections.entries)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                if (rows.isEmpty) const Text('Không có thông tin'),
                for (final r in rows.entries) ValueRow(r.key, r.value),
              ],
            ),
          if (isImage && meta.sections.length == 1)
            const Text('Ảnh không có EXIF. Ứng dụng nhắn tin thường xóa EXIF khi gửi ảnh.'),
        ],
      ],
    );
  }
}
