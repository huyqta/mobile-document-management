import 'package:material_ui/material_ui.dart';

import '../../core/text_tools.dart';
import '../common.dart';

class TextPage extends StatefulWidget {
  const TextPage({super.key});
  @override
  State<TextPage> createState() => _TextPageState();
}

class _TextPageState extends State<TextPage> {
  final _text = TextEditingController();
  final _undo = UndoHistoryController();
  TextStats _stats = TextStats.of('');

  static final _ops = <String, String Function(String)>{
    'Gộp khoảng trắng': collapseSpaces,
    'Xóa mọi khoảng trắng': removeAllSpaces,
    'Xóa dòng trống': removeBlankLines,
    'CHỮ HOA': (s) => s.toUpperCase(),
    'chữ thường': (s) => s.toLowerCase(),
    'Hoa Đầu Từ': toTitleCase,
    'Hoa đầu câu': toSentenceCase,
  };

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() => _stats = TextStats.of(_text.text)));
  }

  @override
  void dispose() {
    _text.dispose();
    _undo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ToolScaffold(
    title: 'Văn bản',
    actions: [
      ValueListenableBuilder(
        valueListenable: _undo,
        builder: (_, v, _) => IconButton(
          tooltip: 'Hoàn tác',
          icon: const Icon(Icons.undo),
          onPressed: v.canUndo ? _undo.undo : null,
        ),
      ),
      CopyButton(_text.text),
    ],
    children: [
      TextField(
        controller: _text,
        undoController: _undo,
        minLines: 8,
        maxLines: 14,
        decoration: const InputDecoration(hintText: 'Nhập hoặc dán văn bản'),
      ),
      Wrap(
        spacing: 24,
        runSpacing: 12,
        children: [
          for (final (label, n) in [
            ('Từ', _stats.words),
            ('Ký tự', _stats.characters),
            ('Không tính khoảng trắng', _stats.charactersNoSpaces),
            ('Dòng', _stats.lines),
            ('Câu', _stats.sentences),
          ])
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$n', style: Theme.of(context).textTheme.titleLarge),
                Text(label, style: Theme.of(context).textTheme.labelMedium),
              ],
            ),
        ],
      ),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final op in _ops.entries)
            ActionChip(
              label: Text(op.key),
              onPressed: _text.text.isEmpty
                  ? null
                  : () => _text.value = TextEditingValue(text: op.value(_text.text)),
            ),
        ],
      ),
    ],
  );
}
