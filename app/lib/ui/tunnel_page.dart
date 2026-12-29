import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/vpn_controller.dart';
import '../theme/app_theme.dart';
import 'widgets/common.dart';

class TunnelPage extends StatelessWidget {
  const TunnelPage({super.key});

  bool get _windows => defaultTargetPlatform == TargetPlatform.windows;

  Future<void> _pickMtu(BuildContext context, VpnController vpn) async {
    final colors = VisionColors.of(context);
    const options = <(int, String, String)>[
      (0, 'Авто', 'По платформе: 1420 на Android, 1500 на Windows'),
      (1500, '1500', 'Стандартный Ethernet, для проводных сетей'),
      (1380, '1380', 'Запас для мобильных сетей и PPPoE'),
      (1280, '1280', 'Максимальная совместимость с мобильными сетями'),
    ];
    final current = const {0, 1500, 1380, 1280}.contains(vpn.mtu)
        ? vpn.mtu
        : 0;
    final value = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.surface,
        title: const Text('MTU'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final o in options)
              RadioListTile<int>(
                value: o.$1,
                groupValue: current,
                contentPadding: EdgeInsets.zero,
                title: Text(o.$2),
                subtitle: Text(
                  o.$3,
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
    if (value != null) vpn.setMtu(value);
  }

  Future<void> _pickStack(BuildContext context, VpnController vpn) async {
    final colors = VisionColors.of(context);
    const options = <(String, String, String)>[
      ('mixed', 'Mixed', 'TCP через систему, UDP через gVisor'),
      ('gvisor', 'gVisor', 'Полностью в user space, максимальная стабильность'),
      ('system', 'System', 'Системный стек Android, быстрее на новых версиях'),
    ];
    final current =
        const {'mixed', 'gvisor', 'system'}.contains(vpn.stack)
            ? vpn.stack
            : 'mixed';
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.surface,
        title: const Text('Стек TUN'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final o in options)
              RadioListTile<String>(
                value: o.$1,
                groupValue: current,
                contentPadding: EdgeInsets.zero,
                title: Text(o.$2),
                subtitle: Text(
                  o.$3,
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
    if (value != null) vpn.setStack(value);
  }

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    final colors = VisionColors.of(context);

    return PageBody(
      back: true,
      title: 'Туннель',
      subtitle: 'Параметры движка sing-box',
      bottomPadding: 32,
      children: [
        SectionLabel('Сеть'),
        SettingsGroup(
          children: [
            SettingsTile(
              icon: Icons.straighten_rounded,
              title: 'MTU',
              subtitle: vpn.mtuAuto
                  ? 'Авто: ${vpn.effectiveMtu} для этой платформы'
                  : 'Размер пакета туннеля',
              value: vpn.mtuAuto ? 'Авто' : '${vpn.mtu}',
              onTap: () => _pickMtu(context, vpn),
            ),
            SettingsTile(
              icon: Icons.memory_rounded,
              title: 'Стек',
              subtitle: 'Реализация TUN',
              value: switch (vpn.stack) {
                'gvisor' => 'gVisor',
                'system' => 'System',
                _ => 'Mixed',
              },
              onTap: () => _pickStack(context, vpn),
            ),
            SettingsTile(
              icon: Icons.swap_horiz_rounded,
              title: 'IPv6',
              subtitle: 'Пропускать IPv6 через туннель',
              trailing: Switch(value: vpn.ipv6, onChanged: vpn.setIpv6),
              onTap: () => vpn.setIpv6(!vpn.ipv6),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionLabel('Защита'),
        SettingsGroup(
          children: [
            SettingsTile(
              icon: Icons.block_rounded,
              title: 'Блокировка рекламы',
              subtitle: 'Баннеры и трекеры блокируются во всех приложениях',
              trailing: Switch(value: vpn.blockAds, onChanged: vpn.setBlockAds),
              onTap: () => vpn.setBlockAds(!vpn.blockAds),
            ),
            SettingsTile(
              icon: Icons.lock_outline_rounded,
              title: 'Kill switch',
              subtitle: _windows
                  ? 'Блокировать сеть при обрыве туннеля'
                  : 'Встроен в Android VPN',
              trailing: Switch(
                value: vpn.killSwitch,
                onChanged: _windows ? vpn.setKillSwitch : null,
              ),
              onTap: _windows ? () => vpn.setKillSwitch(!vpn.killSwitch) : null,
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
                'Изменения применяются при следующем подключении.',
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
