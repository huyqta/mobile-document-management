import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../../core/format.dart';
import '../../core/page_ranges.dart';
import '../../services/files.dart';
import '../../services/pdf_service.dart';
import '../common.dart';

class PdfPageTool extends StatelessWidget {
  const PdfPageTool({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 4,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('PDF Toolkit'),
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Ghép'),
            Tab(text: 'Tách'),
            Tab(text: 'Xoay'),
            Tab(text: 'Nén'),
          ],
        ),
      ),
      body: const SafeArea(
        child: TabBarView(children: [_MergeTab(), _SplitTab(), _RotateTab(), _CompressTab()]),
      ),
    ),
  );
}

/// Phần chung của ba tab làm việc trên một tài liệu.
mixin _SinglePdf<T extends StatefulWidget> on State<T>, Busy<T>, AutomaticKeepAliveClientMixin<T> {
  OpenPdf? pdf;
  List<String> results = [];

  @override
  bool get wantKeepAlive => true;

  void onOpened() {}

  Future<void> choose() => run(() async {
    final paths = await pickPaths(['pdf'], multiple: false);
    if (paths.isEmpty || !mounted) return;
    final opened = await openPdf(context, paths.first);
    if (!mounted) return opened.doc.dispose();
    final old = pdf;
    setState(() {
      pdf = opened;
      results = [];
      onOpened();
    });
    // Đợi khung hình sau để các thumbnail cũ rời cây widget rồi mới đóng.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.doc.dispose());
  });

  @override
  void dispose() {
    pdf?.doc.dispose();
    super.dispose();
  }

  Widget picker(String message) => EmptyState(
    Icons.picture_as_pdf_outlined,
    message,
    action: FilledButton(onPressed: busy ? null : choose, child: const Text('Chọn PDF')),
  );

  Widget header() => ListTile(
    title: Text(pdf!.name, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text('${pdf!.doc.pages.length} trang, ${formatBytes(File(pdf!.path).lengthSync())}'),
    trailing: TextButton(onPressed: busy ? null : choose, child: const Text('Đổi tệp')),
  );
}

void _showResults(BuildContext context, List<String> paths) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (c) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
    child: SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          if (paths.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: FilledButton.icon(
                icon: const Icon(Icons.ios_share),
                label: Text('Chia sẻ cả ${paths.length} tệp'),
                onPressed: () => shareFiles(c, paths),
              ),
            ),
          for (final x in paths) ResultTile(path: x, subtitle: formatBytes(File(x).lengthSync())),
        ],
      ),
    ),
  ),
);

// ---------------------------------------------------------------- Ghép

class _MergeTab extends StatefulWidget {
  const _MergeTab();
  @override
  State<_MergeTab> createState() => _MergeTabState();
}

class _MergeTabState extends State<_MergeTab> with Busy, AutomaticKeepAliveClientMixin {
  final List<OpenPdf> _files = [];

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    for (final f in _files) {
      f.doc.dispose();
    }
    super.dispose();
  }

  Future<void> _add() => run(() async {
    for (final path in await pickPaths(['pdf'])) {
      if (!mounted) return;
      final f = await openPdf(context, path);
      if (!mounted) return f.doc.dispose();
      setState(() => _files.add(f));
    }
  });

  Future<void> _merge() => run(() async {
    final out = await PdfService.merge([
      for (final f in _files) f.doc,
    ], name: '${baseName(_files.first.path)}_ghep.pdf');
    if (mounted) _showResults(context, [out]);
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_files.isEmpty) {
      return EmptyState(
        Icons.merge,
        'Chọn các PDF cần ghép. Sau đó kéo để đổi thứ tự.',
        action: FilledButton(onPressed: busy ? null : _add, child: const Text('Chọn PDF')),
      );
    }
    return Column(
      children: [
        busyBar(),
        Expanded(
          child: ReorderableListView.builder(
            itemCount: _files.length,
            onReorderItem: (from, to) => setState(() => _files.insert(to, _files.removeAt(from))),
            itemBuilder: (context, i) {
              final f = _files[i];
              return ListTile(
                key: ObjectKey(f),
                leading: ReorderableDragStartListener(
                  index: i,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                    child: Icon(Icons.drag_handle),
                  ),
                ),
                title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${f.doc.pages.length} trang'),
                trailing: IconButton(
                  tooltip: 'Bỏ tệp này',
                  icon: const Icon(Icons.close),
                  onPressed: busy
                      ? null
                      : () {
                          setState(() => _files.removeAt(i));
                          f.doc.dispose();
                        },
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: OutlinedButton(onPressed: busy ? null : _add, child: const Text('Thêm tệp')),
              ),
              Expanded(
                child: FilledButton(
                  onPressed: busy || _files.length < 2 ? null : _merge,
                  child: const Text('Ghép'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- lưới trang

class _PageGrid extends StatelessWidget {
  const _PageGrid({
    required this.doc,
    required this.onTap,
    this.selected = const {},
    this.turns = const {},
  });
  final PdfDocument doc;
  final void Function(int page) onTap;
  final Set<int> selected;
  final Map<int, int> turns;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GridView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 130,
        childAspectRatio: 0.7,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: doc.pages.length,
      itemBuilder: (context, i) {
        final n = i + 1;
        final on = selected.contains(n);
        return Semantics(
          button: true,
          selected: on,
          label: 'Trang $n',
          child: InkWell(
            onTap: () => onTap(n),
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: on ? scheme.primary : scheme.outlineVariant,
                        width: on ? 3 : 1,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: RotatedBox(
                      quarterTurns: turns[n] ?? 0,
                      // Thumbnail chỉ cần DPI thấp, tránh tốn RAM với PDF dài.
                      child: PdfPageView(document: doc, pageNumber: n, maximumDpi: 72),
                    ),
                  ),
                ),
                Text('$n', style: Theme.of(context).textTheme.labelMedium),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- Tách

enum _SplitMode { selected, ranges, every }

class _SplitTab extends StatefulWidget {
  const _SplitTab();
  @override
  State<_SplitTab> createState() => _SplitTabState();
}

class _SplitTabState extends State<_SplitTab> with Busy, AutomaticKeepAliveClientMixin, _SinglePdf {
  final Set<int> _selected = {};
  final _ranges = TextEditingController();
  final _every = TextEditingController(text: '1');
  var _mode = _SplitMode.selected;

  @override
  void onOpened() => _selected.clear();

  @override
  void dispose() {
    _ranges.dispose();
    _every.dispose();
    super.dispose();
  }

  Future<void> _split() => run(() async {
    final doc = pdf!.doc;
    final total = doc.pages.length;
    final n = int.tryParse(_every.text) ?? 0;
    if (_mode == _SplitMode.every && n < 1) {
      throw const FormatException('Số trang phải từ 1 trở lên');
    }
    final groups = switch (_mode) {
      _SplitMode.selected => [_selected.toList()..sort()],
      _SplitMode.ranges => parsePageRanges(_ranges.text, total),
      _SplitMode.every => everyN(n, total),
    };
    final out = await PdfService.split(
      doc,
      groups,
      baseName: p.basenameWithoutExtension(pdf!.path),
      onProgress: report,
    );
    if (mounted) _showResults(context, out);
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (pdf == null) return picker('Lấy một số trang ra tệp mới, hoặc chia PDF thành nhiều tệp.');
    return Column(
      children: [
        busyBar(),
        header(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: _SplitMode.selected, label: Text('Chọn trang')),
              ButtonSegment(value: _SplitMode.ranges, label: Text('Theo khoảng')),
              ButtonSegment(value: _SplitMode.every, label: Text('Chia đều')),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: switch (_mode) {
            _SplitMode.selected => Text('Chạm để chọn trang. Đã chọn ${_selected.length}.'),
            _SplitMode.ranges => TextField(
              controller: _ranges,
              decoration: const InputDecoration(
                labelText: 'Khoảng trang',
                helperText: 'Ví dụ: 1-3, 5, 8-   Mỗi khoảng thành một tệp',
              ),
            ),
            _SplitMode.every => TextField(
              controller: _every,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Số trang mỗi tệp'),
            ),
          },
        ),
        Expanded(
          child: _PageGrid(
            doc: pdf!.doc,
            selected: _mode == _SplitMode.selected ? _selected : const {},
            onTap: (n) {
              if (_mode != _SplitMode.selected) return;
              setState(() => _selected.contains(n) ? _selected.remove(n) : _selected.add(n));
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: busy || (_mode == _SplitMode.selected && _selected.isEmpty)
                  ? null
                  : _split,
              child: const Text('Tách'),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Xoay

class _RotateTab extends StatefulWidget {
  const _RotateTab();
  @override
  State<_RotateTab> createState() => _RotateTabState();
}

class _RotateTabState extends State<_RotateTab>
    with Busy, AutomaticKeepAliveClientMixin, _SinglePdf {
  final Map<int, int> _turns = {};

  @override
  void onOpened() => _turns.clear();

  void _turnAll(int by) => setState(() {
    for (var n = 1; n <= pdf!.doc.pages.length; n++) {
      _turns[n] = ((_turns[n] ?? 0) + by) % 4;
    }
  });

  Future<void> _save() => run(() async {
    final out = await PdfService.rotate(pdf!.doc, _turns, '${baseName(pdf!.path)}_xoay.pdf');
    // Tài liệu đang mở giờ đã mang góc xoay mới, nên bản xem trước về 0.
    if (!mounted) return;
    setState(_turns.clear);
    _showResults(context, [out]);
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (pdf == null) return picker('Xoay từng trang hoặc cả tài liệu mà không giảm chất lượng.');
    return Column(
      children: [
        busyBar(),
        header(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
          child: Row(
            children: [
              const Expanded(child: Text('Chạm vào trang để xoay 90°')),
              IconButton(
                tooltip: 'Xoay trái tất cả',
                icon: const Icon(Icons.rotate_left),
                onPressed: () => _turnAll(3),
              ),
              IconButton(
                tooltip: 'Xoay phải tất cả',
                icon: const Icon(Icons.rotate_right),
                onPressed: () => _turnAll(1),
              ),
            ],
          ),
        ),
        Expanded(
          child: _PageGrid(
            doc: pdf!.doc,
            turns: _turns,
            onTap: (n) => setState(() => _turns[n] = ((_turns[n] ?? 0) + 1) % 4),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: busy || _turns.values.every((t) => t == 0) ? null : _save,
              child: const Text('Lưu bản đã xoay'),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Nén

class _CompressTab extends StatefulWidget {
  const _CompressTab();
  @override
  State<_CompressTab> createState() => _CompressTabState();
}

class _CompressTabState extends State<_CompressTab>
    with Busy, AutomaticKeepAliveClientMixin, _SinglePdf {
  var _level = PdfCompression.strong;
  bool _cancelled = false;
  bool _noGain = false;

  @override
  void onOpened() => _noGain = false;

  Future<void> _compress() => run(() async {
    _cancelled = false;
    setState(() {
      results = [];
      _noGain = false;
    });
    final password = pdf!.password;
    final out = await PdfService.compress(
      pdf!.path,
      _level,
      passwordProvider: password == null ? null : createSimplePasswordProvider(password),
      onProgress: report,
      isCancelled: () => _cancelled || !mounted,
    );
    if (!mounted) return;
    setState(() => out == null ? _noGain = true : results = [out]);
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (pdf == null) return picker('Giảm dung lượng PDF bằng cách nén ảnh bên trong.');
    final before = File(pdf!.path).lengthSync();
    return Column(
      children: [
        busyBar(),
        Expanded(
          child: ToolBody(
            children: [
              header(),
              RadioGroup<PdfCompression>(
                groupValue: _level,
                onChanged: (v) => setState(() => _level = v!),
                child: Column(
                  children: [
                    for (final l in PdfCompression.values)
                      RadioListTile(
                        value: l,
                        enabled: !busy,
                        title: Text(l.label),
                        subtitle: Text(l.description),
                      ),
                  ],
                ),
              ),
              busy
                  ? OutlinedButton(onPressed: () => _cancelled = true, child: const Text('Hủy'))
                  : FilledButton(onPressed: _compress, child: const Text('Nén')),
              if (_noGain)
                Text(
                  _level == PdfCompression.raster
                      ? 'Tệp này đã gọn sẵn, không nén nhỏ hơn được.'
                      : 'Nén ở mức này không nhỏ hơn. Hãy thử mức mạnh hơn.',
                ),
              for (final r in results)
                ResultTile(
                  path: r,
                  subtitle:
                      '${formatBytes(before)} → ${formatBytes(File(r).lengthSync())} '
                      '(${formatChange(before, File(r).lengthSync())})',
                ),
            ],
          ),
        ),
      ],
    );
  }
}
