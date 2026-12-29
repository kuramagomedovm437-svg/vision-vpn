import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/vpn_controller.dart';
import '../theme/app_theme.dart';
import 'widgets/common.dart';

class RoutingPage extends StatefulWidget {
  const RoutingPage({super.key});

  @override
  State<RoutingPage> createState() => _RoutingPageState();
}

class _RoutingPageState extends State<RoutingPage> {
  final _domains = TextEditingController();
  final _cidrs = TextEditingController();
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    final vpn = context.read<VpnController>();
    _domains.text = vpn.directDomains.join('\n');
    _cidrs.text = vpn.directCidrs.join('\n');
    _loaded = true;
  }

  @override
  void dispose() {
    _domains.dispose();
    _cidrs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    final colors = VisionColors.of(context);

    final profiles = <_Profile>[
      const _Profile(
        id: 'global',
        title: 'Глобальный',
        description: 'Весь трафик идёт через VPN-сервер',
        primary: 'Всё через VPN',
        secondary: 'Без обхода',
      ),
      const _Profile(
        id: 'lan',
        title: 'Обход LAN',
        description: 'Локальные адреса открываются напрямую',
        primary: 'LAN напрямую',
        secondary: 'Остальное через VPN',
      ),
      const _Profile(
        id: 'ru',
        title: 'Обход РФ и LAN',
        description: 'Популярные российские сайты и локальная сеть — напрямую',
        primary: 'RU + LAN напрямую',
        secondary: 'Остальное через VPN',
      ),
      const _Profile(
        id: 'custom',
        title: 'Свой список',
        description: 'Только домены и IP из ваших списков идут напрямую',
        primary: 'Свои правила',
        secondary: 'Остальное через VPN',
      ),
    ];

    return PageBody(
      back: true,
      title: 'Маршрутизация',
      subtitle: 'Управление правилами трафика',
      bottomPadding: 32,
      children: [
        for (final profile in profiles) ...[
          _ProfileCard(
            profile: profile,
            selected: vpn.routing == profile.id,
            onTap: () => vpn.setRouting(profile.id),
          ),
          const SizedBox(height: 8),
        ],
        if (vpn.routing == 'ru') ...[
          const SizedBox(height: 12),
          SectionLabel('Списки GeoIP / Geosite'),
          SettingsGroup(
            children: [
              SettingsTile(
                icon: Icons.travel_explore_rounded,
                title: 'Скачивать списки РФ',
                subtitle: vpn.geoRules
                    ? 'GeoIP и Geosite обновляются раз в неделю'
                    : 'Используется встроенный список доменов',
                trailing: Switch(
                  value: vpn.geoRules,
                  onChanged: vpn.setGeoRules,
                ),
                onTap: () => vpn.setGeoRules(!vpn.geoRules),
              ),
            ],
          ),
        ],
        if (vpn.routing == 'custom') ...[
          const SizedBox(height: 12),
          SectionLabel('Свои правила'),
          VisionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Домены',
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _domains,
                  minLines: 3,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    hintText: 'example.com\nanother.org',
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'IP / CIDR',
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _cidrs,
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    hintText: '10.0.0.0/8\n192.168.0.0/16',
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      await vpn.setDirectLists(
                        domains: _domains.text,
                        cidrs: _cidrs.text,
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Списки сохранены')),
                        );
                      }
                    },
                    child: const Text('Сохранить списки'),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, size: 14, color: colors.muted),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Обход РФ использует встроенный список популярных российских '
                'доменов. GeoIP/Geosite базы не скачиваются — приложение '
                'остаётся автономным.',
                style: TextStyle(
                  color: colors.muted,
                  fontSize: 10.5,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Profile {
  const _Profile({
    required this.id,
    required this.title,
    required this.description,
    required this.primary,
    required this.secondary,
  });

  final String id;
  final String title;
  final String description;
  final String primary;
  final String secondary;
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.profile,
    required this.selected,
    required this.onTap,
  });

  final _Profile profile;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return VisionCard(
      onTap: onTap,
      color: selected ? colors.accent.withValues(alpha: 0.06) : colors.surface,
      borderColor:
          selected ? colors.accent.withValues(alpha: 0.5) : colors.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 17,
                height: 17,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? colors.accent : colors.muted,
                    width: 1.5,
                  ),
                  color: selected ? colors.accent : Colors.transparent,
                ),
                child: selected
                    ? Icon(Icons.check_rounded,
                        size: 11, color: colors.onAccent)
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  profile.title,
                  style: TextStyle(
                    color: selected ? colors.accent : colors.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Icon(Icons.more_vert_rounded, size: 17, color: colors.muted),
            ],
          ),
          const SizedBox(height: 7),
          Padding(
            padding: const EdgeInsets.only(left: 27),
            child: Text(
              profile.description,
              style:
                  TextStyle(color: colors.muted, fontSize: 10.5, height: 1.35),
            ),
          ),
          const SizedBox(height: 9),
          Padding(
            padding: const EdgeInsets.only(left: 27),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Pill(
                    label: profile.primary,
                    active: selected,
                    icon: Icons.bolt_rounded),
                Pill(label: profile.secondary),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
