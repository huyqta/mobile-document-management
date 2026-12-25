import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/sensitive.dart';
import '../../services/clipboard_store.dart';
import '../../services/native_clipboard.dart';
import '../common.dart';

class ClipboardPage extends StatefulWidget {
  const ClipboardPage({super.key, required this.store});
  final ClipboardStore store;

  @override
  State<ClipboardPage> createState() => _ClipboardPageState();
}

class _ClipboardPageState extends State<ClipboardPage> with Busy {
  final _auth = LocalAuthentication();
  late final AppLifecycleListener _lifecycle;
  final _revealed = <String>{};
  bool _ready = false;
  bool _unlocked = false;
  bool _authenticating = false;

  ClipboardStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    NativeClipboard.setSecureScreen(true);
    _lifecycle = AppLifecycleListener(
      onHide: () {
        // Hộp thoại sinh trắc học cũng có thể làm app tạm ẩn, không khóa lại lúc đó.
        if (mounted && !_authenticating) {
          setState(() {
            _unlocked = false;
            _revealed.clear();
          });
        }
      },
      onResume: _store.prune,
    );
    _init();
  }

  Future<void> _init() async {
    try {
      await _store.load();
    } catch (e) {
      if (mounted) toast(context, 'Không mở được kho bảo mật: ${describeError(e)}');
    }
    if (!mounted) return;
    setState(() => _ready = true);
    if (_store.settings.requireAuth) await _unlock();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    NativeClipboard.setSecureScreen(false);
    super.dispose();
  }

  Future<bool> _authenticate(String reason) async {
    if (_authenticating) return false;
    _authenticating = true;
    try {
      return await _auth.authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
    } on LocalAuthException catch (e) {
      if (mounted) {
        toast(context, switch (e.code) {
          LocalAuthExceptionCode.noCredentialsSet =>
            'Hãy đặt khóa màn hình cho máy trước khi dùng tính năng này',
          LocalAuthExceptionCode.userCanceled ||
          LocalAuthExceptionCode.systemCanceled => 'Đã hủy xác thực',
          _ => 'Không xác thực được (${e.code.name})',
        });
      }
      return false;
    } finally {
      _authenticating = false;
    }
  }

  Future<void> _unlock() async {
    final ok = await _authenticate('Mở lịch sử clipboard');
    if (ok && mounted) setState(() => _unlocked = true);
  }

  Future<void> _paste() => run(() async {
    final r = await _store.captureNow();
    if (!mounted) return;
    toast(context, switch (r) {
      AddResult.added => 'Đã lưu',
      AddResult.duplicate => 'Đã có trong lịch sử',
      AddResult.skippedSensitive => 'Trông như dữ liệu nhạy cảm nên không lưu',
      AddResult.tooLong => 'Dài quá ${ClipboardStore.maxLength} ký tự nên không lưu',
      AddResult.empty => 'Clipboard không có văn bản',
    });
  });

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Xóa toàn bộ lịch sử?'),
        content: const Text('Cả mục đã ghim cũng bị xóa và không khôi phục được.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Xóa')),
        ],
      ),
    );
    if (ok ?? false) await _store.clear();
  }

  Future<void> _setRequireAuth(bool on) async {
    // Xác thực trước cả khi bật, để không tự khóa mình trên máy không có khóa.
    if (!await _authenticate(on ? 'Bật khóa lịch sử' : 'Tắt khóa lịch sử')) return;
    if (mounted) setState(() => _unlocked = true);
    await _store.updateSettings(_store.settings.copyWith(requireAuth: on));
  }

  void _openSettings() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final s = _store.settings;
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  title: const Text('Tự lưu khi mở app'),
                  subtitle: const Text(
                    'iOS và Android không cho app đọc clipboard khi chạy nền. '
                    'Hệ thống có thể hỏi quyền dán mỗi lần.',
                  ),
                  value: s.autoCapture,
                  onChanged: (v) => _store.updateSettings(s.copyWith(autoCapture: v)),
                ),
                SwitchListTile(
                  title: const Text('Khóa bằng sinh trắc học'),
                  subtitle: const Text('Hoặc mã khóa màn hình'),
                  value: s.requireAuth,
                  onChanged: _setRequireAuth,
                ),
                SwitchListTile(
                  title: const Text('Lưu cả dữ liệu nhạy cảm'),
                  subtitle: Text(
                    'Nội dung bị che và tự xóa sau ${ClipboardStore.sensitiveTtl.inMinutes} phút. '
                    'Khi tắt, mật khẩu, OTP, số thẻ… không được lưu.',
                  ),
                  value: s.keepSensitive,
                  onChanged: (v) => _store.updateSettings(s.copyWith(keepSensitive: v)),
                ),
                ListTile(
                  title: const Text('Số mục tối đa'),
                  trailing: DropdownButton<int>(
                    value: s.maxItems,
                    items: [
                      for (final n in {10, 25, 50, 100, s.maxItems})
                        DropdownMenuItem(value: n, child: Text('$n')),
                    ],
                    onChanged: (v) => _store.updateSettings(s.copyWith(maxItems: v)),
                  ),
                ),
                ListTile(
                  title: const Text('Tự xóa sau'),
                  trailing: DropdownButton<int>(
                    value: s.ttlDays,
                    items: [
                      for (final n in {1, 7, 30, s.ttlDays})
                        DropdownMenuItem(value: n, child: Text('$n ngày')),
                    ],
                    onChanged: (v) => _store.updateSettings(s.copyWith(ttlDays: v)),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  Widget _tile(ClipItem item) {
    final hidden = item.sensitive && !_revealed.contains(item.id);
    final age = DateTime.now().difference(item.at);
    final when = switch (age) {
      _ when age.inMinutes < 1 => 'Vừa xong',
      _ when age.inHours < 1 => '${age.inMinutes} phút trước',
      _ when age.inDays < 1 => '${age.inHours} giờ trước',
      _ => '${age.inDays} ngày trước',
    };
    return ListTile(
      title: Text(
        hidden ? mask(item.text) : item.text,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text([when, ?item.sensitiveReason].join(' · ')),
      onTap: () => copyText(context, item.text, sensitive: item.sensitive),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (item.sensitive)
            IconButton(
              tooltip: hidden ? 'Hiện' : 'Ẩn',
              icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              onPressed: () =>
                  setState(() => hidden ? _revealed.add(item.id) : _revealed.remove(item.id)),
            )
          else
            IconButton(
              tooltip: item.pinned ? 'Bỏ ghim' : 'Ghim',
              icon: Icon(item.pinned ? Icons.push_pin : Icons.push_pin_outlined),
              onPressed: () => _store.togglePin(item),
            ),
          IconButton(
            tooltip: 'Xóa',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _store.remove(item),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final locked = _ready && _store.settings.requireAuth && !_unlocked;
      final items = _store.items;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Clipboard'),
          actions: [
            if (_ready && !locked) ...[
              if (items.isNotEmpty)
                IconButton(
                  tooltip: 'Xóa tất cả',
                  icon: const Icon(Icons.delete_sweep_outlined),
                  onPressed: _confirmClear,
                ),
              IconButton(
                tooltip: 'Cài đặt',
                icon: const Icon(Icons.tune),
                onPressed: _openSettings,
              ),
            ],
          ],
        ),
        floatingActionButton: !_ready || locked
            ? null
            : FloatingActionButton.extended(
                onPressed: _paste,
                icon: const Icon(Icons.content_paste_go),
                label: const Text('Lưu clipboard'),
              ),
        body: !_ready
            ? const Center(child: CircularProgressIndicator())
            : locked
            ? EmptyState(
                Icons.lock_outline,
                'Lịch sử clipboard đang khóa.',
                action: FilledButton(onPressed: _unlock, child: const Text('Mở khóa')),
              )
            : items.isEmpty
            ? const EmptyState(
                Icons.content_paste,
                'Chưa có mục nào. Sao chép văn bản ở app khác rồi bấm "Lưu clipboard".',
              )
            : ListView.separated(
                padding: const EdgeInsets.only(bottom: 96),
                itemCount: items.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) => _tile(items[i]),
              ),
      );
    },
  );
}
