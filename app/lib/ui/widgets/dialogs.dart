import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../state/vpn_controller.dart';
import '../../theme/app_theme.dart';

Future<void> showEngineLog(BuildContext context, VpnController vpn) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _SecurityLogSheet(vpn: vpn),
  );
}

/// Live log viewer for the shared App Group log. Shows tunnel status changes,
/// engine output and errors; lets the user export the .log file through the
/// iOS Share Sheet (UIActivityViewController) or clear the buffer.
class _SecurityLogSheet extends StatefulWidget {
  const _SecurityLogSheet({required this.vpn});

  final VpnController vpn;

  @override
  State<_SecurityLogSheet> createState() => _SecurityLogSheetState();
}

class _SecurityLogSheetState extends State<_SecurityLogSheet> {
  Timer? _timer;
  String _log = '';
  bool _loading = true;
  bool _exporting = false;
  bool _follow = true;
  final _scroll = ScrollController();

  bool get _isIOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(
      const Duration(milliseconds: 1400),
      (_) => _load(silent: true),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    final text = await widget.vpn.readLogs(600);
    if (!mounted) return;
    if (silent && text == _log) return;
    final wasNearBottom = !_scroll.hasClients ||
        _scroll.position.maxScrollExtent - _scroll.position.pixels < 80;
    setState(() {
      _log = text;
      _loading = false;
    });
    if (_follow && wasNearBottom) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
  }

  Future<void> _export() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    final path = await widget.vpn.exportLogs();
    if (!mounted) return;
    setState(() => _exporting = false);
    if (path == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Экспорт лога доступен на iOS'),
        ),
      );
    }
  }

  Future<void> _clear() async {
    await widget.vpn.clearLogs();
    if (!mounted) return;
    setState(() => _log = '');
  }

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final statusColor = widget.vpn.running
        ? const Color(0xFF39D98A)
        : (widget.vpn.error != null ? colors.danger : colors.muted);
    final statusText = widget.vpn.running
        ? 'VPN подключён'
        : (widget.vpn.error != null ? 'Ошибка' : 'VPN отключён');
    final logStyle = TextStyle(
      color: colors.muted,
      fontSize: 11.5,
      fontFamily: 'Consolas',
      height: 1.45,
    );
    return DraggableScrollableSheet(
      initialChildSize: 0.86,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      expand: false,
      builder: (context, sheetController) {
        return Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(24),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: colors.muted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              Row(
                children: [
                  Icon(Icons.shield_outlined, color: colors.accent, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Журнал и безопасность',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: statusColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              statusText,
                              style: TextStyle(
                                color: statusColor,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Очистить',
                    onPressed: _clear,
                    icon: const Icon(Icons.delete_sweep_outlined),
                  ),
                  if (_isIOS)
                    FilledButton.tonalIcon(
                      onPressed: _exporting ? null : _export,
                      icon: _exporting
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.ios_share_rounded, size: 16),
                      label: const Text('Экспорт'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: colors.background,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: colors.muted.withValues(alpha: 0.18),
                    ),
                  ),
                  child: _loading
                      ? Center(
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.accent,
                          ),
                        )
                      : SingleChildScrollView(
                          controller: _scroll,
                          padding: const EdgeInsets.all(12),
                          child: SelectableText(
                            _log.trim().isEmpty
                                ? 'Лог пуст. Подключитесь к VPN — здесь появятся '
                                      'события туннеля, ошибки и вывод движка.'
                                : _log,
                            style: logStyle,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Лог обновляется автоматически. На iOS файл .log сохраняется '
                'через меню «Поделиться».',
                style: TextStyle(color: colors.muted, fontSize: 10.5),
              ),
            ],
          ),
        );
      },
    );
  }
}

Future<void> showTelegramHelp(BuildContext context, VpnController vpn) async {
  final colors = VisionColors.of(context);
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: colors.surface,
      title: const Text('Telegram через прокси'),
      content: Text(
        'Включите режим «Прокси» и подключитесь. Затем нажмите кнопку ниже — '
        'Telegram откроет окно добавления SOCKS5-прокси. Подтвердите подключение '
        'в Telegram.\n\nАдрес: 127.0.0.1:${vpn.proxyPort}',
        style: TextStyle(color: colors.muted, fontSize: 13, height: 1.5),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
        FilledButton(
          onPressed: () async {
            try {
              await vpn.openTelegramProxy();
            } catch (_) {}
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Настроить Telegram'),
        ),
      ],
    ),
  );
}

Future<void> showAddSubscription(
  BuildContext context,
  VpnController vpn, {
  String initial = '',
}) async {
  final colors = VisionColors.of(context);
  final controller = TextEditingController(text: initial);
  await showDialog<void>(
    context: context,
    builder: (context) {
      var busy = false;
      return StatefulBuilder(
        builder: (context, setState) {
          Future<void> paste() async {
            final data = await Clipboard.getData(Clipboard.kTextPlain);
            final text = data?.text?.trim();
            if (text == null || text.isEmpty) return;
            controller.text = text;
            setState(() {});
          }

          Future<void> add() async {
            final url = controller.text.trim();
            if (url.isEmpty || busy) return;
            setState(() => busy = true);
            await vpn.addSubscription(url);
            if (context.mounted) Navigator.pop(context);
          }

          return AlertDialog(
            backgroundColor: colors.surface,
            title: const Text('Добавить подписку'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: controller,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: 'https://example.com/sub',
                    suffixIcon: IconButton(
                      onPressed: paste,
                      tooltip: 'Вставить',
                      icon: const Icon(Icons.content_paste_rounded, size: 18),
                    ),
                  ),
                  onSubmitted: (_) => add(),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Ссылка на подписку или vless://…',
                    style: TextStyle(color: colors.muted, fontSize: 11),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Отмена'),
              ),
              FilledButton(
                onPressed: busy ? null : add,
                child: busy
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Добавить'),
              ),
            ],
          );
        },
      );
    },
  );
  controller.dispose();
}

Future<bool> showConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  bool destructive = false,
}) async {
  final colors = VisionColors.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: colors.surface,
      title: Text(title),
      content: Text(
        message,
        style: TextStyle(color: colors.muted, fontSize: 13, height: 1.45),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: colors.danger)
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok ?? false;
}
