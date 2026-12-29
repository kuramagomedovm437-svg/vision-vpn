import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/vpn_controller.dart';
import '../theme/app_theme.dart';
import 'widgets/common.dart';

class PerAppPage extends StatefulWidget {
  const PerAppPage({super.key});

  @override
  State<PerAppPage> createState() => _PerAppPageState();
}

class _PerAppPageState extends State<PerAppPage> {
  final _search = TextEditingController();
  List<Map<String, String>> _apps = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final vpn = context.read<VpnController>();
    final apps = await vpn.installedApps();
    if (!mounted) return;
    setState(() {
      _apps = apps;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    final colors = VisionColors.of(context);
    final query = _search.text.trim().toLowerCase();
    final filtered = _apps.where((app) {
      if (query.isEmpty) return true;
      return (app['label'] ?? '').toLowerCase().contains(query) ||
          (app['package'] ?? '').toLowerCase().contains(query);
    }).toList();
    final selected = vpn.perAppPackages.toSet();

    return PageBody(
      back: true,
      title: 'Прокси по приложениям',
      subtitle: '${selected.length} выбрано · ${_apps.length} приложений',
      bottomPadding: 32,
      trailing: IconButton(
        onPressed: _load,
        tooltip: 'Обновить список',
        icon: const Icon(Icons.refresh_rounded, size: 18),
      ),
      children: [
        SectionLabel('Режим'),
        SettingsGroup(
          children: [
            for (final entry in const [
              ('off', 'Все приложения', 'Весь трафик идёт через VPN'),
              ('exclude', 'Кроме выбранных', 'Выбранные приложения — напрямую'),
              ('include', 'Только выбранные', 'VPN только для выбранных'),
            ])
              SettingsTile(
                icon: switch (entry.$1) {
                  'include' => Icons.filter_alt_rounded,
                  'exclude' => Icons.block_rounded,
                  _ => Icons.public_rounded,
                },
                title: entry.$2,
                subtitle: entry.$3,
                trailing: Radio<String>(
                  value: entry.$1,
                  groupValue: vpn.perAppMode,
                  onChanged: (value) {
                    if (value != null) vpn.setPerAppMode(value);
                  },
                  activeColor: colors.accent,
                ),
                onTap: () => vpn.setPerAppMode(entry.$1),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (vpn.perAppMode == 'include' && selected.isEmpty) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded,
                  size: 15, color: colors.warning),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Выберите хотя бы одно приложение: в режиме «Только выбранные» '
                  'с пустым списком VPN не подключится.',
                  style: TextStyle(
                      color: colors.warning, fontSize: 10.5, height: 1.45),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (vpn.perAppMode != 'off') ...[
          SectionLabel('Приложения'),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Поиск приложения…',
              prefixIcon: const Icon(Icons.search_rounded, size: 19),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        _search.clear();
                        setState(() {});
                      },
                      icon: const Icon(Icons.close_rounded, size: 17),
                    ),
            ),
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (_apps.isEmpty)
            VisionCard(
              child: EmptyState(
                icon: Icons.apps_rounded,
                title: 'Список недоступен',
                message: 'Выбор приложений работает только на Android.',
              ),
            )
          else if (filtered.isEmpty)
            VisionCard(
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'Ничего не найдено',
                message: 'Измените запрос.',
              ),
            )
          else
            VisionCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final app in filtered)
                    _AppTile(
                      label: app['label'] ?? '',
                      package: app['package'] ?? '',
                      checked: selected.contains(app['package']),
                      onChanged: (value) {
                        final next = {...selected};
                        if (value) {
                          next.add(app['package']!);
                        } else {
                          next.remove(app['package']);
                        }
                        vpn.setPerAppPackages(next.toList());
                      },
                    ),
                ],
              ),
            ),
        ],
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, size: 14, color: colors.muted),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Правила применяются при следующем подключении (переподключите '
                'VPN, если он уже запущен). Само приложение '
                'Vision client всегда исключено из VPN, иначе движок не сможет '
                'соединиться с сервером.',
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

class _AppTile extends StatelessWidget {
  const _AppTile({
    required this.label,
    required this.package,
    required this.checked,
    required this.onChanged,
  });

  final String label;
  final String package;
  final bool checked;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return InkWell(
      onTap: () => onChanged(!checked),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.surfaceAlt,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                label.isEmpty ? '?' : label.characters.first.toUpperCase(),
                style: TextStyle(
                  color: colors.accent,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    package,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.muted, fontSize: 9),
                  ),
                ],
              ),
            ),
            Checkbox(
              value: checked,
              onChanged: (value) => onChanged(value ?? false),
              activeColor: colors.accent,
              checkColor: colors.onAccent,
            ),
          ],
        ),
      ),
    );
  }
}
