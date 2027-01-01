import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../src/rust/api.dart';
import '../state/vpn_controller.dart';
import '../theme/app_theme.dart';
import 'subscriptions_page.dart';
import 'widgets/auto_tile.dart';
import 'widgets/common.dart';
import 'widgets/dialogs.dart';
import 'widgets/power_orb.dart';
import 'widgets/server_tile.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.onOpenServers});

  final VoidCallback onOpenServers;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _url = TextEditingController();
  bool _showLog = false;
  bool _starting = false;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _toggle(VpnController vpn) async {
    if (vpn.busy || _starting) return;
    if (vpn.running) {
      await vpn.disconnect();
      return;
    }
    NodeDto? node = vpn.selected;
    if (vpn.autoBest) {
      setState(() => _starting = true);
      try {
        node = await vpn.bestNode() ?? node;
      } finally {
        if (mounted) setState(() => _starting = false);
      }
    }
    node ??= vpn.nodes.isEmpty ? null : vpn.nodes.first;
    if (node == null) {
      if (mounted) await showAddSubscription(context, vpn);
      return;
    }
    await vpn.connect(node);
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

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    final colors = VisionColors.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final desktop = width >= 900;
    final bottom = desktop ? 36.0 : 128.0;
    final connecting = vpn.busy || _starting;

    return Scaffold(
      backgroundColor: colors.glass || colors.ambient
          ? Colors.transparent
          : colors.background,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: ListView(
              padding: EdgeInsets.fromLTRB(20, 18, 20, bottom),
              children: [
                HomeHeader(
                  trailing: IconButton(
                    tooltip: 'Лог движка',
                    onPressed: () => showEngineLog(context, vpn),
                    icon: const Icon(Icons.terminal_rounded, size: 18),
                  ),
                ),
                const SizedBox(height: 24),
                Center(
                  child: PowerOrb(
                    running: vpn.running,
                    busy: connecting,
                    onTap: () => _toggle(vpn),
                    size: desktop ? 224 : 208,
                  ),
                ),
                const SizedBox(height: 18),
                Center(
                  child: Column(
                    children: [
                      Text(
                        connecting
                            ? 'ПОДКЛЮЧЕНИЕ'
                            : vpn.running
                                ? 'ЗАЩИЩЕНО'
                                : 'НЕ ПОДКЛЮЧЕНО',
                        style: TextStyle(
                          color: connecting
                              ? colors.warning
                              : vpn.running
                                  ? colors.accent
                                  : colors.muted,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.8,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        vpn.running
                            ? (vpn.selected?.name ?? 'Туннель активен')
                            : vpn.proxyMode
                                ? 'Локальный прокси 127.0.0.1:${vpn.proxyPort}'
                                : 'Нажмите, чтобы подключиться',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.text,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (vpn.running && vpn.selected != null) ...[
                        const SizedBox(height: 5),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _QualityDot(vpn: vpn),
                            const SizedBox(width: 5),
                            Text(
                              '${vpn.selected!.transport.toUpperCase()} · '
                              '${_pingText(vpn)}',
                              style: TextStyle(
                                color: colors.muted,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                if (vpn.running) ...[
                  const SizedBox(height: 20),
                  _StatsCard(vpn: vpn),
                ],
                if (vpn.error != null) ...[
                  const SizedBox(height: 16),
                  _ErrorCard(
                    text: vpn.error!,
                    onClose: vpn.clearError,
                  ),
                ],
                const SizedBox(height: 24),
                _ProviderCard(
                  vpn: vpn,
                  urlController: _url,
                  onManage: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const SubscriptionsPage(),
                    ),
                  ),
                  onAdd: () => showAddSubscription(context, vpn),
                  onPaste: () => _paste(vpn),
                  onRefresh: vpn.refresh,
                ),
                if (vpn.nodes.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  SectionLabel(
                    'AUTO-режимы',
                    trailing: Text(
                      'лучший сервер группы',
                      style: TextStyle(color: colors.muted, fontSize: 10),
                    ),
                  ),
                  VisionCard(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      children: [
                        for (final mode in vpn.autoModes)
                          AutoModeTile(
                            mode: mode,
                            ping: vpn.autoPing(mode),
                            protocol: vpn.autoProtocol(mode),
                            active: vpn.activeAutoId == mode.id,
                            running: vpn.running,
                            busy: vpn.busy,
                            onTap: () => vpn.connectAuto(mode.id),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                SectionLabel(
                  'Серверы',
                  trailing: TextButton(
                    onPressed: widget.onOpenServers,
                    child: Text('Все (${vpn.nodes.length})'),
                  ),
                ),
                if (vpn.nodes.isEmpty)
                  VisionCard(
                    child: EmptyState(
                      icon: Icons.dns_outlined,
                      title: 'Список серверов пуст',
                      message: 'Добавьте ссылку на подписку выше или вставьте '
                          'ссылку vless://…',
                    ),
                  )
                else
                  VisionCard(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      children: [
                        for (final node in vpn.sortedNodes.take(5))
                          ServerTile(
                            node: node,
                            selected: vpn.selected?.rawUri == node.rawUri,
                            favorite: vpn.isFavorite(node),
                            ping: vpn.pings[node.rawUri],
                            speed: vpn.speeds[node.rawUri],
                            compact: true,                            onTap: () => vpn.select(node),
                            onFavorite: () => vpn.toggleFavorite(node),
                          ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () =>
                                    showAddSubscription(context, vpn),
                                icon: const Icon(Icons.add_rounded, size: 16),
                                label: const Text('Добавить'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => _paste(vpn),
                                icon: const Icon(Icons.content_paste_rounded,
                                    size: 15),
                                label: const Text('Вставить'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        onPressed: () => showTelegramHelp(context, vpn),
                        icon: const Icon(Icons.send_rounded, size: 15),
                        label: const Text('Telegram через прокси'),
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        setState(() => _showLog = !_showLog);
                        if (_showLog) await showEngineLog(context, vpn);
                        if (mounted) setState(() => _showLog = false);
                      },
                      child: const Text('Диагностика'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _pingText(VpnController vpn) {
    final ping = vpn.selected == null ? null : vpn.pings[vpn.selected!.rawUri];
    return ping == null || ping <= 0 ? 'пинг —' : '$ping мс';
  }
}

class _QualityDot extends StatelessWidget {
  const _QualityDot({required this.vpn});
  final VpnController vpn;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final ping = vpn.selected == null ? null : vpn.pings[vpn.selected!.rawUri];
    final color = ping == null || ping <= 0
        ? colors.muted
        : ping < 90
            ? colors.accent
            : ping < 200
                ? colors.warning
                : colors.danger;
    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.vpn});
  final VpnController vpn;

  String _speed(int bps) {
    if (bps <= 0) return '0 Б/с';
    if (bps < 1024) return '$bps Б/с';
    if (bps < 1024 * 1024) return '${(bps / 1024).toStringAsFixed(1)} КБ/с';
    return '${(bps / 1024 / 1024).toStringAsFixed(1)} МБ/с';
  }

  String _bytes(int b) {
    if (b < 1024) return '$b Б';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} КБ';
    if (b < 1024 * 1024 * 1024) {
      return '${(b / 1024 / 1024).toStringAsFixed(1)} МБ';
    }
    return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} ГБ';
  }

  String _uptime(DateTime? from) {
    if (from == null) return '00:00:00';
    final d = DateTime.now().difference(from);
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return VisionCard(
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _Stat(
                  icon: Icons.south_rounded,
                  label: 'Загрузка',
                  value: _speed(vpn.downBps),
                ),
              ),
              Container(width: 1, height: 34, color: colors.border),
              Expanded(
                child: _Stat(
                  icon: Icons.north_rounded,
                  label: 'Отдача',
                  value: _speed(vpn.upBps),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: colors.border),
          ),
          Row(
            children: [
              Expanded(
                child: _Stat(
                  icon: Icons.public_rounded,
                  label: 'Внешний IP',
                  value: vpn.externalIp.isEmpty ? '—' : vpn.externalIp,
                  small: true,
                ),
              ),
              Container(width: 1, height: 34, color: colors.border),
              Expanded(
                child: _Stat(
                  icon: Icons.schedule_rounded,
                  label: 'Время',
                  value: _uptime(vpn.connectedAt),
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Text(
            '↓ ${_bytes(vpn.downTotal)}   ·   ↑ ${_bytes(vpn.upTotal)}',
            style: TextStyle(
              color: colors.muted,
              fontSize: 9.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: colors.border),
          const SizedBox(height: 8),
          _SpeedTestRow(vpn: vpn),
        ],
      ),
    );
  }
}

class _SpeedTestRow extends StatelessWidget {
  const _SpeedTestRow({required this.vpn});
  final VpnController vpn;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final uri = vpn.selected?.rawUri;
    final known = uri == null ? null : vpn.speeds[uri];
    final value = vpn.testingSpeed ? null : vpn.lastSpeed ?? known;
    return Row(
      children: [
        Icon(Icons.speed_rounded, size: 15, color: colors.accent),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            vpn.testingSpeed
                ? 'Измеряем скорость…'
                : value == null
                    ? 'Скорость канала не измерялась'
                    : '${value.toStringAsFixed(1)} Мбит/с · сохраняется для сервера',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.muted, fontSize: 10),
          ),
        ),
        const SizedBox(width: 6),
        TextButton(
          onPressed: vpn.testingSpeed ? null : vpn.testSpeed,
          child: vpn.testingSpeed
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Проверить'),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.icon,
    required this.label,
    required this.value,
    this.small = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 14, color: colors.accent.withValues(alpha: 0.8)),
        const SizedBox(width: 7),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: colors.muted,
                fontSize: 8.5,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: TextStyle(
                color: colors.text,
                fontSize: small ? 10.5 : 12.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.text, required this.onClose});
  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 10, 6, 10),
      decoration: BoxDecoration(
        color: colors.danger.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.danger.withValues(alpha: 0.32)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 17, color: colors.danger),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colors.danger, fontSize: 11, height: 1.3),
            ),
          ),
          IconButton(
            onPressed: onClose,
            icon: const Icon(Icons.close_rounded, size: 15),
            color: colors.muted,
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(backgroundColor: Colors.transparent),
          ),
        ],
      ),
    );
  }
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({
    required this.vpn,
    required this.urlController,
    required this.onManage,
    required this.onAdd,
    required this.onPaste,
    required this.onRefresh,
  });

  final VpnController vpn;
  final TextEditingController urlController;
  final VoidCallback onManage;
  final VoidCallback onAdd;
  final VoidCallback onPaste;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final active =
        vpn.activeSub >= 0 && vpn.activeSub < vpn.subscriptions.length
            ? vpn.subscriptions[vpn.activeSub]
            : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionLabel(
          'Провайдер',
          trailing: TextButton(
            onPressed: onManage,
            child: const Text('Управление'),
          ),
        ),
        VisionCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: colors.accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.layers_rounded,
                      size: 17,
                      color: colors.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          active?.name ?? 'Подписка не добавлена',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.text,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          active == null
                              ? 'Добавьте ссылку, чтобы загрузить серверы'
                              : '${vpn.nodes.length} серверов · '
                                  '${vpn.lastUpdated == null ? 'не обновлялась' : 'обновлена'}',
                          style: TextStyle(color: colors.muted, fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: onRefresh,
                    tooltip: 'Обновить',
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              if (vpn.subscriptions.length > 1) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 31,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: vpn.subscriptions.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (context, i) => Pill(
                      label: vpn.subscriptions[i].name,
                      active: i == vpn.activeSub,
                      icon: Icons.check_rounded,
                      onTap: () => vpn.switchSubscription(i),
                    ),
                  ),
                ),
              ],
              if (active == null) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: urlController,
                  decoration: InputDecoration(
                    hintText: 'https://example.com/sub',
                    prefixIcon: const Icon(Icons.link_rounded, size: 18),
                    suffixIcon: IconButton(
                      onPressed: onPaste,
                      tooltip: 'Вставить',
                      icon: const Icon(Icons.content_paste_rounded, size: 17),
                    ),
                  ),
                  onSubmitted: (_) {
                    if (urlController.text.trim().isNotEmpty) {
                      vpn.addSubscription(urlController.text.trim());
                    }
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () {
                          if (urlController.text.trim().isNotEmpty) {
                            vpn.addSubscription(urlController.text.trim());
                          } else {
                            onAdd();
                          }
                        },
                        child: const Text('Добавить'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: onAdd,
                      child: const Text('Из буфера'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
