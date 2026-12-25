import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/encoding.dart';
import '../../core/format.dart';
import '../../core/password.dart';
import '../../core/timestamp.dart';
import '../../services/files.dart';
import '../../services/native_clipboard.dart';
import '../common.dart';

// ---------------------------------------------------------------- Base64

class Base64Page extends StatefulWidget {
  const Base64Page({super.key});
  @override
  State<Base64Page> createState() => _Base64PageState();
}

class _Base64PageState extends State<Base64Page> with Busy {
  static const _maxFile = 10 * 1024 * 1024;

  final _input = TextEditingController();
  bool _encode = true;
  bool _urlSafe = false;
  Uint8List? _file;
  String? _fileName;

  String? _output;
  Uint8List? _binary;
  String? _savedPath;
  String? _error;

  @override
  void initState() {
    super.initState();
    _input.addListener(_update);
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _update() => setState(() {
    _output = _binary = _savedPath = _error = null;
    if (_encode) {
      final bytes = _file ?? utf8.encode(_input.text);
      if (bytes.isNotEmpty) _output = encodeBase64(bytes, urlSafe: _urlSafe);
      return;
    }
    if (_input.text.trim().isEmpty) return;
    try {
      final bytes = decodeBase64(_input.text);
      _output = tryUtf8(bytes);
      if (_output == null) _binary = bytes;
    } on FormatException {
      _error = 'Không phải Base64 hợp lệ';
    }
  });

  Future<void> _pick() => run(() async {
    final f = await pickPaths(null, multiple: false);
    if (f.isEmpty) return;
    if (await File(f.first).length() > _maxFile) {
      throw FormatException('Tệp quá lớn, tối đa ${formatBytes(_maxFile)}');
    }
    _file = await File(f.first).readAsBytes();
    _fileName = p.basename(f.first);
    if (mounted) _update();
  });

  Future<void> _saveBinary() => run(() async {
    final path = await WorkFiles.newPath('decoded${_guessExtension(_binary!)}');
    await File(path).writeAsBytes(_binary!);
    if (mounted) setState(() => _savedPath = path);
  });

  @override
  Widget build(BuildContext context) => ToolScaffold(
    title: 'Base64',
    children: [
      SegmentedButton(
        segments: const [
          ButtonSegment(value: true, label: Text('Mã hóa')),
          ButtonSegment(value: false, label: Text('Giải mã')),
        ],
        selected: {_encode},
        onSelectionChanged: (s) {
          _encode = s.first;
          _file = null;
          _update();
        },
      ),
      if (_file != null)
        ListTile(
          title: Text(_fileName!),
          subtitle: Text(formatBytes(_file!.length)),
          trailing: IconButton(
            tooltip: 'Bỏ tệp',
            icon: const Icon(Icons.close),
            onPressed: () {
              _file = null;
              _update();
            },
          ),
        )
      else
        TextField(
          controller: _input,
          style: _encode ? null : mono,
          minLines: 4,
          maxLines: 10,
          autocorrect: _encode,
          decoration: InputDecoration(labelText: _encode ? 'Văn bản' : 'Base64', errorText: _error),
        ),
      if (_encode)
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilterChip(
              label: const Text('Dạng URL-safe'),
              selected: _urlSafe,
              onSelected: (v) {
                _urlSafe = v;
                _update();
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.attach_file),
              label: const Text('Mã hóa tệp'),
              onPressed: busy ? null : _pick,
            ),
          ],
        ),
      busyBar(),
      if (_output case final o?) ...[
        Row(
          children: [
            Expanded(child: Text('Kết quả (${o.length} ký tự)')),
            CopyButton(o),
          ],
        ),
        // Chuỗi rất dài không có chỗ ngắt sẽ làm khựng giao diện.
        SelectableText(o.length > 5000 ? '${o.substring(0, 5000)}…' : o, style: mono),
        if (o.length > 5000) const Text('Chỉ hiện 5.000 ký tự đầu. Nút sao chép lấy toàn bộ.'),
      ],
      if (_binary case final b?) ...[
        Text('Dữ liệu nhị phân, ${formatBytes(b.length)}'),
        if (_savedPath == null)
          FilledButton(onPressed: busy ? null : _saveBinary, child: const Text('Tạo tệp'))
        else
          ResultTile(path: _savedPath!, subtitle: formatBytes(b.length)),
      ],
    ],
  );
}

String _guessExtension(Uint8List b) {
  bool starts(List<int> sig) =>
      b.length >= sig.length && Iterable<int>.generate(sig.length).every((i) => b[i] == sig[i]);
  if (starts([0x89, 0x50, 0x4E, 0x47])) return '.png';
  if (starts([0xFF, 0xD8, 0xFF])) return '.jpg';
  if (starts([0x25, 0x50, 0x44, 0x46])) return '.pdf';
  if (starts([0x47, 0x49, 0x46])) return '.gif';
  if (starts([0x50, 0x4B, 0x03, 0x04])) return '.zip';
  return '.bin';
}

// ---------------------------------------------------------------- Hash

class HashPage extends StatefulWidget {
  const HashPage({super.key});
  @override
  State<HashPage> createState() => _HashPageState();
}

class _HashPageState extends State<HashPage> with Busy {
  final _input = TextEditingController();
  final _expected = TextEditingController();
  String? _fileName;
  Hashes? _hashes;

  @override
  void initState() {
    super.initState();
    _input.addListener(() {
      setState(() {
        _fileName = null;
        _hashes = _input.text.isEmpty ? null : Hashes.ofText(_input.text);
      });
    });
    _expected.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _input.dispose();
    _expected.dispose();
    super.dispose();
  }

  Future<void> _pick() => run(() async {
    final f = await pickPaths(null, multiple: false);
    if (f.isEmpty) return;
    final h = await Hashes.ofFile(f.first);
    if (!mounted) return;
    setState(() {
      _fileName = p.basename(f.first);
      _hashes = h;
    });
  });

  @override
  Widget build(BuildContext context) {
    final expected = _expected.text.trim().toLowerCase();
    final match = _hashes?.asMap.entries.where((e) => e.value == expected).firstOrNull;
    return ToolScaffold(
      title: 'Hash',
      children: [
        TextField(
          controller: _input,
          minLines: 3,
          maxLines: 8,
          decoration: const InputDecoration(labelText: 'Văn bản (UTF-8)'),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.attach_file),
          label: Text(_fileName ?? 'Tính hash của tệp'),
          onPressed: busy ? null : _pick,
        ),
        busyBar(),
        if (_hashes case final h?) ...[
          for (final e in h.asMap.entries) ValueRow(e.key, e.value),
          TextField(
            controller: _expected,
            style: mono,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'So với hash có sẵn',
              helperText: expected.isEmpty ? null : (match == null ? null : 'Khớp ${match.key}'),
              errorText: expected.isEmpty || match != null ? null : 'Không khớp',
            ),
          ),
          const Text(
            'MD5 chỉ nên dùng để kiểm tra lỗi truyền tệp, không dùng cho mục đích bảo mật.',
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------- UUID

class UuidPage extends StatefulWidget {
  const UuidPage({super.key});
  @override
  State<UuidPage> createState() => _UuidPageState();
}

class _UuidPageState extends State<UuidPage> {
  static const _uuid = Uuid();
  int _version = 4;
  int _count = 1;
  bool _upper = false;
  bool _hyphens = true;
  List<String> _raw = [];

  @override
  void initState() {
    super.initState();
    _generate();
  }

  void _generate() =>
      _raw = [for (var i = 0; i < _count; i++) _version == 4 ? _uuid.v4() : _uuid.v7()];

  String _show(String u) {
    final s = _hyphens ? u : u.replaceAll('-', '');
    return _upper ? s.toUpperCase() : s;
  }

  @override
  Widget build(BuildContext context) {
    final shown = _raw.map(_show).toList();
    return ToolScaffold(
      title: 'UUID',
      children: [
        SegmentedButton(
          segments: const [
            ButtonSegment(value: 4, label: Text('v4 (ngẫu nhiên)')),
            ButtonSegment(value: 7, label: Text('v7 (theo thời gian)')),
          ],
          selected: {_version},
          onSelectionChanged: (s) => setState(() {
            _version = s.first;
            _generate();
          }),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final n in [1, 5, 10, 50])
              ChoiceChip(
                label: Text('$n mã'),
                selected: _count == n,
                onSelected: (_) => setState(() {
                  _count = n;
                  _generate();
                }),
              ),
            FilterChip(
              label: const Text('Chữ hoa'),
              selected: _upper,
              onSelected: (v) => setState(() => _upper = v),
            ),
            FilterChip(
              label: const Text('Dấu gạch'),
              selected: _hyphens,
              onSelected: (v) => setState(() => _hyphens = v),
            ),
          ],
        ),
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: FilledButton(
                onPressed: () => setState(_generate),
                child: const Text('Tạo mới'),
              ),
            ),
            if (shown.length > 1)
              Expanded(
                child: OutlinedButton(
                  onPressed: () => copyText(context, shown.join('\n')),
                  child: const Text('Sao chép tất cả'),
                ),
              ),
          ],
        ),
        for (final u in shown)
          Row(
            children: [
              Expanded(child: SelectableText(u, style: mono)),
              CopyButton(u),
            ],
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Timestamp

class TimestampPage extends StatefulWidget {
  const TimestampPage({super.key});
  @override
  State<TimestampPage> createState() => _TimestampPageState();
}

class _TimestampPageState extends State<TimestampPage> {
  final _input = TextEditingController();
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _setNow();
    _input.addListener(() => setState(() {}));
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    _input.dispose();
    super.dispose();
  }

  void _setNow() => _input.text = '${DateTime.now().millisecondsSinceEpoch ~/ 1000}';

  Future<void> _pickDate() async {
    final base = parseTime(_input.text)?.utc.toLocal() ?? DateTime.now();
    final first = DateTime(1900), last = DateTime(2200);
    final d = await showDatePicker(
      context: context,
      initialDate: base.isBefore(first) || base.isAfter(last) ? DateTime.now() : base,
      firstDate: first,
      lastDate: last,
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
    if (t == null) return;
    final v = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    _input.text = '${v.millisecondsSinceEpoch ~/ 1000}';
  }

  @override
  Widget build(BuildContext context) {
    final parsed = parseTime(_input.text);
    return ToolScaffold(
      title: 'Timestamp',
      children: [
        Text(
          'Bây giờ: ${DateTime.now().millisecondsSinceEpoch ~/ 1000}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        TextField(
          controller: _input,
          style: mono,
          decoration: InputDecoration(
            labelText: 'Unix timestamp hoặc ngày ISO-8601',
            helperText: parsed?.unit == null ? null : 'Hiểu là ${parsed!.unit!.label}',
            errorText: parsed == null && _input.text.trim().isNotEmpty ? 'Không đọc được' : null,
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(onPressed: _setNow, child: const Text('Bây giờ')),
            OutlinedButton(onPressed: _pickDate, child: const Text('Chọn ngày giờ')),
          ],
        ),
        if (parsed != null) ...[
          ValueRow(
            'Giờ địa phương (${parsed.utc.toLocal().timeZoneName})',
            isoWithOffset(parsed.utc.toLocal()),
          ),
          ValueRow('UTC', parsed.utc.toIso8601String()),
          ValueRow('Giây', '${(parsed.utc.microsecondsSinceEpoch / 1e6).floor()}'),
          ValueRow('Mili giây', '${parsed.utc.millisecondsSinceEpoch}'),
          ValueRow('Micro giây', '${parsed.utc.microsecondsSinceEpoch}'),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------- Mật khẩu

class PasswordPage extends StatefulWidget {
  const PasswordPage({super.key});
  @override
  State<PasswordPage> createState() => _PasswordPageState();
}

class _PasswordPageState extends State<PasswordPage> {
  double _length = 16;
  bool _lower = true, _upper = true, _digits = true, _symbols = true, _clear = false;
  String _password = '';

  PasswordOptions get _options => PasswordOptions(
    length: _length.round(),
    lower: _lower,
    upper: _upper,
    digits: _digits,
    symbols: _symbols,
    avoidAmbiguous: _clear,
  );

  @override
  void initState() {
    super.initState();
    _generate();
    NativeClipboard.setSecureScreen(true);
  }

  @override
  void dispose() {
    NativeClipboard.setSecureScreen(false);
    super.dispose();
  }

  void _generate() => _password = _options.pools.isEmpty ? '' : generatePassword(_options);

  Widget _toggle(String label, bool value, void Function(bool) set) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    value: value,
    onChanged: (v) => setState(() {
      set(v);
      _generate();
    }),
  );

  @override
  Widget build(BuildContext context) {
    final bits = _options.entropyBits;
    final strength = switch (bits) {
      < 50 => 'Yếu',
      < 70 => 'Khá',
      < 100 => 'Mạnh',
      _ => 'Rất mạnh',
    };
    return ToolScaffold(
      title: 'Mật khẩu',
      children: [
        Card.filled(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                SelectableText(
                  _password.isEmpty ? 'Chọn ít nhất một nhóm ký tự' : _password,
                  style: mono.copyWith(fontSize: 20),
                  // Sao chép qua menu hệ thống sẽ bỏ qua cờ nhạy cảm.
                  contextMenuBuilder: (_, _) => const SizedBox.shrink(),
                ),
                Text('$strength, khoảng ${bits.round()} bit entropy'),
              ],
            ),
          ),
        ),
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: FilledButton(
                onPressed: _password.isEmpty
                    ? null
                    : () => copyText(context, _password, sensitive: true),
                child: const Text('Sao chép'),
              ),
            ),
            Expanded(
              child: OutlinedButton(
                onPressed: () => setState(_generate),
                child: const Text('Tạo mới'),
              ),
            ),
          ],
        ),
        Text('Độ dài: ${_length.round()}'),
        Slider(
          value: _length,
          min: 8,
          max: 64,
          divisions: 56,
          label: '${_length.round()}',
          onChanged: (v) => setState(() {
            _length = v;
            _generate();
          }),
        ),
        Column(
          children: [
            _toggle('Chữ thường (a–z)', _lower, (v) => _lower = v),
            _toggle('Chữ hoa (A–Z)', _upper, (v) => _upper = v),
            _toggle('Chữ số (0–9)', _digits, (v) => _digits = v),
            _toggle(r'Ký hiệu (!@#$…)', _symbols, (v) => _symbols = v),
            _toggle('Bỏ ký tự dễ nhầm (0 O 1 l I)', _clear, (v) => _clear = v),
          ],
        ),
      ],
    );
  }
}
