import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/vpn_controller.dart';
import '../theme/app_theme.dart';
import 'subscriptions_page.dart';
import 'widgets/auto_tile.dart';
import 'widgets/common.dart';
import 'widgets/dialogs.dart';
import 'widgets/server_tile.dart';

class ServersPage extends StatefulWidget {
  const ServersPage({super.key});

  @override
  State<ServersPage> createState() => _ServersPageState();
}

class _ServersPageState extends State<ServersPage> {
  final _search = TextEditingController();
  bool _favoritesOnly = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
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
    final query = _search.text.trim().toLowerCase();
    final nodes = vpn.sortedNodes.where((node) {
      if (_favoritesOnly && !vpn.isFavorite(node)) return false;
      if (query.isEmpty) return true;
      return node.name.toLowerCase().contains(query) ||
          node.address.toLowerCase().contains(query) ||
          node.transport.toLowerCase().contains(query);
    }).toList();

    return PageBody(
      title: 'Серверы',
      subtitle:
          '${vpn.nodes.length} серверов · ${vpn.subscriptions.length} подписок',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Пинг всех',
            onPressed: vpn.pinging ? null : vpn.pingAll,
            icon: vpn.pinging
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.speed_rounded, size: 18),
          ),
          const SizedBox(width: 6),
          PopupMenuButton<String>(
            tooltip: 'Сортировка',
            initialValue: vpn.sortBy,
            onSelected: vpn.setSortBy,
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'default', child: Text('По порядку')),
              PopupMenuItem(value: 'smart', child: Text('По качеству')),
              PopupMenuItem(value: 'ping', child: Text('По пингу')),
              PopupMenuItem(value: 'name', child: Text('По имени')),
            ],
            icon: const Icon(Icons.swap_vert_rounded, size: 19),
          ),
        ],
      ),
      children: [
        if (vpn.subscriptions.length > 1) ...[
          SizedBox(
            height: 32,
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
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Поиск серверов…',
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
        Row(
          children: [
            Pill(
              label: 'Избранное',
              icon: Icons.star_rounded,
              active: _favoritesOnly,
              onTap: () => setState(() => _favoritesOnly = !_favoritesOnly),
            ),
            const Spacer(),
            if (vpn.nodes.isNotEmpty)
              Text(
                '${nodes.length} показано',
                style: TextStyle(color: colors.muted, fontSize: 10),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (vpn.nodes.isNotEmpty &&
            !_favoritesOnly &&
            _search.text.trim().isEmpty) ...[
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
          const SizedBox(height: 12),
        ],
        if (vpn.nodes.isEmpty)
          VisionCard(
            child: EmptyState(
              icon: Icons.dns_outlined,
              title: 'Серверов пока нет',
              message: 'Добавьте подписку или вставьте ссылку vless://…',
            ),
          )
        else if (nodes.isEmpty)
          VisionCard(
            child: EmptyState(
              icon: Icons.search_off_rounded,
              title: 'Ничего не найдено',
              message: 'Измените запрос или выключите фильтр избранного.',
            ),
          )
        else
          VisionCard(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
                for (final node in nodes)
                  ServerTile(
                    node: node,
                    selected: vpn.selected?.rawUri == node.rawUri,
                    favorite: vpn.isFavorite(node),
                    ping: vpn.pings[node.rawUri],
                    speed: vpn.speeds[node.rawUri],
                    status: vpn.healthOf(node),
                    onTap: () => vpn.select(node),
                    onFavorite: () => vpn.toggleFavorite(node),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: vpn.nodes.isEmpty ? null : () => vpn.connectBest(),
                icon: const Icon(Icons.bolt_rounded, size: 18),
                label: const Text('Лучший сервер'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SubscriptionsPage()),
              ),
              child: const Text('Подписки'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                onPressed: () => showAddSubscription(context, vpn),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Добавить подписку'),
              ),
            ),
            TextButton.icon(
              onPressed: () => _paste(vpn),
              icon: const Icon(Icons.content_paste_rounded, size: 16),
              label: const Text('Вставить'),
            ),
          ],
        ),
      ],
    );
  }
}
