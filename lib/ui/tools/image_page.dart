import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/format.dart';
import '../../services/image_service.dart';
import '../common.dart';

enum ImageMode {
  compress('Nén ảnh', 'Nén'),
  convert('Đổi định dạng', 'Chuyển đổi'),
  resize('Đổi kích thước', 'Đổi kích thước');

  const ImageMode(this.title, this.action);
  final String title;
  final String action;
}

class ImagePage extends StatefulWidget {
  const ImagePage(this.mode, {super.key});
  final ImageMode mode;

  @override
  State<ImagePage> createState() => _ImagePageState();
}

class _ImagePageState extends State<ImagePage> with Busy {
  List<String> _files = [];
  final List<ImageResult> _results = [];
  final List<String> _errors = [];

  /// null = giữ định dạng gốc
  ImageFormat? _format;
  double _quality = 75;
  int? _maxSide;
  bool _keepExif = false;
  final _targetKb = TextEditingController();
  final _width = TextEditingController();
  final _height = TextEditingController();
  bool _lockRatio = true;
  (int, int)? _firstSize;

  ImageMode get _mode => widget.mode;

  @override
  void initState() {
    super.initState();
    if (_mode == ImageMode.convert) {
      _format = ImageFormat.jpg;
      _quality = 92;
    }
  }

  @override
  void dispose() {
    _targetKb.dispose();
    _width.dispose();
    _height.dispose();
    super.dispose();
  }

  Future<void> _pick() => run(() async {
    final picked = await pickImages(context);
    if (picked.isEmpty) return;
    final size = await ImageService.sizeOf(picked.first);
    if (!mounted) return;
    setState(() {
      _files = picked;
      _firstSize = size;
      _results.clear();
      _errors.clear();
      _width.text = '${size.$1}';
      _height.text = '${size.$2}';
    });
  });

  /// Giữ tỉ lệ theo ảnh đầu tiên khi người dùng sửa một cạnh.
  void _syncRatio({required bool fromWidth}) {
    final size = _firstSize;
    if (!_lockRatio || size == null) return;
    final v = int.tryParse(fromWidth ? _width.text : _height.text);
    if (v == null) return;
    final (w, h) = size;
    if (fromWidth) {
      _height.text = '${(v * h / w).round().clamp(1, 1 << 20)}';
    } else {
      _width.text = '${(v * w / h).round().clamp(1, 1 << 20)}';
    }
  }

  Future<ImageResult> _process(String path) async {
    final format = _format ?? ImageFormat.fromPath(path) ?? ImageFormat.jpg;
    switch (_mode) {
      case ImageMode.compress:
        final kb = int.tryParse(_targetKb.text);
        return ImageService.compress(
          path,
          format: format,
          quality: _quality.round(),
          maxSide: _maxSide,
          targetBytes: kb == null || kb <= 0 ? null : kb * 1024,
          keepExif: _keepExif,
        );
      case ImageMode.convert:
        return ImageService.convert(path, format, quality: _quality.round());
      case ImageMode.resize:
        var w = int.tryParse(_width.text) ?? 0, h = int.tryParse(_height.text) ?? 0;
        if (w < 1 || h < 1) throw const FormatException('Nhập chiều rộng và chiều cao');
        if (_lockRatio) {
          // Mỗi ảnh trong lô có tỉ lệ riêng: đặt vừa trong khung w×h.
          final (sw, sh) = await ImageService.sizeOf(path);
          final s = (w / sw) < (h / sh) ? w / sw : h / sh;
          (w, h) = ((sw * s).round().clamp(1, w), (sh * s).round().clamp(1, h));
        }
        if (w * h > 100000000 || w > 16384 || h > 16384) {
          throw const FormatException('Kích thước quá lớn (tối đa 16384 px mỗi cạnh, 100 MP)');
        }
        return ImageService.resize(path, width: w, height: h, format: format);
    }
  }

  Future<void> _start() => run(() async {
    setState(() {
      _results.clear();
      _errors.clear();
    });
    // Lần lượt từng ảnh: chạy song song nhiều ảnh lớn dễ hết RAM trên điện thoại.
    for (final (i, f) in _files.indexed) {
      try {
        final r = await _process(f);
        if (!mounted) return;
        setState(() => _results.add(r));
      } catch (e) {
        if (!mounted) return;
        setState(() => _errors.add('${p.basename(f)}: ${describeError(e)}'));
      }
      report(i + 1, _files.length);
    }
  });

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    final lossy = _format?.lossy ?? true;
    return ToolScaffold(
      title: _mode.title,
      children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(_files.isEmpty ? 'Chọn ảnh' : 'Đã chọn ${_files.length} ảnh, chọn lại'),
          onPressed: busy ? null : _pick,
        ),
        if (_files.isNotEmpty) ...[
          SizedBox(
            height: 84,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _files.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => ClipRRect(
                borderRadius: BorderRadius.circular(8),
                // cacheHeight: chỉ giải mã ở cỡ thumbnail thay vì cả ảnh 12 MP.
                child: Image.file(
                  File(_files[i]),
                  height: 84,
                  cacheHeight: 252,
                  errorBuilder: (_, _, _) =>
                      const SizedBox(width: 84, child: Icon(Icons.broken_image_outlined)),
                ),
              ),
            ),
          ),
          DropdownButtonFormField<ImageFormat?>(
            initialValue: _format,
            decoration: const InputDecoration(labelText: 'Định dạng xuất'),
            items: [
              if (_mode != ImageMode.convert)
                const DropdownMenuItem(value: null, child: Text('Giữ như gốc')),
              for (final f in ImageFormat.values) DropdownMenuItem(value: f, child: Text(f.label)),
            ],
            onChanged: (f) => setState(() => _format = f),
          ),
          if (_format == ImageFormat.heic && Platform.isAndroid)
            const Text('Xuất HEIC cần Android 9 trở lên và máy có bộ mã hóa HEVC.'),
          if (_mode == ImageMode.compress && !lossy)
            const Text(
              'PNG là định dạng không mất dữ liệu nên chỉ nhỏ đi khi giảm kích thước. '
              'Chọn WebP nếu cần nén mạnh mà vẫn giữ nền trong suốt.',
            ),
          if (_mode != ImageMode.resize && lossy)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Chất lượng: ${_quality.round()}'),
                Slider(
                  value: _quality,
                  min: 10,
                  max: 100,
                  divisions: 18,
                  label: '${_quality.round()}',
                  onChanged: (v) => setState(() => _quality = v),
                ),
              ],
            ),
          if (_mode == ImageMode.compress) ...[
            DropdownButtonFormField<int?>(
              initialValue: _maxSide,
              decoration: const InputDecoration(labelText: 'Cạnh dài tối đa'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Không đổi')),
                for (final s in [4096, 2560, 1920, 1280, 800])
                  DropdownMenuItem(value: s, child: Text('$s px')),
              ],
              onChanged: (v) => setState(() => _maxSide = v),
            ),
            if (lossy)
              TextField(
                controller: _targetKb,
                keyboardType: TextInputType.number,
                inputFormatters: digits,
                decoration: const InputDecoration(
                  labelText: 'Dung lượng tối đa (KB), không bắt buộc',
                  helperText: 'Nếu nhập, app tự dò chất lượng phù hợp',
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Giữ EXIF'),
              subtitle: const Text('Chỉ áp dụng cho JPG. Tắt để xóa vị trí và thông tin máy ảnh.'),
              value: _keepExif,
              onChanged: (v) => setState(() => _keepExif = v),
            ),
          ],
          if (_mode == ImageMode.resize) ...[
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: TextField(
                    controller: _width,
                    keyboardType: TextInputType.number,
                    inputFormatters: digits,
                    decoration: const InputDecoration(labelText: 'Rộng (px)'),
                    onChanged: (_) => _syncRatio(fromWidth: true),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: _height,
                    keyboardType: TextInputType.number,
                    inputFormatters: digits,
                    decoration: const InputDecoration(labelText: 'Cao (px)'),
                    onChanged: (_) => _syncRatio(fromWidth: false),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final pct in [25, 50, 75])
                  ActionChip(
                    label: Text('$pct%'),
                    onPressed: () {
                      final (w, h) = _firstSize!;
                      _width.text = '${(w * pct / 100).round().clamp(1, w)}';
                      _height.text = '${(h * pct / 100).round().clamp(1, h)}';
                    },
                  ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Giữ tỉ lệ'),
              subtitle: const Text('Ảnh được đặt vừa trong khung, không bị méo'),
              value: _lockRatio,
              onChanged: (v) => setState(() {
                _lockRatio = v;
                _syncRatio(fromWidth: true);
              }),
            ),
          ],
          FilledButton(onPressed: busy ? null : _start, child: Text(_mode.action)),
          busyBar(),
        ],
        for (final e in _errors)
          Text(e, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (_results.length > 1)
          Builder(
            builder: (c) => OutlinedButton.icon(
              icon: const Icon(Icons.ios_share),
              label: Text('Chia sẻ cả ${_results.length} ảnh'),
              onPressed: () => shareFiles(c, [for (final r in _results) r.output]),
            ),
          ),
        for (final r in _results)
          ResultTile(
            path: r.output,
            subtitle:
                '${formatBytes(r.before)} → ${formatBytes(r.after)} (${formatChange(r.before, r.after)})',
          ),
      ],
    );
  }
}
