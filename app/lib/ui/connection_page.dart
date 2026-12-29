import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/vpn_controller.dart';
import '../theme/app_theme.dart';
import 'widgets/common.dart';

class ConnectionPage extends StatelessWidget {
  const ConnectionPage({super.key});

  bool get _android => defaultTargetPlatform == TargetPlatform.android;

  Future<void> _editPort(BuildContext context, VpnController vpn) async {
    final colors = VisionColors.of(context);
    final controller = TextEditingController(text: '${vpn.proxyPort}');
    final value = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.surface,
        title: const Text('Порт локального прокси'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(hintText: '1080'),
          onSubmitted: (text) =>
              Navigator.pop(context, int.tryParse(text.trim())),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, int.tryParse(controller.text.trim())),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value != null) vpn.setProxyPort(value);
  }

  static const _pingModes = <String, (String, String)>{
    'tcp': ('TCP', 'Только TCP-соединение, самый мягкий тест'),
    'tls': ('TLS', 'TCP и TLS-рукопожатие, ближе к реальной сессии'),
    'http': ('HTTP', 'Плюс HEAD-запрос, ближе ко времени загрузки страницы'),
  };

  Future<void> _editPingMode(BuildContext context, VpnController vpn) async {
    final colors = VisionColors.of(context);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.surface,
        title: const Text('Проверка пинга'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in _pingModes.entries)
              RadioListTile<String>(
                value: entry.key,
                groupValue: vpn.pingMode,
                contentPadding: EdgeInsets.zero,
                title: Text(entry.value.$1),
                subtitle: Text(
                  entry.value.$2,
                  style: TextStyle(color: colors.muted, fontSize: 11),
                ),
                onChanged: (v) => Navigator.pop(context, v),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
    if (value != null) vpn.setPingMode(value);
  }

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    final colors = VisionColors.of(context);

    return PageBody(
      back: true,
      title: 'Соединение',
      subtitle: 'Режим, DNS и запуск',
      bottomPadding: 32,
      children: [
        SectionLabel('Режим'),
        SettingsGroup(
          children: [
            SettingsTile(
              icon: Icons.shield_rounded,
              title: 'VPN (TUN)',
              subtitle: 'Весь трафик устройства через туннель',
              trailing: Radio<bool>(
                value: true,
                groupValue: !vpn.proxyMode,
                onChanged: (_) => vpn.setProxyMode(false),
                activeColor: colors.accent,
              ),
              onTap: () => vpn.setProxyMode(false),
            ),
            SettingsTile(
              icon: Icons.lan_rounded,
              title: 'Прокси',
              subtitle: _android
                  ? 'Локальный SOCKS5/HTTP на устройстве'
                  : 'SOCKS5 + HTTP на 127.0.0.1:${vpn.proxyPort}',
              trailing: Radio<bool>(
                value: true,
                groupValue: vpn.proxyMode,
                onChanged: (_) => vpn.setProxyMode(true),
                activeColor: colors.accent,
              ),
              onTap: () => vpn.setProxyMode(true),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionLabel('DNS'),
        SettingsGroup(
          children: [
            SettingsTile(
              icon: Icons.dns_rounded,
              title: 'DNS-сервер',
              subtitle: 'Запросы идут через туннель',
              trailing: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: dnsPresets.any((p) => p.address == vpn.dnsDoh)
                      ? vpn.dnsDoh
                      : dnsPresets.first.address,
                  dropdownColor: colors.surfaceAlt,
                  style: TextStyle(color: colors.text, fontSize: 11.5),
                  items: [
                    for (final preset in dnsPresets)
                      DropdownMenuItem(
                        value: preset.address,
                        child: Text(preset.name,
                            style: const TextStyle(fontSize: 11.5)),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) vpn.setDns(value);
                  },
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionLabel('Проверка серверов'),
        SettingsGroup(
          children: [
            SettingsTile(
              icon: Icons.speed_rounded,
              title: 'Проверка пинга',
              subtitle: 'Насколько глубоко проверять задержку',
              value: _pingModes[vpn.pingMode]?.$1 ?? 'TLS',
              onTap: () => _editPingMode(context, vpn),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionLabel('Запуск'),
        SettingsGroup(
          children: [
            SettingsTile(
              icon: Icons.play_circle_outline_rounded,
              title: 'Автоподключение',
              subtitle: _android
                  ? 'Подключаться при запуске приложения'
                  : 'Доступно на Android',
              trailing: Switch(
                value: vpn.autoConnect,
                onChanged: _android ? vpn.setAutoConnect : null,
              ),
              onTap:
                  _android ? () => vpn.setAutoConnect(!vpn.autoConnect) : null,
            ),
            SettingsTile(
              icon: Icons.bolt_rounded,
              title: 'Авто-выбор сервера',
              subtitle: 'Подключаться к самому быстрому серверу',
              trailing: Switch(
                value: vpn.autoBest,
                onChanged: vpn.setAutoBest,
              ),
              onTap: () => vpn.setAutoBest(!vpn.autoBest),
            ),
            SettingsTile(
              icon: Icons.swap_horiz_rounded,
              title: 'Автопереключение сервера',
              subtitle: 'При потере связи подключиться к другому',
              trailing: Switch(
                value: vpn.failover,
                onChanged: vpn.setFailover,
              ),
              onTap: () => vpn.setFailover(!vpn.failover),
            ),
            if (!_android)
              SettingsTile(
                icon: Icons.settings_ethernet_rounded,
                title: 'Порт прокси',
                subtitle: 'Только для режима «Прокси»',
                value: '${vpn.proxyPort}',
                onTap: () => _editPort(context, vpn),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, size: 14, color: colors.muted),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'В режиме прокси приложение не перехватывает трафик системы: '
                'прокси нужно указать в браузере или в приложениях.',
                style: TextStyle(
                    color: colors.muted, fontSize: 10.5, height: 1.45),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
