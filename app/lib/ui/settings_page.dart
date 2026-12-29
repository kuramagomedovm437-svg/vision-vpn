import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/vpn_controller.dart';
import '../theme/app_theme.dart';
import '../theme/vision_theme_controller.dart';
import 'appearance_page.dart';
import 'connection_page.dart';
import 'games/game_2048_page.dart';
import 'games/snake_page.dart';
import 'per_app_page.dart';
import 'routing_page.dart';
import 'subscriptions_page.dart';
import 'traffic_page.dart';
import 'tunnel_page.dart';
import 'widgets/common.dart';
import 'widgets/dialogs.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  bool get _android => defaultTargetPlatform == TargetPlatform.android;

  Future<void> _open(BuildContext context, Widget page) {
    return Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    final theme = context.watch<VisionThemeController>();
    final colors = VisionColors.of(context);
    final mode = vpn.proxyMode ? 'Прокси' : 'VPN (TUN)';
    final routing = switch (vpn.routing) {
      'global' => 'Глобально',
      'ru' => 'Обход РФ',
      'custom' => 'Свой список',
      _ => 'Обход LAN',
    };

    return PageBody(
      title: 'Настройки',
      subtitle: 'Соединение, маршрутизация и оформление',
      children: [
        if (_android) ...[
          SectionLabel('Прокси по приложениям'),
          SettingsGroup(
            children: [
              SettingsTile(
                icon: Icons.apps_rounded,
                title: 'Приложения через VPN',
                subtitle: vpn.perAppMode == 'off'
                    ? 'Все приложения'
                    : '${vpn.perAppPackages.length} выбрано',
                value: vpn.perAppMode == 'off'
                    ? 'Выкл.'
                    : vpn.perAppMode == 'include'
                        ? 'Только'
                        : 'Кроме',
                onTap: () => _open(context, const PerAppPage()),
              ),
              SettingsTile(
                icon: Icons.insights_rounded,
                title: 'Трафик приложений',
                subtitle: 'Сколько расходует каждая программа',
                onTap: () => _open(context, const TrafficPage()),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        SectionLabel('Оформление'),
        SettingsGroup(
          children: [
            SettingsTile(
              icon: Icons.palette_outlined,
              title: 'Оформление',
              subtitle: 'Тема и цветовые акценты',
              value: theme.id.label,
              onTap: () => _open(context, const AppearancePage()),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionLabel('Маршрутизация'),
        SettingsGroup(
          children: [
            SettingsTile(
              icon: Icons.alt_route_rounded,
              title: 'Маршрутизация',
              subtitle: 'Что идёт напрямую, а что через VPN',
              value: routing,
              onTap: () => _open(context, const RoutingPage()),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionLabel('Соединение'),
        SettingsGroup(
          children: [
            SettingsTile(
              icon: Icons.tune_rounded,
              title: 'Соединение',
              subtitle: 'Режим, DNS и автоподключение',
              value: mode,
              onTap: () => _open(context, const ConnectionPage()),
            ),
            SettingsTile(
              icon: Icons.shield_outlined,
              title: 'Туннель',
              subtitle: 'MTU, стек, AdBlock и IPv6',
              value: vpn.stack,
              onTap: () => _open(context, const TunnelPage()),
            ),
            SettingsTile(
              icon: Icons.layers_outlined,
              title: 'Провайдеры',
              subtitle: 'Подписки, автообновление и пинг',
              value: '${vpn.subscriptions.length}',
              onTap: () => _open(context, const SubscriptionsPage()),
            ),
          ],
        ),
        if (_android) ...[
          const SizedBox(height: 16),
          SectionLabel('Система'),
          SettingsGroup(
            children: [
              SettingsTile(
                icon: Icons.lock_clock_outlined,
                title: 'Always-on VPN',
                subtitle: 'Открыть системные настройки Android',
                onTap: vpn.openVpnSettings,
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        SectionLabel('Данные'),
        SettingsGroup(
          children: [
            SettingsTile(
              icon: Icons.backup_outlined,
              title: 'Резервная копия',
              subtitle: 'Экспорт и импорт настроек и подписок',
              onTap: () => _backup(context),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionLabel('Игры'),
        SettingsGroup(
          children: [
            SettingsTile(
              icon: Icons.sports_esports_rounded,
              title: 'Змейка',
              subtitle: 'Классика на стрелках и свайпах',
              onTap: () => _open(context, const SnakePage()),
            ),
            SettingsTile(
              icon: Icons.grid_view_rounded,
              title: '2048',
              subtitle: 'Собирайте плитки, пока есть ходы',
              onTap: () => _open(context, const Game2048Page()),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionLabel('Помощь'),
        SettingsGroup(
          children: [
            SettingsTile(
              icon: Icons.send_rounded,
              title: 'Telegram через прокси',
              subtitle: 'Быстрая настройка SOCKS5',
              onTap: () => showTelegramHelp(context, vpn),
            ),
            SettingsTile(
              icon: Icons.terminal_rounded,
              title: 'Лог движка',
              subtitle: 'Диагностика подключения',
              onTap: () => showEngineLog(context, vpn),
            ),
            SettingsTile(
              icon: Icons.info_outline_rounded,
              title: 'О приложении',
              subtitle: 'Vision client · 0.1.0',
              onTap: () => _about(context),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Center(
          child: Text(
            'VISION CLIENT  ·  0.1.0',
            style: TextStyle(
              color: colors.muted.withValues(alpha: 0.65),
              fontSize: 9,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _backup(BuildContext context) async {
    final vpn = context.read<VpnController>();
    final theme = context.read<VisionThemeController>();
    final colors = VisionColors.of(context);
    final messenger = ScaffoldMessenger.of(context);

    Future<void> copy() async {
      final data = <String, dynamic>{
        ...vpn.exportBackup(),
        'theme': theme.id.name,
      };
      final text = const JsonEncoder.withIndent('  ').convert(data);
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) Navigator.pop(context);
      messenger.showSnackBar(
        const SnackBar(content: Text('Резервная копия скопирована')),
      );
    }

    Future<void> restore() async {
      final raw = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
      if (raw == null || raw.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Буфер обмена пуст')),
        );
        return;
      }
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('Ожидается JSON-объект');
        }
        final themeName = decoded['theme'];
        if (themeName is String) {
          VisionThemeId? id;
          for (final value in VisionThemeId.values) {
            if (value.name == themeName) {
              id = value;
              break;
            }
          }
          if (id != null) await theme.setTheme(id);
        }
        await vpn.importBackup(decoded);
        if (context.mounted) Navigator.pop(context);
        messenger.showSnackBar(
          const SnackBar(content: Text('Настройки восстановлены')),
        );
      } catch (e) {
        messenger.showSnackBar(
          SnackBar(content: Text('Не удалось импортировать: $e')),
        );
      }
    }

    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.surface,
        title: const Text('Резервная копия'),
        content: Text(
          'Копия содержит подписки, избранное, маршрутизацию, настройки '
          'туннеля, оформление и список приложений. Скопируйте JSON в '
          'надёжное место, чтобы восстановить клиент на другом устройстве.',
          style: TextStyle(color: colors.muted, fontSize: 13, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: restore,
            child: const Text('Импорт из буфера'),
          ),
          FilledButton(
            onPressed: copy,
            child: const Text('Скопировать'),
          ),
        ],
      ),
    );
  }

  Future<void> _about(BuildContext context) async {
    final colors = VisionColors.of(context);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.surface,
        title: const Text('Vision client'),
        content: Text(
          'Кроссплатформенный VLESS-клиент для Windows и Android.\n\n'
          'Реализован на Flutter + Rust, работает на собственном движке '
          'sing-box. Серверы и подписки остаются на устройстве.\n\n'
          'Версия 0.1.0',
          style: TextStyle(color: colors.muted, fontSize: 13, height: 1.5),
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
}
