import 'dart:io';
import 'dart:isolate';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';

import '../../core/csv_table.dart';
import '../../core/json_format.dart';
import '../common.dart';

// ---------------------------------------------------------------- JSON

// Hàm cấp cao nhất để closure gửi sang isolate không kéo theo State.
Future<String> _formatInIsolate(String s, int indent) =>
    Isolate.run(() => formatJson(s, indent: indent));
Future<String> _readInIsolate(String path) =>
    Isolate.run(() => decodeText(File(path).readAsBytesSync()));

class JsonPage extends StatefulWidget {
  const JsonPage({super.key});
  @override
  State<JsonPage> createState() => _JsonPageState();
}

class _JsonPageState extends State<JsonPage> with Busy {
  final _input = TextEditingController();
  String? _fileText; // file lớn không đưa vào TextField vì sẽ rất chậm
  String? _fileName;
  String? _output;
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _format(int indent) => run(() async {
    setState(() => _error = _output = null);
    try {
      final out = await _formatInIsolate(_fileText ?? _input.text, indent);
      if (mounted) setState(() => _output = out);
    } on JsonError catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  });

  Future<void> _open() => run(() async {
    final f = await pickPaths(null, multiple: false);
    if (f.isEmpty) return;
    final s = await _readInIsolate(f.first);
    if (!mounted) return;
    setState(() {
      _output = _error = null;
      if (s.length > 50000) {
        _fileText = s;
        _fileName = p.basename(f.first);
      } else {
        _fileText = null;
        _input.text = s;
      }
    });
  });

  @override
  Widget build(BuildContext context) => ToolScaffold(
    title: 'JSON',
    actions: [
      IconButton(
        tooltip: 'Mở tệp',
        icon: const Icon(Icons.folder_open),
        onPressed: busy ? null : _open,
      ),
    ],
    children: [
      if (_fileText != null)
        ListTile(
          title: Text(_fileName!),
          subtitle: Text('${_fileText!.length} ký tự'),
          trailing: IconButton(
            tooltip: 'Bỏ tệp',
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => _fileText = _output = _error = null),
          ),
        )
      else
        TextField(
          controller: _input,
          style: mono,
          minLines: 6,
          maxLines: 12,
          autocorrect: false,
          enableSuggestions: false,
          smartQuotesType: SmartQuotesType.disabled, // iOS tự đổi " thành “ sẽ làm hỏng JSON
          smartDashesType: SmartDashesType.disabled,
          decoration: const InputDecoration(hintText: '{"key": "value"}'),
        ),
      Wrap(
        spacing: 8,
        children: [
          FilledButton(onPressed: busy ? null : () => _format(2), child: const Text('Định dạng')),
          OutlinedButton(onPressed: busy ? null : () => _format(4), child: const Text('Thụt 4')),
          OutlinedButton(onPressed: busy ? null : () => _format(0), child: const Text('Rút gọn')),
        ],
      ),
      busyBar(),
      if (_error != null)
        Card.filled(
          color: Theme.of(context).colorScheme.errorContainer,
          child: ListTile(
            leading: const Icon(Icons.error_outline),
            title: const Text('JSON không hợp lệ'),
            subtitle: Text(_error!),
          ),
        ),
      if (_output != null) ...[
        Row(
          children: [
            const Icon(Icons.check_circle_outline, size: 20),
            const SizedBox(width: 8),
            const Expanded(child: Text('JSON hợp lệ')),
            CopyButton(_output!),
          ],
        ),
        CodeView(_output!),
      ],
    ],
  );
}

// ---------------------------------------------------------------- CSV

class CsvPage extends StatefulWidget {
  const CsvPage({super.key});
  @override
  State<CsvPage> createState() => _CsvPageState();
}

class _CsvPageState extends State<CsvPage> with Busy {
  CsvTable? _table;
  String _name = '';
  List<int> _view = [];
  String _query = '';
  int? _sort;
  bool _asc = true;

  Future<void> _open() => run(() async {
    final f = await pickPaths(['csv', 'tsv', 'txt'], multiple: false);
    if (f.isEmpty) return;
    final t = await CsvTable.load(f.first);
    if (!mounted) return;
    setState(() {
      _table = t;
      _name = p.basename(f.first);
      _query = '';
      _sort = null;
      _view = t.view();
    });
  });

  void _refresh() => _view = _table!.view(query: _query, sortColumn: _sort, ascending: _asc);

  void _tapHeader(int c) => setState(() {
    if (_sort != c) {
      _sort = c;
      _asc = true;
    } else if (_asc) {
      _asc = false;
    } else {
      _sort = null; // lần chạm thứ ba trả về thứ tự gốc
    }
    _refresh();
  });

  void _showCell(String title, String value) => showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(child: SelectableText(value)),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(c);
            copyText(context, value);
          },
          child: const Text('Sao chép'),
        ),
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Đóng')),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = _table;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(t == null ? 'CSV' : _name),
        actions: [
          if (t != null)
            IconButton(
              tooltip: 'Mở tệp khác',
              icon: const Icon(Icons.folder_open),
              onPressed: busy ? null : _open,
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            busyBar(),
            if (t == null)
              Expanded(
                child: EmptyState(
                  Icons.table_chart_outlined,
                  'Tự nhận dấu phân cách và bảng mã UTF-8, UTF-16.',
                  action: FilledButton(
                    onPressed: busy ? null : _open,
                    child: const Text('Chọn CSV'),
                  ),
                ),
              )
            else if (t.columnCount == 0)
              const Expanded(child: EmptyState(Icons.table_chart_outlined, 'Tệp không có dữ liệu.'))
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  key: ValueKey(_name),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Lọc dòng',
                    helperText: '${_view.length}/${t.rows.length} dòng, ${t.columnCount} cột',
                  ),
                  onChanged: (v) => setState(() {
                    _query = v;
                    _refresh();
                  }),
                ),
              ),
              Expanded(
                // Chỉ dựng ô đang hiển thị nên hàng trăm nghìn dòng vẫn cuộn được.
                child: TableView.builder(
                  pinnedRowCount: 1,
                  rowCount: _view.length + 1,
                  columnCount: t.columnCount,
                  columnBuilder: (_) => const TableSpan(extent: FixedTableSpanExtent(150)),
                  rowBuilder: (r) => TableSpan(
                    extent: FixedTableSpanExtent(MediaQuery.textScalerOf(context).scale(40)),
                    backgroundDecoration: TableSpanDecoration(
                      color: r == 0 ? scheme.surfaceContainerHighest : scheme.surface,
                      border: TableSpanBorder(trailing: BorderSide(color: scheme.outlineVariant)),
                    ),
                  ),
                  cellBuilder: (context, v) {
                    final c = v.column;
                    final header = v.row == 0;
                    final row = header ? null : t.rows[_view[v.row - 1]];
                    final text = header ? t.headerAt(c) : (c < row!.length ? row[c] : '');
                    return TableViewCell(
                      child: InkWell(
                        onTap: () => header ? _tapHeader(c) : _showCell(t.headerAt(c), text),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  text,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: header
                                      ? const TextStyle(fontWeight: FontWeight.w600)
                                      : null,
                                ),
                              ),
                              if (header && _sort == c)
                                Icon(_asc ? Icons.arrow_upward : Icons.arrow_downward, size: 16),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
