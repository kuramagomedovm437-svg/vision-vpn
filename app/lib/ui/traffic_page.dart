import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/vpn_controller.dart';
import '../theme/app_theme.dart';
import 'widgets/common.dart';

class TrafficPage extends StatefulWidget {
  const TrafficPage({super.key});

  @override
  State<TrafficPage> createState() => _TrafficPageState();
}

class _TrafficPageState extends State<TrafficPage> with WidgetsBindingObserver {
  int _days = 1;
  bool _loading = true;
  bool _allowed = false;
  List<UsageEntry> _entries = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The user may have just granted Usage Access in system settings.
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final vpn = context.read<VpnController>();
    final allowed = await vpn.usageAccess();
    final entries =
        allowed ? await vpn.usageStats(_days) : const <UsageEntry>[];
    if (!mounted) return;
    setState(() {
      _allowed = allowed;
      _entries = entries;
      _loading = false;
    });
  }

  Future<void> _setDays(int days) async {
    setState(() {
      _days = days;
      _loading = true;
    });
    await _load();
  }

  String _bytes(int b) {
    if (b < 1024) return '$b Б';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} КБ';
    if (b < 1024 * 1024 * 1024) {
      return '${(b / 1024 / 1024).toStringAsFixed(1)} МБ';
    }
    return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} ГБ';
  }

  @override
  Widget build(BuildContext context) {
    final vpn = context.read<VpnController>();
    final colors = VisionColors.of(context);
    final maxTotal = _entries.isEmpty
        ? 1
        : _entries.map((e) => e.total).reduce((a, b) => a > b ? a : b);

    return PageBody(
      back: true,
      title: 'Трафик приложений',
      subtitle: 'Счётчики Android за выбранный период',
      bottomPadding: 32,
      trailing: IconButton(
        onPressed: _load,
        tooltip: 'Обновить',
        icon: const Icon(Icons.refresh_rounded, size: 18),
      ),
      children: [
        Row(
          children: [
            Pill(
              label: '24 часа',
              active: _days == 1,
              onTap: () => _setDays(1),
            ),
            const SizedBox(width: 6),
            Pill(
              label: '7 дней',
              active: _days == 7,
              onTap: () => _setDays(7),
            ),
            const SizedBox(width: 6),
            Pill(
              label: '30 дней',
              active: _days == 30,
              onTap: () => _setDays(30),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (!_allowed)
          VisionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.insights_rounded,
                        size: 20, color: colors.accent),
                    const SizedBox(width: 9),
                    Text(
                      'Нужен доступ к статистике',
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Android считает трафик приложений, но показывает его только '
                  'после разрешения «Доступ к использованию». Откройте системные '
                  'настройки, найдите Vision client и включите доступ.',
                  style: TextStyle(
                    color: colors.muted,
                    fontSize: 11.5,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      await vpn.openUsageSettings();
                    },
                    child: const Text('Открыть настройки доступа'),
                  ),
                ),
              ],
            ),
          )
        else if (_entries.isEmpty)
          VisionCard(
            child: EmptyState(
              icon: Icons.data_usage_rounded,
              title: 'Данных пока нет',
              message: 'Android ещё не собрал статистику за этот период.',
            ),
          )
        else
          VisionCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                for (final entry in _entries)
                  _UsageTile(
                    entry: entry,
                    max: maxTotal,
                    bytes: _bytes,
                  ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, size: 14, color: colors.muted),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Показан весь сетевой трафик приложений (Wi-Fi и мобильная '
                'сеть) по данным системы. Отдельного учёта только через VPN '
                'Android не предоставляет.',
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

class _UsageTile extends StatelessWidget {
  const _UsageTile({
    required this.entry,
    required this.max,
    required this.bytes,
  });

  final UsageEntry entry;
  final int max;
  final String Function(int) bytes;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final ratio = max <= 0 ? 0.0 : (entry.total / max).clamp(0.0, 1.0);
    final initial = entry.label.isEmpty ? '?' : entry.label[0].toUpperCase();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(
        children: [
          Container(
            width: 31,
            height: 31,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              initial,
              style: TextStyle(
                color: colors.accent,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.label,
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
                  entry.package,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.muted, fontSize: 9),
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 3,
                    backgroundColor: colors.surfaceAlt,
                    color: colors.accent.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                bytes(entry.total),
                style: TextStyle(
                  color: colors.text,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '↓ ${bytes(entry.rx)}  ↑ ${bytes(entry.tx)}',
                style: TextStyle(
                  color: colors.muted,
                  fontSize: 8.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
