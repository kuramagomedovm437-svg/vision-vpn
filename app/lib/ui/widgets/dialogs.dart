import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../state/vpn_controller.dart';
import '../../theme/app_theme.dart';

Future<void> showEngineLog(BuildContext context, VpnController vpn) async {
  final colors = VisionColors.of(context);
  final log = await vpn.engineLog(80);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: colors.surface,
      title: const Text('Лог движка'),
      content: SizedBox(
        width: 560,
        height: 340,
        child: SingleChildScrollView(
          child: SelectableText(
            log.isEmpty ? 'Лог пуст' : log,
            style: TextStyle(
              color: colors.muted,
              fontSize: 11,
              fontFamily: 'Consolas',
              height: 1.45,
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
      ],
    ),
  );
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
