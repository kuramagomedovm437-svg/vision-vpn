import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/vpn_controller.dart';
import '../theme/app_theme.dart';
import 'qr_page.dart';
import 'widgets/common.dart';
import 'widgets/dialogs.dart';

class SubscriptionsPage extends StatefulWidget {
  const SubscriptionsPage({super.key});

  @override
  State<SubscriptionsPage> createState() => _SubscriptionsPageState();
}

class _SubscriptionsPageState extends State<SubscriptionsPage> {
  final _url = TextEditingController();

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _add(VpnController vpn) async {
    final value = _url.text.trim();
    if (value.isEmpty) {
      await showAddSubscription(context, vpn);
      return;
    }
    await vpn.addSubscription(value);
    _url.clear();
  }

  Future<void> _paste(VpnController vpn) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    if (text.startsWith('vless://')) {
      await vpn.importText(text);
    } else {
      await vpn.addSubscription(text);
    }
  }

  bool get _canScan =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> _scan(VpnController vpn) async {
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrPage()),
    );
    final text = value?.trim();
    if (text == null || text.isEmpty) return;
    if (text.startsWith('vless://')) {
      await vpn.importText(text);
    } else {
      await vpn.addSubscription(text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    final colors = VisionColors.of(context);

    return PageBody(
      back: true,
      title: 'Подписки',
      subtitle: 'Источники серверов и автообновление',
      bottomPadding: 32,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_canScan)
            IconButton(
              onPressed: () => _scan(vpn),
              tooltip: 'Сканировать QR',
              icon: const Icon(Icons.qr_code_scanner_rounded, size: 19),
            ),
          IconButton(
            onPressed: vpn.refresh,
            tooltip: 'Обновить активную',
            icon: const Icon(Icons.refresh_rounded, size: 18),
          ),
        ],
      ),
      children: [
        SectionLabel('Активная подписка'),
        if (vpn.subscriptions.isEmpty)
          VisionCard(
            child: EmptyState(
              icon: Icons.layers_outlined,
              title: 'Подписок нет',
              message:
                  'Вставьте ссылку ниже. Поддерживаются http(s) и vless://.',
            ),
          )
        else
          SettingsGroup(
            children: [
              for (var i = 0; i < vpn.subscriptions.length; i++)
                _SubscriptionTile(
                  name: vpn.subscriptions[i].name,
                  url: vpn.subscriptions[i].url,
                  active: i == vpn.activeSub,
                  onTap: () => vpn.switchSubscription(i),
                  onDelete: () async {
                    final ok = await showConfirm(
                      context,
                      title: 'Удалить подписку?',
                      message: 'Серверы этой подписки исчезнут из списка. '
                          'Остальные подписки не изменятся.',
                      action: 'Удалить',
                      destructive: true,
                    );
                    if (ok) await vpn.removeSubscription(i);
                  },
                ),
            ],
          ),
        const SizedBox(height: 18),
        SectionLabel('Добавить'),
        VisionCard(
          child: Column(
            children: [
              TextField(
                controller: _url,
                decoration: InputDecoration(
                  hintText: 'https://example.com/sub',
                  prefixIcon: const Icon(Icons.link_rounded, size: 18),
                  suffixIcon: IconButton(
                    onPressed: () => _paste(vpn),
                    tooltip: 'Вставить',
                    icon: const Icon(Icons.content_paste_rounded, size: 17),
                  ),
                ),
                onSubmitted: (_) => _add(vpn),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () => _add(vpn),
                      child: const Text('Добавить'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => _paste(vpn),
                    child: const Text('Из буфера'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        SectionLabel('Автообновление'),
        VisionCard(
          child: Row(
            children: [
              Icon(Icons.autorenew_rounded, size: 18, color: colors.accent),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Обновлять подписку',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  value: vpn.autoUpdateMinutes,
                  dropdownColor: colors.surfaceAlt,
                  style: TextStyle(color: colors.text, fontSize: 12),
                  items: const [
                    DropdownMenuItem(value: 30, child: Text('30 мин')),
                    DropdownMenuItem(value: 60, child: Text('1 час')),
                    DropdownMenuItem(value: 360, child: Text('6 часов')),
                    DropdownMenuItem(value: 720, child: Text('12 часов')),
                    DropdownMenuItem(value: 1440, child: Text('24 часа')),
                  ],
                  onChanged: (value) {
                    if (value != null) vpn.setAutoUpdateMinutes(value);
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        VisionCard(
          child: Row(
            children: [
              Icon(Icons.login_rounded, size: 18, color: colors.accent),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Обновлять при запуске',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Только если данные старше 12 ч и интернет доступен',
                      style: TextStyle(fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              Switch(
                value: vpn.updateOnLaunch,
                onChanged: vpn.setUpdateOnLaunch,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (vpn.lastUpdated != null)
          Text(
            'Последнее обновление: ${_time(vpn.lastUpdated!)}',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.muted, fontSize: 10),
          ),
      ],
    );
  }

  String _time(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.day)}.${two(t.month)}.${t.year} ${two(t.hour)}:${two(t.minute)}';
  }
}

class _SubscriptionTile extends StatelessWidget {
  const _SubscriptionTile({
    required this.name,
    required this.url,
    required this.active,
    required this.onTap,
    required this.onDelete,
  });

  final String name;
  final String url;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final host = Uri.tryParse(url)?.host ?? '';
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 6, 11),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: active
                    ? colors.accent.withValues(alpha: 0.14)
                    : colors.surfaceAlt,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(
                active ? Icons.check_rounded : Icons.layers_outlined,
                size: 16,
                color: active ? colors.accent : colors.muted,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    host.isEmpty
                        ? url
                        : '$host · ${active ? 'активна' : 'переключить'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.muted, fontSize: 9.5),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onDelete,
              tooltip: 'Удалить',
              icon: const Icon(Icons.delete_outline_rounded, size: 17),
              color: colors.muted,
              visualDensity: VisualDensity.compact,
              style: IconButton.styleFrom(backgroundColor: Colors.transparent),
            ),
          ],
        ),
      ),
    );
  }
}
