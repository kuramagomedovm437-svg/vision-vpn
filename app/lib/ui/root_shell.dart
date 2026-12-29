import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'browser_page.dart';
import 'home_page.dart';
import 'servers_page.dart';
import 'settings_page.dart';
import 'widgets/glass.dart';
import 'widgets/vision_mark.dart';

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  int _index = 0;

  static const _items = [
    (Icons.home_rounded, Icons.home_outlined, 'Главная'),
    (Icons.dns_rounded, Icons.dns_outlined, 'Серверы'),
    (Icons.explore_rounded, Icons.explore_outlined, 'Браузер'),
    (Icons.settings_rounded, Icons.settings_outlined, 'Настройки'),
  ];

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final desktop = width >= 900;

    final pages = <Widget>[
      HomePage(onOpenServers: () => setState(() => _index = 1)),
      const ServersPage(),
      BrowserPage(active: _index == 2),
      const SettingsPage(),
    ];

    return Scaffold(
      body: desktop
          ? Row(
              children: [
                _Rail(
                  index: _index,
                  items: _items,
                  onSelect: (value) => setState(() => _index = value),
                ),
                Expanded(
                  child: IndexedStack(index: _index, children: pages),
                ),
              ],
            )
          : IndexedStack(index: _index, children: pages),
      bottomNavigationBar: desktop
          ? null
          : _BottomBar(
              index: _index,
              items: _items,
              onSelect: (value) => setState(() => _index = value),
            ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.index,
    required this.items,
    required this.onSelect,
  });

  final int index;
  final List<(IconData, IconData, String)> items;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return GlassBar(
      border: Border(top: BorderSide(color: colors.border)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: _NavItem(
                    icon: items[i].$1,
                    inactiveIcon: items[i].$2,
                    label: items[i].$3,
                    active: i == index,
                    onTap: () => onSelect(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.inactiveIcon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final IconData inactiveIcon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: active ? colors.accent.withValues(alpha: 0.12) : null,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: active
                  ? colors.accent.withValues(alpha: 0.35)
                  : Colors.transparent,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                active ? icon : inactiveIcon,
                size: 20,
                color: active ? colors.accent : colors.muted,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? colors.accent : colors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail({
    required this.index,
    required this.items,
    required this.onSelect,
  });

  final int index;
  final List<(IconData, IconData, String)> items;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return GlassBar(
      border: Border(right: BorderSide(color: colors.border)),
      child: SizedBox(
        width: 228,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 26, 20, 30),
                child: Row(
                  children: [
                    VisionMark(size: 34),
                    SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'VISION',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            letterSpacing: 1.4,
                          ),
                        ),
                        Text(
                          'CLIENT',
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                            fontSize: 9,
                            letterSpacing: 2.2,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              for (var i = 0; i < items.length; i++)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(13),
                      onTap: () => onSelect(i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: i == index
                              ? colors.accent.withValues(alpha: 0.12)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: i == index
                                ? colors.accent.withValues(alpha: 0.3)
                                : Colors.transparent,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              i == index ? items[i].$1 : items[i].$2,
                              size: 19,
                              color: i == index ? colors.accent : colors.muted,
                            ),
                            const SizedBox(width: 11),
                            Text(
                              items[i].$3,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: i == index
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: i == index ? colors.accent : colors.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Text(
                  'v0.1.0',
                  style: TextStyle(color: colors.muted, fontSize: 9.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
