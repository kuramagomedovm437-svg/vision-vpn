import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../src/rust/api.dart' as rust;

/// DNS resolvers offered in settings. Queries always go through the proxy.
class DnsPreset {
  const DnsPreset(this.name, this.address);
  final String name;
  final String address;
}

const dnsPresets = <DnsPreset>[
  DnsPreset('Cloudflare (DoH)', 'https://1.1.1.1/dns-query'),
  DnsPreset('Google (DoH)', 'https://8.8.8.8/dns-query'),
  DnsPreset('Quad9 (DoH)', 'https://9.9.9.9/dns-query'),
  DnsPreset(
      'AdGuard (DoH, без рекламы)', 'https://dns.adguard-dns.com/dns-query'),
  DnsPreset('Cloudflare (DoT)', 'tls://1.1.1.1'),
  DnsPreset('Google (DoT)', 'tls://8.8.8.8'),
];

/// One "AUTO" profile from the server list (e.g. «Быстрый | AUTO»). It is a
/// virtual profile: when tapped the app pings its candidate nodes and connects
/// to the one with the best score (latency + measured throughput + health).
class AutoMode {
  const AutoMode({
    required this.id,
    required this.emoji,
    required this.title,
  });

  final String id;
  final String emoji;
  final String title;

  String get label => '$emoji $title | AUTO';
}

/// One app row in the traffic screen (Android usage access).
class UsageEntry {
  UsageEntry({
    required this.package,
    required this.label,
    required this.rx,
    required this.tx,
  });

  final String package;
  final String label;
  final int rx;
  final int tx;

  int get total => rx + tx;
}

/// Last known state of one server: success/failure time and the failure note.
class NodeHealth {
  NodeHealth({required this.ok, required this.at, this.error = ''});

  final bool ok;
  final DateTime at;
  final String error;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        'at': at.millisecondsSinceEpoch,
        'error': error,
      };

  static NodeHealth? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final at = raw['at'];
    if (at is! num) return null;
    return NodeHealth(
      ok: raw['ok'] == true,
      at: DateTime.fromMillisecondsSinceEpoch(at.toInt()),
      error: raw['error'] is String ? raw['error'] as String : '',
    );
  }
}

/// One saved subscription: display name + URL.
class SubEntry {
  SubEntry(this.name, this.url);
  String name;
  String url;

  Map<String, dynamic> toJson() => {'name': name, 'url': url};

  factory SubEntry.fromJson(Map<String, dynamic> json) => SubEntry(
        (json['name'] as String?) ?? 'Подписка',
        (json['url'] as String?) ?? '',
      );
}

/// Control-plane state for the UI. Payload never passes through Dart.
class VpnController extends ChangeNotifier {
  static const _channel = MethodChannel('vpn/service');

  final List<rust.NodeDto> nodes = [];
  final Map<String, int?> pings = {};

  /// Favourite nodes, keyed by `rawUri` so they survive subscription refresh.
  final Set<String> favorites = {};

  /// Saved subscriptions; [activeSub] points at the one shown in the list.
  final List<SubEntry> subscriptions = [];
  int activeSub = -1;

  rust.NodeDto? selected;
  bool running = false;
  bool busy = false;
  String? error;
  String subscriptionUrl = '';
  String dnsDoh = 'https://1.1.1.1/dns-query';
  int mtu = 0;
  bool blockAds = true;
  bool killSwitch = false;
  bool ipv6 = false;
  String stack = 'mixed';
  bool proxyMode = false;
  int proxyPort = 1080;
  int autoUpdateMinutes = 360;

  /// Off by default: refreshing on every launch is what wiped the list when the
  /// mobile link was down. Manual refresh and the timer still work.
  bool updateOnLaunch = false;

  /// `emoji` or `badge`.
  String flagStyle = 'emoji';

  /// Routing preset: `global`, `lan`, `ru` or `custom`.
  String routing = 'lan';
  List<String> directDomains = [];
  List<String> directCidrs = [];

  /// Download GeoIP/Geosite binary rule-sets for the "ru" preset.
  bool geoRules = false;

  /// Switch to the next fastest server after repeated tunnel failures.
  bool failover = false;

  /// Splits the TLS ClientHello into several records (DPI-friendly).
  bool tlsFragment = false;

  /// VLESS multiplexing (smux) for plain TCP nodes.
  bool mux = false;

  /// Measured throughput per node (Mbit/s), keyed by `rawUri`.
  final Map<String, double> speeds = {};
  final Map<String, NodeHealth> health = {};
  bool testingSpeed = false;
  double? lastSpeed;

  /// Server list order: `default`, `ping` (fastest first) or `name`.
  String sortBy = 'default';

  /// Currently active AUTO profile, or null for a manual server selection.
  String? activeAutoId;

  static const autoModeCatalog = <AutoMode>[
    AutoMode(id: 'fast', emoji: '⚡', title: 'Быстрый'),
    AutoMode(id: 'other', emoji: '🌍', title: 'Остальные'),
    AutoMode(id: 'gemini', emoji: '⭐', title: 'Gemini'),
    AutoMode(id: 'lte', emoji: '📱', title: 'LTE'),
  ];

  List<AutoMode> get autoModes => autoModeCatalog;

  AutoMode? autoModeById(String? id) {
    if (id == null) return null;
    for (final m in autoModeCatalog) {
      if (m.id == id) return m;
    }
    return null;
  }

  AutoMode? get activeAutoMode => autoModeById(activeAutoId);

  /// Maps a server name to one AUTO bucket. LTE/mobile nodes get their own
  /// group, premium "Gemini" nodes another, and the remaining well-known
  /// western locations form "Остальные"; everything else is "Быстрый".
  /// The order matters: «LTE - Швейцария» is LTE, not Остальные.
  static String autoGroupOfName(String name) {
    final n = name.toLowerCase();
    if (RegExp(r'(lte|4g|5g|mobile|моб|сотов|\bмтс\b|\bбилайн\b|\bмегафон\b)')
        .hasMatch(n)) {
      return 'lte';
    }
    if (RegExp(r'(gemini|premium|премиум|pro\b)').hasMatch(n)) {
      return 'gemini';
    }
    if (RegExp(
            r'(🇪🇺|🇩🇪|🇳🇱|🇫🇮|🇵🇱|🇫🇷|🇬🇧|🇺🇸|🇨🇦|🇯🇵|🇸🇬|🇭🇰|🇹🇷|🇮🇱|🇨🇭|🇳🇴|🇸🇪|🇦🇹|🇧🇪|🇪🇸|🇮🇹|🇨🇿|🇪🇪|🇱🇻|🇱🇹|🇦🇪|🇰🇷|🇦🇺|🇮🇪|🇩🇰|🇷🇴|герман|german|нидер|nether|финл|finland|польш|poland|франц|france|британ|united kingdom|london|сша|usa|америк|канад|canada|япон|japan|сингап|singapore|гонкон|hong kong|турц|turkey|израил|israel|швейц|swiss|норвег|norway|швец|sweden|австр|austria|испан|spain|итал|italy|чехи|czech|эстон|eston|латв|latvia|литв|lithuan|корея|korea|австрал|australia)')
        .hasMatch(n)) {
      return 'other';
    }
    return 'fast';
  }

  List<rust.NodeDto> nodesForAuto(String id) =>
      nodes.where((n) => autoGroupOfName(n.name) == id).toList();

  int? pingForAuto(AutoMode mode) {
    int? best;
    for (final n in nodesForAuto(mode.id)) {
      final p = pings[n.rawUri];
      if (p != null && p > 0 && (best == null || p < best)) best = p;
    }
    return best;
  }

  int? autoPing(AutoMode mode) => pingForAuto(mode);

  /// Protocol tag shown on an AUTO row: the selected node when it belongs to
  /// the group, otherwise the first candidate.
  String autoProtocol(AutoMode mode) {
    final list = nodesForAuto(mode.id);
    if (list.isEmpty) return 'VLESS | TCP | Reality | JSON';
    final current = selected;
    final node = current != null && autoGroupOfName(current.name) == mode.id
        ? current
        : list.first;
    return protocolTagFor(node);
  }

  /// Human-readable protocol chain, e.g. `VLESS | WebSocket | TLS | JSON` or
  /// `VLESS | TCP | Reality | JSON` (the tag line in the Happ server list).
  static String protocolTagFor(rust.NodeDto n) {
    final transport = n.transport.toLowerCase();
    final security = n.security.toLowerCase();
    final parts = <String>['VLESS'];
    if (transport.contains('ws') || transport.contains('websocket')) {
      parts.add('WebSocket');
    } else if (transport.contains('grpc')) {
      parts.add('gRPC');
    } else if (transport.contains('http')) {
      parts.add('HTTPUpgrade');
    } else {
      parts.add('TCP');
    }
    if (security.contains('reality')) {
      parts.add('Reality');
    } else if (security.contains('tls')) {
      parts.add('TLS');
    } else {
      parts.add('None');
    }
    parts.add('JSON');
    return parts.join(' | ');
  }

  /// Connect automatically after launch (Android only).
  bool autoConnect = false;

  /// Treat the power button as "connect the fastest server".
  bool autoBest = false;

  /// Android per-app VPN: `off`, `include` (only listed) or `exclude`.
  String perAppMode = 'off';
  List<String> perAppPackages = [];

  // Live connection stats (bytes).
  int upBps = 0;
  int downBps = 0;
  int upTotal = 0;
  int downTotal = 0;
  String externalIp = '';

  DateTime? lastUpdated;
  DateTime? connectedAt;

  Timer? _autoUpdate;
  Timer? _health;
  Timer? _stats;
  Timer? _ipTimer;
  int _healthFails = 0;
  SharedPreferences? _prefs;
  bool _restored = false;
  bool _autoConnectPending = false;
  bool _speedTestPending = false;
  bool _failoverActive = false;
  String _geoGeosite = '';
  String _geoGeoip = '';
  final List<String> _pendingAdds = [];
  String _sharedSig = '';

  VpnController() {
    _channel.setMethodCallHandler(_onNative);
    _restore();
  }

  @override
  void notifyListeners() {
    super.notifyListeners();
    unawaited(_syncSharedState());
  }

  /// Mirrors the connection state and active profile into the iOS App Group
  /// (read by AppDelegate, PacketTunnel and the Control Center widget). Only
  /// sends when something meaningful changed, so per-second traffic ticks do
  /// not flood the platform channel.
  Future<void> _syncSharedState() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    final auto = activeAutoMode;
    final tag = selected == null ? '' : protocolTagFor(selected!);
    final payload = <String, dynamic>{
      'running': running,
      'busy': busy,
      'status': busy ? 'connecting' : (running ? 'connected' : 'disconnected'),
      'error': error ?? '',
      'nodeName': selected?.name ?? '',
      'protocolTag': tag,
      'profileId': activeAutoId ?? (selected?.rawUri ?? ''),
      'profileTitle': auto != null ? auto.label : (selected?.name ?? 'Vision VPN'),
      'autoModeId': activeAutoId ?? '',
      'autoModeTitle': auto?.title ?? '',
      'appVersion': '1.0',
    };
    final sig = jsonEncode(payload);
    if (sig == _sharedSig) return;
    _sharedSig = sig;
    try {
      await _channel.invokeMethod<void>('syncState', payload);
    } catch (_) {
      // Older host builds / tests without the native side: ignore.
    }
  }

  /// Android: the service reports its real state (also when the user taps
  /// "Отключиться" in the notification, or when startup fails). Deep links
  /// (`vpnclient://add?url=...`) arrive through the same channel.
  Future<dynamic> _onNative(MethodCall call) async {
    if (call.method == 'deepLink') {
      final args = Map<String, dynamic>.from(call.arguments as Map);
      final url = args['url'] as String?;
      if (url != null && url.trim().isNotEmpty) {
        unawaited(addSubscription(url.trim()));
      }
      return null;
    }
    if (call.method == 'quickStart') {
      unawaited(_quickConnect());
      return null;
    }
    if (call.method == 'speedTest') {
      unawaited(_requestSpeedTest());
      return null;
    }
    if (call.method != 'state') return null;
    final args = Map<String, dynamic>.from(call.arguments as Map);
    final isRunning = args['running'] == true;
    final err = args['error'] as String?;
    running = isRunning;
    if (!isRunning) {
      connectedAt = null;
      _health?.cancel();
      _stopStats();
    }
    error = (err == null || err.isEmpty) ? null : err;
    busy = false;
    notifyListeners();
    return null;
  }

  Future<void> _restore() async {
    _prefs = await SharedPreferences.getInstance();
    final p = _prefs!;
    subscriptionUrl = p.getString('sub.url') ?? '';
    final updatedMs = p.getInt('sub.updated');
    if (updatedMs != null) {
      lastUpdated = DateTime.fromMillisecondsSinceEpoch(updatedMs);
    }
    dnsDoh = p.getString('dns.doh') ?? dnsDoh;
    mtu = p.getInt('tun.mtu') ?? mtu;
    // Old builds defaulted to 9000, which stalls on real networks (Telegram).
    if (!(p.getBool('tun.mtu.v2') ?? false)) {
      if (mtu > 1500) mtu = 1500;
      await p.setInt('tun.mtu', mtu);
      await p.setBool('tun.mtu.v2', true);
    }
    // Newer builds default to automatic MTU instead of a fixed 1500.
    if (!(p.getBool('tun.mtu.v3') ?? false)) {
      mtu = 0;
      await p.setInt('tun.mtu', mtu);
      await p.setBool('tun.mtu.v3', true);
    }
    blockAds = p.getBool('adblock') ?? blockAds;
    killSwitch = p.getBool('killswitch') ?? killSwitch;
    ipv6 = p.getBool('ipv6') ?? ipv6;
    stack = p.getString('tun.stack') ?? stack;
    proxyMode = p.getBool('mode.proxy') ?? proxyMode;
    proxyPort = p.getInt('proxy.port') ?? proxyPort;
    autoUpdateMinutes = p.getInt('sub.every') ?? autoUpdateMinutes;
    updateOnLaunch = p.getBool('sub.launch') ?? updateOnLaunch;
    flagStyle = p.getString('ui.flags') ?? flagStyle;
    routing = p.getString('routing.mode') ?? routing;
    sortBy = p.getString('list.sort') ?? sortBy;
    pingMode = p.getString('ping.mode') ?? pingMode;
    autoConnect = p.getBool('conn.auto') ?? autoConnect;
    autoBest = p.getBool('conn.best') ?? autoBest;
    activeAutoId = autoModeById(p.getString('auto.mode'))?.id;
    perAppMode = p.getString('perapp.mode') ?? perAppMode;
    perAppPackages = p.getStringList('perapp.list') ?? perAppPackages;
    geoRules = p.getBool('routing.geo') ?? geoRules;
    failover = p.getBool('conn.failover') ?? failover;
    final rawSpeeds = p.getString('speed.map');
    if (rawSpeeds != null && rawSpeeds.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSpeeds) as Map<String, dynamic>;
        speeds.clear();
        decoded.forEach((key, value) {
          if (value is num && value > 0) speeds[key] = value.toDouble();
        });
      } catch (_) {
        speeds.clear();
      }
    }
    final rawHealth = p.getString('node.health');
    if (rawHealth != null && rawHealth.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawHealth) as Map<String, dynamic>;
        health.clear();
        decoded.forEach((key, value) {
          final entry = NodeHealth.fromJson(value);
          if (entry != null) health[key] = entry;
        });
      } catch (_) {
        health.clear();
      }
    }
    favorites
      ..clear()
      ..addAll(p.getStringList('fav.list') ?? const []);
    directDomains = _decodeList(p.getString('routing.domains'));
    directCidrs = _decodeList(p.getString('routing.cidrs'));

    final rawSubs = p.getString('subs.list');
    if (rawSubs != null && rawSubs.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSubs) as List<dynamic>;
        subscriptions
          ..clear()
          ..addAll(decoded
              .whereType<Map<String, dynamic>>()
              .map(SubEntry.fromJson)
              .where((s) => s.url.isNotEmpty));
      } catch (_) {
        subscriptions.clear();
      }
    }
    // Restore the last good server list so a cold start without network (or
    // with mobile internet jammed) still shows the servers instead of 0.
    final rawNodes = p.getString('sub.nodes');
    if (rawNodes != null && rawNodes.isNotEmpty) {
      try {
        final uris = (jsonDecode(rawNodes) as List<dynamic>)
            .whereType<String>()
            .toList();
        if (uris.isNotEmpty) {
          final restored = await rust.parseSub(text: uris.join('\n'));
          nodes
            ..clear()
            ..addAll(restored);
          final selUri = p.getString('sub.selected');
          rust.NodeDto? keep;
          for (final n in nodes) {
            if (n.rawUri == selUri) {
              keep = n;
              break;
            }
          }
          selected = keep ?? (nodes.isEmpty ? null : nodes.first);
        }
      } catch (_) {
        // Corrupt cache: the next refresh will replace it.
      }
    }
    activeSub = p.getInt('subs.active') ?? -1;
    // Migrate the pre-multi-subscription setting.
    if (subscriptions.isEmpty && subscriptionUrl.isNotEmpty) {
      subscriptions.add(SubEntry(_nameFor(subscriptionUrl), subscriptionUrl));
      activeSub = 0;
    }
    if (activeSub < 0 || activeSub >= subscriptions.length) {
      activeSub = subscriptions.isEmpty ? -1 : 0;
    }
    if (activeSub >= 0) subscriptionUrl = subscriptions[activeSub].url;

    _restored = true;
    var quickStart = false;
    // These one-shot flags and the widget's speed-test trigger are Android-only;
    // on iOS `speedTest` is the native throughput measurement itself.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        quickStart = await _channel.invokeMethod<bool>('quickStart') ?? false;
      } catch (_) {
        // Missing plugin on an older host build.
      }
      // The 4x1 widget's «Проверить» button: measured once the tunnel is up.
      try {
        _speedTestPending =
            await _channel.invokeMethod<bool>('speedTest') ?? false;
      } catch (_) {
        // Missing plugin on an older host build.
      }
    }
    _autoConnectPending = quickStart ||
        (autoConnect && defaultTargetPlatform == TargetPlatform.android);
    notifyListeners();
    final pending = List<String>.from(_pendingAdds);
    _pendingAdds.clear();
    if (pending.isNotEmpty) {
      for (final link in pending) {
        unawaited(addSubscription(link));
      }
      startAutoUpdate();
    } else if (subscriptionUrl.isNotEmpty) {
      startAutoUpdate();
      if (updateOnLaunch) unawaited(refreshIfOnline());
    }
    // Initial launch through a share/deep link (Android intents): the intent
    // was captured before Dart was ready, so ask the native side once.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final link = await _channel.invokeMethod<String>('deepLink');
        if (link != null && link.trim().isNotEmpty) {
          unawaited(addSubscription(link.trim()));
        }
      } catch (_) {
        // No link.
      }
    }
    // The UI process can be recreated while the service keeps running.
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        running = await _channel.invokeMethod<bool>('status') ?? false;
      } else {
        running = await rust.isRunning();
      }
      if (running) _startStats();
    } catch (_) {
      // Native library not ready yet.
    }
    notifyListeners();
  }

  List<String> _decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List<dynamic>).whereType<String>().toList();
    } catch (_) {
      return [];
    }
  }

  void startAutoUpdate([Duration? every]) {
    _autoUpdate?.cancel();
    final period = every ?? Duration(minutes: autoUpdateMinutes);
    if (period.inMinutes < 5) return;
    _autoUpdate = Timer.periodic(period, (_) async {
      if (subscriptionUrl.isEmpty) return;
      // A timer firing while the phone has no data used to replace the list
      // with an error; skip silently and try on the next tick.
      if (!await online()) return;
      await loadSubscription(subscriptionUrl);
    });
  }

  /// Cheap reachability probe; a literal lookup would not touch the network.
  Future<bool> online() async {
    try {
      final result = await InternetAddress.lookup(
        'connectivitycheck.gstatic.com',
      ).timeout(const Duration(seconds: 3));
      return result.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Launch-time refresh. Opened the app ≠ stale data: refreshing on every
  /// login wiped the node list when the mobile link was jammed. Only do it
  /// when the cached list is actually old, and only with a working link.
  Future<void> refreshIfOnline() async {
    if (subscriptionUrl.isEmpty) return;
    final last = lastUpdated;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(hours: 12)) {
      return;
    }
    if (!await online()) return;
    await loadSubscription(subscriptionUrl);
  }

  void setUpdateOnLaunch(bool value) {
    updateOnLaunch = value;
    _save('sub.launch', value);
    notifyListeners();
  }

  Future<void> loadSubscription(String url, {bool addToList = false}) async {
    if (url.isEmpty) return;
    if (!_restored) return;
    if (addToList) {
      if (!subscriptions.any((s) => s.url == url)) {
        subscriptions.add(SubEntry(_nameFor(url), url));
      }
      activeSub = subscriptions.indexWhere((s) => s.url == url);
      await _persistSubs();
    }
    _begin();
    try {
      subscriptionUrl = url;
      final fetched = await rust.fetchSub(url: url);
      if (fetched.isEmpty) {
        error = 'В подписке не найдено ни одной VLESS-ноды';
        return;
      }
      nodes
        ..clear()
        ..addAll(fetched);
      _lastPingAt = null;
      if (selected == null || !nodes.any((n) => n.rawUri == selected!.rawUri)) {
        selected = nodes.first;
      }
      lastUpdated = DateTime.now();
      await _prefs?.setInt('sub.updated', lastUpdated!.millisecondsSinceEpoch);
      await _prefs?.setString('sub.url', url);
      await _cacheNodes();
      await _persistSubs();
      if (_autoConnectPending && !running && !busy && nodes.isNotEmpty) {
        _autoConnectPending = false;
        final fallback = selected ?? nodes.first;
        unawaited(() async {
          final node = autoBest ? (await bestNode() ?? fallback) : fallback;
          if (!running && !busy) await connect(node);
        }());
      }
    } catch (e) {
      error = e.toString();
    } finally {
      _end();
    }
  }

  /// Saves the last good server list and the selected node so they survive a
  /// cold start and a failed refresh without mobile internet.
  Future<void> _cacheNodes() async {
    final p = _prefs;
    if (p == null) return;
    await p.setString(
      'sub.nodes',
      jsonEncode(nodes.map((n) => n.rawUri).toList()),
    );
    final sel = selected;
    if (sel != null) await p.setString('sub.selected', sel.rawUri);
  }

  String _nameFor(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return host.isEmpty ? 'Подписка ${subscriptions.length + 1}' : host;
  }

  Future<void> _persistSubs() async {
    final p = _prefs;
    if (p == null) return;
    await p.setString(
      'subs.list',
      jsonEncode(subscriptions.map((s) => s.toJson()).toList()),
    );
    await p.setInt('subs.active', activeSub);
    await p.setString('sub.url', subscriptionUrl);
  }

  /// Adds (or reuses) a subscription and makes it active. Used by the import
  /// dialog and by `vpnclient://add?url=...` deep links.
  Future<void> addSubscription(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    if (!_restored) {
      _pendingAdds.add(trimmed);
      return;
    }
    await loadSubscription(trimmed, addToList: true);
  }

  Future<void> switchSubscription(int index) async {
    if (index < 0 || index >= subscriptions.length) return;
    activeSub = index;
    await loadSubscription(subscriptions[index].url);
    notifyListeners();
  }

  Future<void> removeSubscription(int index) async {
    if (index < 0 || index >= subscriptions.length) return;
    final wasActive = index == activeSub;
    subscriptions.removeAt(index);
    if (subscriptions.isEmpty) {
      activeSub = -1;
      subscriptionUrl = '';
      nodes.clear();
      selected = null;
      await _prefs?.remove('sub.nodes');
      await _prefs?.remove('sub.selected');
      await _persistSubs();
      notifyListeners();
      return;
    }
    if (wasActive || activeSub >= subscriptions.length) {
      activeSub = index.clamp(0, subscriptions.length - 1);
      await switchSubscription(activeSub);
    } else {
      if (index < activeSub) activeSub--;
      await _persistSubs();
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    if (subscriptionUrl.isEmpty) return;
    await loadSubscription(subscriptionUrl);
    if (nodes.isNotEmpty) await pingAll();
  }

  Future<void> importText(String text) async {
    final parsed = await rust.parseSub(text: text);
    nodes
      ..clear()
      ..addAll(parsed);
    _lastPingAt = null;
    selected = nodes.isEmpty ? null : nodes.first;
    notifyListeners();
  }

  Future<void> pingAll() async {
    if (nodes.isEmpty) return;
    final epoch = ++_pingEpoch;
    final mode = pingMode;
    final list = List<rust.NodeDto>.from(nodes);
    final timeoutMs = mode == 'tcp' ? 1500 : 2000;
    var next = 0;
    var done = 0;
    pinging = true;
    notifyListeners();

    Future<void> worker() async {
      while (true) {
        if (epoch != _pingEpoch) return;
        final index = next++;
        if (index >= list.length) return;
        final node = list[index];
        try {
          final probe = await rust.pingNode(
            node: node,
            timeoutMs: timeoutMs,
            mode: mode,
          );
          pings[node.rawUri] = _pingFromProbe(probe, mode);
        } catch (_) {
          pings[node.rawUri] = null;
        }
        done++;
        // Repaint every few results so the list fills in progressively.
        if (done % 6 == 0 && epoch == _pingEpoch) notifyListeners();
      }
    }

    // Up to 24 probes in flight: a 58-node list finishes in a few rounds even
    // when several nodes are dead, instead of one timeout per dead node.
    final workers = list.length < 8
        ? list.length
        : (list.length < 24 ? 12 : 24);
    try {
      await Future.wait(List.generate(workers, (_) => worker()));
    } finally {
      if (epoch == _pingEpoch) {
        pinging = false;
        _lastPingAt = DateTime.now();
        notifyListeners();
      }
    }
  }

  /// Nodes in display order. Favourites float to the top, then the chosen
  /// sort: fastest ping first or alphabetical.
  List<rust.NodeDto> get sortedNodes {
    final list = List<rust.NodeDto>.from(nodes);
    final order = <String, int>{
      for (var i = 0; i < nodes.length; i++) nodes[i].rawUri: i,
    };
    list.sort((a, b) {
      final favA = favorites.contains(a.rawUri) ? 0 : 1;
      final favB = favorites.contains(b.rawUri) ? 0 : 1;
      if (favA != favB) return favA - favB;
      if (sortBy == 'ping') {
        final byPing = pingOf(a) - pingOf(b);
        if (byPing != 0) return byPing;
      }
      if (sortBy == 'smart') {
        final byScore = scoreOf(a) - scoreOf(b);
        if (byScore != 0) return byScore;
      }
      if (sortBy == 'name') {
        final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        if (byName != 0) return byName;
      }
      return (order[a.rawUri] ?? 0) - (order[b.rawUri] ?? 0);
    });
    return list;
  }

  int pingOf(rust.NodeDto n) => pings[n.rawUri] ?? 1 << 30;

  /// Lower is better. Latency is the base; measured throughput adjusts it, so
  /// a node with a proven fast link wins over a slightly closer slow one.
  int scoreOf(rust.NodeDto n) {
    final ping = pings[n.rawUri];
    var score = (ping == null || ping <= 0) ? 600 : ping;
    final mbps = speeds[n.rawUri];
    if (mbps != null && mbps > 0) {
      // 100 Mbit/s ≈ +24, 20 Mbit/s ≈ +120, 5 Mbit/s ≈ +480.
      score += (2400 / mbps).clamp(0, 1200).round();
    } else {
      score += 120;
    }
    return score;
  }

  void _persistSpeeds() {
    unawaited(_prefs?.setString('speed.map', jsonEncode(speeds)));
  }

  /// Keeps only the latest ~200 entries so the map cannot grow forever.
  void _persistHealth() {
    if (health.length > 200) {
      final sorted = health.entries.toList()
        ..sort((a, b) => b.value.at.compareTo(a.value.at));
      final keep = sorted.take(200).map((e) => e.key).toSet();
      health.removeWhere((key, _) => !keep.contains(key));
    }
    unawaited(_prefs?.setString(
      'node.health',
      jsonEncode({for (final e in health.entries) e.key: e.value.toJson()}),
    ));
  }

  NodeHealth? healthOf(rust.NodeDto node) => health[node.rawUri];

  void _noteHealth(rust.NodeDto node, {required bool ok, String error = ''}) {
    health[node.rawUri] = NodeHealth(ok: ok, at: DateTime.now(), error: error);
    _persistHealth();
  }

  /// Reads Android's per-app network usage (needs the Usage Access grant).
  Future<bool> usageAccess() async {
    try {
      return await _channel.invokeMethod<bool>('usageAccess') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openUsageSettings() async {
    try {
      await _channel.invokeMethod<void>('usageSettings');
    } catch (_) {}
  }

  Future<List<UsageEntry>> usageStats([int days = 1]) async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>(
        'usageStats',
        {'days': days},
      );
      if (raw == null) return const [];
      final result = <UsageEntry>[];
      for (final item in raw) {
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          result.add(UsageEntry(
            package: map['package'] as String? ?? '',
            label: map['label'] as String? ?? '',
            rx: (map['rx'] as num?)?.toInt() ?? 0,
            tx: (map['tx'] as num?)?.toInt() ?? 0,
          ));
        }
      }
      result.sort((a, b) => b.total.compareTo(a.total));
      return result;
    } catch (_) {
      return const [];
    }
  }

  /// Speed test requested from the widget: runs now when connected, otherwise
  /// waits for the next successful connection.
  Future<void> _requestSpeedTest() async {
    if (running && !busy) {
      _speedTestPending = false;
      await testSpeed();
      return;
    }
    _speedTestPending = true;
  }

  /// Downloads a fixed payload through the active tunnel and remembers the
  /// result for the selected node. Requires an established connection.
  Future<void> testSpeed() async {
    if (!running || testingSpeed) return;
    testingSpeed = true;
    lastSpeed = null;
    notifyListeners();
    try {
      final num? mbps = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
          ? await _channel.invokeMethod<num>('speedTest')
          : await rust.speedTest();
      if (mbps == null) throw StateError('speed test unavailable');
      lastSpeed = mbps.toDouble();
      final uri = selected?.rawUri;
      if (uri != null) {
        speeds[uri] = mbps.toDouble();
        _persistSpeeds();
      }
    } catch (_) {
      error = 'Не удалось измерить скорость. Проверьте соединение.';
    } finally {
      testingSpeed = false;
      notifyListeners();
    }
  }

  DateTime? _lastPingAt;

  /// Best node among those with a live ping result. Runs `pingAll` when no
  /// measurement was made yet or the last pass is older than two minutes.
  /// Falls back to the selected node when every server timed out.
  Future<rust.NodeDto?> bestNode() async {
    if (nodes.isEmpty) return null;
    if (activeAutoId != null) {
      final autoBest = await bestForAuto(activeAutoId!);
      if (autoBest != null) return autoBest;
    }
    final last = _lastPingAt;
    if (last == null ||
        DateTime.now().difference(last) > const Duration(minutes: 2)) {
      await pingAll();
    }
    rust.NodeDto? best;
    var bestScore = 1 << 30;
    for (final node in nodes) {
      final ping = pings[node.rawUri];
      if (ping == null || ping <= 0) continue;
      final score = scoreOf(node);
      if (score < bestScore) {
        bestScore = score;
        best = node;
      }
    }
    return best ?? selected ?? nodes.first;
  }

  /// "Auto-select best": measures (if needed), then connects to the winner.
  Future<void> connectBest() async {
    final best = await bestNode();
    if (best == null) return;
    if (running) await disconnect();
    await connect(best);
  }

  /// Picks the best node inside an AUTO group. Pings first when the cached
  /// results are missing or stale; nodes with no successful ping are skipped
  /// when at least one live candidate exists.
  Future<rust.NodeDto?> bestForAuto(String id) async {
    final mode = autoModeById(id);
    if (mode == null) return null;
    final list = nodesForAuto(mode.id);
    if (list.isEmpty) return null;
    final stale = _lastPingAt == null ||
        DateTime.now().difference(_lastPingAt!) > const Duration(minutes: 5);
    final missing = list.any((n) {
      final p = pings[n.rawUri];
      return p == null || p <= 0;
    });
    if (stale || missing) {
      if (!pinging) {
        await pingAll();
      } else {
        // A ping pass is already running (e.g. after refresh); wait for it
        // instead of picking a node from stale/partial results.
        for (var i = 0; i < 60 && pinging; i++) {
          await Future.delayed(const Duration(milliseconds: 100));
        }
      }
    }
    rust.NodeDto? best;
    var bestScore = 1 << 30;
    for (final n in list) {
      final p = pings[n.rawUri];
      if (p == null || p <= 0) continue;
      if (n.port <= 0) continue;
      final score = scoreOf(n);
      if (score < bestScore) {
        bestScore = score;
        best = n;
      }
    }
    if (best != null) return best;
    // No live node right now: fall back to the healthiest configured one so
    // the tunnel can still try and fail over later.
    final fallback = List<rust.NodeDto>.from(list)
      ..sort((a, b) => scoreOf(a).compareTo(scoreOf(b)));
    return fallback.first;
  }

  /// Taps an AUTO profile: remembers it, pings the group and connects to the
  /// lowest-latency node (switching immediately if already connected).
  Future<void> connectAuto(String id) async {
    if (busy) return;
    final mode = autoModeById(id);
    if (mode == null) return;
    final list = nodesForAuto(id);
    if (list.isEmpty) {
      error = 'В профиле «${mode.title}» пока нет серверов';
      notifyListeners();
      return;
    }
    activeAutoId = id;
    await _save('auto.mode', id);
    error = null;
    notifyListeners();
    final best = await bestForAuto(id);
    if (best == null) return;
    selected = best;
    await _save('sub.selected', best.rawUri);
    notifyListeners();
    if (running) await disconnect();
    await connect(best);
  }

  /// Re-selects the best node of the current AUTO profile (watchdog/failover).
  Future<rust.NodeDto?> activeAutoBest() async {
    final id = activeAutoId;
    if (id == null) return null;
    return bestForAuto(id);
  }

  /// Android Quick Settings tile: connect to the selected/best server.
  Future<void> _quickConnect() async {
    if (running || busy) return;
    final node = autoBest
        ? await bestNode()
        : (selected ?? (nodes.isEmpty ? null : nodes.first));
    if (node == null) return;
    await connect(node);
  }

  void toggleFavorite(rust.NodeDto node) {
    if (!favorites.add(node.rawUri)) favorites.remove(node.rawUri);
    _prefs?.setStringList('fav.list', favorites.toList());
    notifyListeners();
  }

  bool isFavorite(rust.NodeDto node) => favorites.contains(node.rawUri);

  static const _geoSiteUrl =
      'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-category-ru.srs';
  static const _geoIpUrl =
      'https://raw.githubusercontent.com/SagerNet/sing-geoip/rule-set/geoip-ru.srs';

  /// Downloads the binary rule-sets once a week into the app support dir.
  /// Returns empty paths when unavailable, so the preset falls back to the
  /// built-in Russian domain list instead of aborting engine startup.
  Future<(String, String)> _geoSets() async {
    try {
      final dir = Directory(
        '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}geo',
      );
      await dir.create(recursive: true);
      final site =
          File('${dir.path}${Platform.pathSeparator}geosite-category-ru.srs');
      final ip = File('${dir.path}${Platform.pathSeparator}geoip-ru.srs');
      bool fresh(File f) {
        if (!f.existsSync() || f.lengthSync() < 1024) return false;
        final age = DateTime.now().difference(f.lastModifiedSync());
        return age.inDays < 7;
      }

      Future<void> fetch(String url, File target) async {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 6);
        try {
          final request = await client.getUrl(Uri.parse(url));
          final response =
              await request.close().timeout(const Duration(seconds: 10));
          if (response.statusCode != 200) return;
          final bytes = await response.fold<List<int>>(
            <int>[],
            (all, chunk) => all..addAll(chunk),
          );
          if (bytes.length > 1024) {
            await target.writeAsBytes(bytes, flush: true);
          }
        } finally {
          client.close(force: true);
        }
      }

      await Future.wait([
        if (!fresh(site)) fetch(_geoSiteUrl, site),
        if (!fresh(ip)) fetch(_geoIpUrl, ip),
      ]);
      return (
        site.existsSync() && site.lengthSync() > 1024 ? site.path : '',
        ip.existsSync() && ip.lengthSync() > 1024 ? ip.path : '',
      );
    } catch (_) {
      return ('', '');
    }
  }

  Future<void> connect(rust.NodeDto node) async {
    _begin();
    try {
      if (defaultTargetPlatform == TargetPlatform.android &&
          perAppMode == 'include' &&
          perAppPackages.isEmpty) {
        error = 'Выберите хотя бы одно приложение для режима «Только выбранные»';
        return;
      }
      if (routing == 'ru' &&
          geoRules &&
          !(!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)) {
        final sets = await _geoSets();
        _geoGeosite = sets.$1;
        _geoGeoip = sets.$2;
      } else {
        _geoGeosite = '';
        _geoGeoip = '';
      }
      final config = await rust.buildConfig(
        node: node,
        dnsDoh: dnsDoh,
        mtu: effectiveMtu,
        tunFd: -1,
        blockAds: blockAds,
        ipv6: ipv6,
        stack: stack,
        proxyMode: proxyMode &&
            defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS,
        proxyPort: proxyPort,
        routing: routing,
        directDomains: directDomains,
        directCidrs: directCidrs,
        geoGeosite: _geoGeosite,
        geoGeoip: _geoGeoip,
        tlsFragment: tlsFragment,
        mux: mux,
      );

      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        // Android: VlessVpnService calls nativeSetTunFd() then nativeStart().
        // iOS: the PacketTunnel extension hands its utun fd to the same engine.
        await _channel.invokeMethod<void>('start', {
          'config': config,
          'name': node.name,
          'protocol': protocolTagFor(node),
          'autoModeId': activeAutoId ?? '',
          'autoModeTitle': activeAutoMode?.title ?? '',
          'ping': pings[node.rawUri] ?? -1,
          'mtu': effectiveMtu,
          'host': node.address,
          'port': node.port,
          'perAppMode': perAppMode,
          'perAppPackages': perAppPackages,
          'killSwitch': killSwitch,
        });
      } else {
        await rust.startVpn(configJson: config);
        if (killSwitch && !proxyMode) {
          await rust.enableKillSwitch();
        }
        await rust.startHealthCheck(node: node, intervalSecs: 30, failures: 3);
      }
      selected = node;
      running = true;
      connectedAt = DateTime.now();
      _noteHealth(node, ok: true);
      _startStats();
      _startWatchdog();
      if (_speedTestPending) {
        _speedTestPending = false;
        unawaited(testSpeed());
      }
    } catch (e) {
      error = e.toString();
      running = false;
      _noteHealth(node, ok: false, error: error ?? '');
    } finally {
      _end();
    }
  }

  Future<void> disconnect() async {
    _begin();
    try {
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        await _channel.invokeMethod<void>('stop');
      } else {
        await rust.stopVpn();
        if (killSwitch && !proxyMode) {
          await rust.disableKillSwitch();
        }
      }
      _health?.cancel();
      _stopStats();
      running = false;
      connectedAt = null;
    } catch (e) {
      error = e.toString();
    } finally {
      _end();
    }
  }

  void _startStats() {
    _stopStats(notify: false);
    upBps = downBps = upTotal = downTotal = 0;
    externalIp = '';
    final ios = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    _stats = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!running) return;
      try {
        if (ios) {
          final t = await _channel
              .invokeMapMethod<String, dynamic>('traffic');
          if (t == null) return;
          upBps = (t['upBps'] as num?)?.toInt() ?? 0;
          downBps = (t['downBps'] as num?)?.toInt() ?? 0;
          upTotal = (t['upTotal'] as num?)?.toInt() ?? 0;
          downTotal = (t['downTotal'] as num?)?.toInt() ?? 0;
        } else {
          final t = await rust.traffic();
          upBps = t.upBps.toInt();
          downBps = t.downBps.toInt();
          upTotal = t.upTotal.toInt();
          downTotal = t.downTotal.toInt();
        }
        notifyListeners();
      } catch (_) {
        // Engine is still starting or already gone.
      }
    });
    unawaited(_refreshExternalIp());
    _ipTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (running) unawaited(_refreshExternalIp());
    });
  }

  Future<void> _refreshExternalIp() async {
    try {
      final ip = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
          ? (await _channel.invokeMethod<String>('externalIp') ?? '')
          : await rust.externalIp();
      if (!running || ip.isEmpty) return;
      externalIp = ip;
      notifyListeners();
    } catch (_) {
      // Keep the last known IP.
    }
  }

  void _stopStats({bool notify = true}) {
    _stats?.cancel();
    _stats = null;
    _ipTimer?.cancel();
    _ipTimer = null;
    upBps = downBps = upTotal = downTotal = 0;
    externalIp = '';
    if (notify) notifyListeners();
  }

  /// Probes the tunnel from Dart. Android needs it to re-establish its TUN fd;
  /// every platform uses it to fail over to the next fastest server. The
  /// desktop Rust watchdog keeps restarting the same node, so Dart only probes
  /// there when failover is enabled.
  void _startWatchdog() {
    _health?.cancel();
    _healthFails = 0;
    final android = defaultTargetPlatform == TargetPlatform.android;
    final ios = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    if (!android && !ios && !failover) return;
    final every = (android || ios) ? 20 : 30;
    _health = Timer.periodic(Duration(seconds: every), (_) async {
      if (!running || busy) return;
      final ok = ios
          ? (await _channel.invokeMethod<bool>('probe') ?? false)
          : await rust.probeTunnel();
      if (ok) {
        _healthFails = 0;
        return;
      }
      _healthFails++;
      if (_healthFails < 3) return;
      _healthFails = 0;
      final current = selected;
      if (current != null) {
        _noteHealth(current, ok: false, error: 'Проверка туннеля не прошла');
      }
      if (failover) {
        await _failover();
        return;
      }
      try {
        await _channel.invokeMethod<void>('restart');
      } catch (e) {
        error = 'Перезапуск туннеля не удался: $e';
        notifyListeners();
      }
    });
  }

  /// Switches to the lowest-ping node other than the current one. Falls back
  /// to the Android service restart when no alternative exists.
  Future<void> _failover() async {
    if (_failoverActive || busy || !running) return;
    final current = selected?.rawUri;
    var candidates = nodes
        .where((n) =>
            n.rawUri != current &&
            (activeAutoId == null ||
                autoGroupOfName(n.name) == activeAutoId))
        .toList();
    // A single-node AUTO group: fall back to any other configured server.
    if (candidates.isEmpty) {
      candidates =
          nodes.where((n) => n.rawUri != current).toList();
    }
    candidates.sort((a, b) => scoreOf(a).compareTo(scoreOf(b)));
    if (candidates.isEmpty) {
      if (defaultTargetPlatform == TargetPlatform.android) {
        try {
          await _channel.invokeMethod<void>('restart');
        } catch (_) {}
      }
      return;
    }
    _failoverActive = true;
    try {
      final next = candidates.first;
      await disconnect();
      await connect(next);
    } finally {
      _failoverActive = false;
    }
  }

  Future<void> openTelegramProxy() async {
    await rust.openTelegramProxy(port: proxyPort);
  }

  Future<String> engineLog([int lines = 40]) async {
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        return await readLogs(lines);
      }
      return await rust.engineLog(lines: lines);
    } catch (e) {
      return 'log unavailable: $e';
    }
  }

  /// Reads the shared App Group log (main app + PacketTunnel + engine output).
  Future<String> readLogs([int lines = 400]) async {
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        final text = await _channel
            .invokeMethod<String>('readLogs', {'lines': lines});
        return text ?? '';
      }
      return await rust.engineLog(lines: lines);
    } catch (e) {
      return 'log unavailable: $e';
    }
  }

  /// Copies the shared log and opens the iOS Share Sheet. Returns the exported
  /// file path, or null when the platform does not support it.
  Future<String?> exportLogs() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return null;
    try {
      return await _channel.invokeMethod<String>('exportLogFile');
    } catch (e) {
      error = 'Не удалось экспортировать лог: $e';
      notifyListeners();
      return null;
    }
  }

  Future<void> clearLogs() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    try {
      await _channel.invokeMethod<void>('clearLogs');
    } catch (_) {}
  }

  bool _switching = false;

  /// Selecting a server while connected applies it immediately: the tunnel
  /// restarts on the new node instead of silently keeping the old one.
  void select(rust.NodeDto node) {
    final changed = selected?.rawUri != node.rawUri;
    selected = node;
    if (activeAutoId != null) {
      activeAutoId = null;
      _prefs?.remove('auto.mode');
    }
    _save('sub.selected', node.rawUri);
    notifyListeners();
    if (changed && running && !busy && !_switching) {
      unawaited(_switchTo(node));
    }
  }

  Future<void> _switchTo(rust.NodeDto node) async {
    if (_switching) return;
    _switching = true;
    try {
      await disconnect();
      final target = selected ?? node;
      await connect(target);
    } finally {
      _switching = false;
    }
  }

  Future<void> _save(String key, Object value) async {
    final p = _prefs;
    if (p == null) return;
    if (value is String) await p.setString(key, value);
    if (value is int) await p.setInt(key, value);
    if (value is bool) await p.setBool(key, value);
  }

  void setDns(String value) {
    dnsDoh = value;
    _save('dns.doh', value);
    notifyListeners();
  }

  void setMtu(int value) {
    // 0 means "pick automatically for this platform and link".
    mtu = value == 0 ? 0 : value.clamp(1280, 1500);
    _save('tun.mtu', mtu);
    notifyListeners();
  }

  /// 0 = auto. Mobile links lose packets on a full 1500-byte payload, so the
  /// automatic value stays comfortably below the usual 1420-1430 path MTU.
  bool get mtuAuto => mtu == 0;

  int get effectiveMtu {
    if (mtu > 0) return mtu;
    return defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS
        ? 1420
        : 1500;
  }

  void setBlockAds(bool value) {
    blockAds = value;
    _save('adblock', value);
    notifyListeners();
  }

  void setKillSwitch(bool value) {
    killSwitch = value;
    _save('killswitch', value);
    notifyListeners();
  }

  void setIpv6(bool value) {
    ipv6 = value;
    _save('ipv6', value);
    notifyListeners();
  }

  void setStack(String value) {
    stack = value;
    _save('tun.stack', value);
    notifyListeners();
  }

  void setProxyMode(bool value) {
    proxyMode = value;
    _save('mode.proxy', value);
    notifyListeners();
  }

  void setProxyPort(int value) {
    proxyPort = value.clamp(1024, 65535);
    _save('proxy.port', proxyPort);
    notifyListeners();
  }

  void setAutoUpdateMinutes(int value) {
    autoUpdateMinutes = value;
    _save('sub.every', value);
    startAutoUpdate();
    notifyListeners();
  }

  void setFlagStyle(String value) {
    flagStyle = value;
    _save('ui.flags', value);
    notifyListeners();
  }

  void setRouting(String value) {
    routing = value;
    _save('routing.mode', value);
    notifyListeners();
  }

  void setSortBy(String value) {
    sortBy = value;
    _save('list.sort', value);
    notifyListeners();
  }

  /// Ping depth: `tcp`, `tls` (default) or `http`.
  String pingMode = 'tls';

  /// True while a batch ping pass is in flight (drives the list spinner).
  bool pinging = false;

  /// Bumped on every [pingAll] run so a new pass (or a mode change) cancels
  /// the workers of the previous one instead of mixing their results.
  int _pingEpoch = 0;

  void setPingMode(String value) {
    pingMode = const {'tcp', 'tls', 'http'}.contains(value) ? value : 'tls';
    _save('ping.mode', pingMode);
    notifyListeners();
    // Re-measure right away so the list reflects the new probe type.
    pingAll();
  }

  int _pingFromProbe(rust.PingDto probe, String mode) {
    final ms = switch (mode) {
      'tcp' => probe.tcpMs,
      'http' => probe.httpMs ?? probe.tlsMs ?? probe.tcpMs,
      _ => probe.tlsMs ?? probe.tcpMs,
    };
    return ms?.toInt() ?? 0;
  }

  void setGeoRules(bool value) {
    geoRules = value;
    _save('routing.geo', value);
    notifyListeners();
  }

  void setFailover(bool value) {
    failover = value;
    _save('conn.failover', value);
    notifyListeners();
  }

  /// Accepts comma/space/newline separated entries, trims and de-duplicates.
  Future<void> setDirectLists({String? domains, String? cidrs}) async {
    List<String> parse(String? text) {
      if (text == null) return const [];
      final parts = text
          .split(RegExp(r'[\s,;]+'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty);
      return parts.toSet().toList();
    }

    if (domains != null) directDomains = parse(domains);
    if (cidrs != null) directCidrs = parse(cidrs);
    final p = _prefs;
    if (p != null) {
      await p.setString('routing.domains', jsonEncode(directDomains));
      await p.setString('routing.cidrs', jsonEncode(directCidrs));
    }
    notifyListeners();
  }

  void setAutoConnect(bool value) {
    autoConnect = value;
    _save('conn.auto', value);
    notifyListeners();
  }

  void setAutoBest(bool value) {
    autoBest = value;
    _save('conn.best', value);
    notifyListeners();
  }

  void setPerAppMode(String value) {
    perAppMode = value;
    _save('perapp.mode', value);
    notifyListeners();
  }

  Future<void> setPerAppPackages(List<String> packages) async {
    perAppPackages = packages.toSet().toList()..sort();
    await _prefs?.setStringList('perapp.list', perAppPackages);
    notifyListeners();
  }

  /// Android only: installed launchable apps for the per-app picker.
  Future<List<Map<String, String>>> installedApps() async {
    try {
      final raw = await _channel.invokeListMethod<dynamic>('apps.list');
      return (raw ?? const [])
          .whereType<Map>()
          .map((e) => {
                'label': '${e['label'] ?? ''}',
                'package': '${e['package'] ?? ''}',
              })
          .where((e) => e['package']!.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Android only: opens the system screen where Always-on VPN is enabled.
  Future<void> openVpnSettings() async {
    try {
      await _channel.invokeMethod<void>('openVpnSettings');
    } catch (_) {
      // Not Android.
    }
  }

  /// Full client state as a portable JSON map (no secrets besides subscription
  /// URLs and server links the user already owns).
  Map<String, dynamic> exportBackup() => {
        'app': 'vision-client',
        'version': 1,
        'subscriptions': subscriptions.map((s) => s.toJson()).toList(),
        'activeSub': activeSub,
        'subscriptionUrl': subscriptionUrl,
        'favorites': favorites.toList(),
        'dnsDoh': dnsDoh,
        'mtu': mtu,
        'blockAds': blockAds,
        'killSwitch': killSwitch,
        'ipv6': ipv6,
        'stack': stack,
        'proxyMode': proxyMode,
        'proxyPort': proxyPort,
        'autoUpdateMinutes': autoUpdateMinutes,
        'lastUpdated': lastUpdated?.toIso8601String(),
        'flagStyle': flagStyle,
        'routing': routing,
        'directDomains': directDomains,
        'directCidrs': directCidrs,
        'geoRules': geoRules,
        'failover': failover,
        'speeds': speeds,
        'health': {for (final e in health.entries) e.key: e.value.toJson()},
        'sortBy': sortBy,
        'pingMode': pingMode,
        'autoConnect': autoConnect,
        'autoBest': autoBest,
        'perAppMode': perAppMode,
        'perAppPackages': perAppPackages,
      };

  /// Restores a map produced by [exportBackup]. Invalid entries are ignored;
  /// throws [FormatException] only when the payload is not a backup at all.
  Future<void> importBackup(Map<String, dynamic> data) async {
    if (data['app'] != 'vision-client') {
      throw const FormatException('Это не резервная копия Vision client');
    }
    String str(String key, String fallback) {
      final value = data[key];
      return value is String && value.isNotEmpty ? value : fallback;
    }

    bool boolean(String key, bool fallback) {
      final value = data[key];
      return value is bool ? value : fallback;
    }

    int integer(String key, int fallback, int min, int max) {
      final value = data[key];
      if (value is num) return value.toInt().clamp(min, max);
      return fallback;
    }

    final rawUpdated = data['lastUpdated'];
    if (rawUpdated is String) {
      lastUpdated = DateTime.tryParse(rawUpdated);
    }

    final rawSubs = data['subscriptions'];
    if (rawSubs is List) {
      final parsed = rawSubs
          .whereType<Map>()
          .map((e) => SubEntry.fromJson(Map<String, dynamic>.from(e)))
          .where((s) => s.url.isNotEmpty)
          .toList();
      if (parsed.isNotEmpty) {
        subscriptions
          ..clear()
          ..addAll(parsed);
        activeSub = integer('activeSub', 0, 0, parsed.length - 1);
      }
    }
    final rawFav = data['favorites'];
    if (rawFav is List) {
      favorites
        ..clear()
        ..addAll(rawFav.whereType<String>().where((e) => e.isNotEmpty));
    }
    subscriptionUrl = str('subscriptionUrl', subscriptionUrl);
    if (activeSub >= 0 && activeSub < subscriptions.length) {
      subscriptionUrl = subscriptions[activeSub].url;
    }
    dnsDoh = str('dnsDoh', dnsDoh);
    mtu = integer('mtu', mtu, 1280, 1500);
    blockAds = boolean('blockAds', blockAds);
    killSwitch = boolean('killSwitch', killSwitch);
    ipv6 = boolean('ipv6', ipv6);
    stack = str('stack', stack);
    proxyMode = boolean('proxyMode', proxyMode);
    proxyPort = integer('proxyPort', proxyPort, 1024, 65535);
    autoUpdateMinutes =
        integer('autoUpdateMinutes', autoUpdateMinutes, 5, 1440);
    flagStyle = str('flagStyle', flagStyle);
    routing = str('routing', routing);
    final rawDomains = data['directDomains'];
    if (rawDomains is List) {
      directDomains = rawDomains.whereType<String>().toList();
    }
    final rawCidrs = data['directCidrs'];
    if (rawCidrs is List) {
      directCidrs = rawCidrs.whereType<String>().toList();
    }
    geoRules = boolean('geoRules', geoRules);
    failover = boolean('failover', failover);
    final rawSpeeds = data['speeds'];
    if (rawSpeeds is Map) {
      speeds.clear();
      rawSpeeds.forEach((key, value) {
        if (key is String && value is num && value > 0) {
          speeds[key] = value.toDouble();
        }
      });
    }
    final rawHealth = data['health'];
    if (rawHealth is Map) {
      health.clear();
      rawHealth.forEach((key, value) {
        final entry = NodeHealth.fromJson(value);
        if (key is String && entry != null) health[key] = entry;
      });
    }
    sortBy = str('sortBy', sortBy);
    pingMode = str('pingMode', pingMode);
    autoConnect = boolean('autoConnect', autoConnect);
    autoBest = boolean('autoBest', autoBest);
    perAppMode = str('perAppMode', perAppMode);
    final rawApps = data['perAppPackages'];
    if (rawApps is List) {
      perAppPackages = rawApps.whereType<String>().toSet().toList()..sort();
    }

    final p = _prefs;
    if (p != null) {
      await p.setString('sub.url', subscriptionUrl);
      await p.setStringList('fav.list', favorites.toList());
      await p.setString('dns.doh', dnsDoh);
      await p.setInt('tun.mtu', mtu);
      await p.setBool('adblock', blockAds);
      await p.setBool('killswitch', killSwitch);
      await p.setBool('ipv6', ipv6);
      await p.setString('tun.stack', stack);
      await p.setBool('mode.proxy', proxyMode);
      await p.setInt('proxy.port', proxyPort);
      await p.setInt('sub.every', autoUpdateMinutes);
      if (lastUpdated != null) {
        await p.setInt('sub.updated', lastUpdated!.millisecondsSinceEpoch);
      }
      await p.setBool('sub.launch', updateOnLaunch);
      await p.setString('ui.flags', flagStyle);
      await p.setString('routing.mode', routing);
      await p.setString('routing.domains', jsonEncode(directDomains));
      await p.setString('routing.cidrs', jsonEncode(directCidrs));
      await p.setBool('routing.geo', geoRules);
      await p.setBool('conn.failover', failover);
      await p.setString('speed.map', jsonEncode(speeds));
      await p.setString('list.sort', sortBy);
      await p.setString('ping.mode', pingMode);
      await p.setBool('conn.auto', autoConnect);
      await p.setBool('conn.best', autoBest);
      await p.setString('perapp.mode', perAppMode);
      await p.setStringList('perapp.list', perAppPackages);
    }
    await _persistSubs();
    startAutoUpdate();
    notifyListeners();
    if (subscriptionUrl.isNotEmpty && updateOnLaunch) {
      unawaited(refreshIfOnline());
    }
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  void _begin() {
    busy = true;
    error = null;
    notifyListeners();
  }

  void _end() {
    busy = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _autoUpdate?.cancel();
    _health?.cancel();
    _stats?.cancel();
    _ipTimer?.cancel();
    super.dispose();
  }
}
