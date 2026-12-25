import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/regex_runner.dart';
import '../common.dart';

class RegexPage extends StatefulWidget {
  const RegexPage({super.key});
  @override
  State<RegexPage> createState() => _RegexPageState();
}

class _RegexPageState extends State<RegexPage> {
  final _pattern = TextEditingController();
  final _input = TextEditingController();
  final _replacement = TextEditingController();
  bool _ignoreCase = false, _multiLine = false, _dotAll = false;
  bool _replace = false;

  RegexResult? _result;
  String _resultInput = '';
  String? _error;
  Timer? _debounce;
  int _version = 0;

  @override
  void initState() {
    super.initState();
    for (final c in [_pattern, _input, _replacement]) {
      c.addListener(_schedule);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    for (final c in [_pattern, _input, _replacement]) {
      c.dispose();
    }
    super.dispose();
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _run);
  }

  Future<void> _run() async {
    // Lần chạy cũ có thể xong sau lần mới; chỉ nhận kết quả mới nhất.
    final version = ++_version;
    final input = _input.text;
    RegexResult? result;
    String? error;
    if (_pattern.text.isNotEmpty) {
      try {
        result = await runRegex(
          pattern: _pattern.text,
          input: input,
          replacement: _replace ? _replacement.text : null,
          caseSensitive: !_ignoreCase,
          multiLine: _multiLine,
          dotAll: _dotAll,
        );
      } on FormatException catch (e) {
        error = 'Sai cú pháp: ${e.message}';
      } catch (e) {
        error = describeError(e);
      }
    }
    if (!mounted || version != _version) return;
    setState(() {
      _result = result;
      _resultInput = input;
      _error = error;
    });
  }

  TextSpan _highlighted(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final spans = <TextSpan>[];
    var at = 0;
    for (final (i, h) in _result!.hits.indexed) {
      if (h.start == h.end) continue;
      spans
        ..add(TextSpan(text: _resultInput.substring(at, h.start)))
        ..add(
          TextSpan(
            text: _resultInput.substring(h.start, h.end),
            // Xen kẽ hai màu để phân biệt hai kết quả nằm sát nhau.
            style: TextStyle(
              backgroundColor: i.isEven ? scheme.primaryContainer : scheme.tertiaryContainer,
              color: i.isEven ? scheme.onPrimaryContainer : scheme.onTertiaryContainer,
            ),
          ),
        );
      at = h.end;
    }
    spans.add(TextSpan(text: _resultInput.substring(at)));
    return TextSpan(style: mono, children: spans);
  }

  Widget _field(
    TextEditingController c,
    String label, {
    int lines = 1,
    String? error,
    String? helper,
  }) => TextField(
    controller: c,
    style: mono,
    minLines: lines,
    maxLines: lines == 1 ? 1 : 8,
    autocorrect: false,
    enableSuggestions: false,
    smartQuotesType: SmartQuotesType.disabled,
    smartDashesType: SmartDashesType.disabled,
    decoration: InputDecoration(
      labelText: label,
      errorText: error,
      errorMaxLines: 3,
      helperText: helper,
    ),
  );

  Widget _flag(String label, bool value, void Function(bool) set) => FilterChip(
    label: Text(label),
    selected: value,
    onSelected: (v) {
      setState(() => set(v));
      _schedule();
    },
  );

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return ToolScaffold(
      title: 'Regex',
      children: [
        _field(_pattern, 'Biểu thức', error: _error),
        Wrap(
          spacing: 8,
          children: [
            _flag('Bỏ qua hoa/thường', _ignoreCase, (v) => _ignoreCase = v),
            _flag('Nhiều dòng', _multiLine, (v) => _multiLine = v),
            _flag('. khớp xuống dòng', _dotAll, (v) => _dotAll = v),
            _flag('Thay thế', _replace, (v) => _replace = v),
          ],
        ),
        _field(_input, 'Văn bản thử', lines: 4),
        if (_replace) _field(_replacement, 'Thay bằng', helper: r'Dùng $1, $&, $<tên>'),
        if (r != null) ...[
          Text(
            r.truncated
                ? 'Hơn ${r.hits.length} kết quả, chỉ hiện phần đầu'
                : '${r.hits.length} kết quả',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (r.hits.isNotEmpty) SelectableText.rich(_highlighted(context)),
          if (r.replaced case final s?) ValueRow('Sau khi thay', s),
          for (final (i, h) in r.hits.take(100).indexed)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${i + 1}. ${_resultInput.substring(h.start, h.end)}',
                style: mono,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                [
                  'Vị trí ${h.start}–${h.end}',
                  for (final (name, v) in h.groups) '$name: ${v ?? '(không khớp)'}',
                ].join('\n'),
              ),
            ),
        ],
      ],
    );
  }
}
