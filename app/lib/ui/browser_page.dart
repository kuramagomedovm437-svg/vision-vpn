import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/vpn_controller.dart';
import '../theme/app_theme.dart';

/// In-app browser (Android WebView / iOS WKWebView) with bundled filter lists
/// (hosts + URL parts + cosmetic CSS). The platform view is defined in
/// `BrowserView.kt` on Android and `BrowserView.swift` on iOS; this page only
/// renders controls and keeps the address bar in sync with the native state.
class BrowserPage extends StatefulWidget {
  const BrowserPage({super.key, this.active = false});

  /// True while this tab is selected in the root shell (system back navigates
  /// WebView history instead of leaving the app).
  final bool active;

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  static const _startUrl = 'https://www.google.com/';
  static const _quickLinks = <(String, String)>[
    ('Google', 'https://www.google.com/'),
    ('YouTube', 'https://m.youtube.com'),
    ('X', 'https://x.com'),
    ('Rutracker', 'https://rutracker.org/forum/index.php'),
  ];

  final _address = TextEditingController(text: _startUrl);
  final _addressFocus = FocusNode();

  late final bool _mobile = Platform.isAndroid || Platform.isIOS;
  MethodChannel? _channel;

  String _url = _startUrl;
  String _title = '';
  double _progress = 0;
  bool _loading = false;
  bool _canGoBack = false;
  bool _canGoForward = false;
  String? _error;
  bool _vpnRunning = false;
  static const _proxyPort = 2081;

  @override
  void initState() {
    super.initState();
    _addressFocus.addListener(() {
      if (!_addressFocus.hasFocus) _syncAddress();
    });
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    _address.dispose();
    _addressFocus.dispose();
    super.dispose();
  }

  void _syncAddress() {
    if (_address.text != _url) {
      _address.value = TextEditingValue(
        text: _url,
        selection: TextSelection.collapsed(offset: _url.length),
      );
    }
  }

  void _onViewCreated(int id) {
    final channel = MethodChannel('dev.example.vpn/browser_$id');
    channel.setMethodCallHandler(_handleCall);
    setState(() {
      _channel = channel;
    });
    _pushProxy();
  }

  /// The app UID is excluded from the VPN so the engine does not loop, so
  /// WebView traffic would bypass the tunnel. When the VPN runs, point WebView
  /// at sing-box's loopback mixed inbound: requests enter the tunnel from the
  /// engine and can reach blocked sites; with the VPN off the override is
  /// cleared and browsing goes directly.
  void _syncProxy(bool running) {
    if (_vpnRunning == running) return;
    _vpnRunning = running;
    WidgetsBinding.instance.addPostFrameCallback((_) => _pushProxy());
  }

  Future<void> _pushProxy() async {
    final channel = _channel;
    // Android: the app is excluded from VpnService and needs the loopback
    // mixed inbound. iOS: the app itself is routed through the system tunnel.
    if (channel == null || !Platform.isAndroid) return;
    try {
      if (_vpnRunning) {
        await channel.invokeMethod('setProxy', <String, Object?>{
          'host': '127.0.0.1',
          'port': _proxyPort,
        });
      } else {
        await channel.invokeMethod('setProxy', null);
      }
    } on PlatformException {
      // Address bar still works; proxy is a traffic-path optimisation.
    } on MissingPluginException {
      // Platform view not attached yet (or non-Android).
    }
  }

  Future<dynamic> _handleCall(MethodCall call) async {
    if (!mounted) return null;
    final args = call.arguments;
    switch (call.method) {
      case 'state':
        if (args is Map) {
          final url = args['url'] as String? ?? _url;
          final title = args['title'] as String? ?? '';
          final p = (args['progress'] as num?)?.toDouble();
          setState(() {
            _url = url;
            _title = title;
            _canGoBack = args['canGoBack'] == true;
            _canGoForward = args['canGoForward'] == true;
            if (p != null) {
              _progress = p.clamp(0.0, 1.0);
              _loading = p < 1;
            }
          });
          if (!_addressFocus.hasFocus) _syncAddress();
        }
      case 'progress':
        final v = args is Map ? args['value'] : args;
        if (v is num) {
          final p = v.toDouble();
          setState(() {
            _progress = p.clamp(0.0, 1.0);
            if (p >= 1) _loading = false;
          });
        }
      case 'title':
        if (args is String) setState(() => _title = args);
      case 'error':
        if (args is String) setState(() => _error = args);
    }
    return null;
  }

  String _normalizeInput(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return _url;
    if (text.startsWith('http://') || text.startsWith('https://')) {
      return text;
    }
    final looksLikeHost = !text.contains(' ') &&
        (text.contains('.') || text == 'localhost' || text.contains(':'));
    if (looksLikeHost) return 'https://$text';
    return 'https://www.google.com/search?q=${Uri.encodeComponent(text)}';
  }

  Future<void> _load(String raw) async {
    final url = _normalizeInput(raw);
    if (url == _url && _error == null) {
      await _invoke('reload');
      return;
    }
    _addressFocus.unfocus();
    setState(() {
      _url = url;
      _error = null;
      _loading = true;
      _progress = 0;
    });
    _syncAddress();
    await _invoke('load', {'url': url});
  }

  Future<void> _invoke(String method, [Object? args]) async {
    final channel = _channel;
    if (channel == null) return;
    try {
      await channel.invokeMethod(method, args);
    } on PlatformException {
      // Native side reports failures through the state/error callbacks.
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    _syncProxy(context.watch<VpnController>().running);

    return PopScope(
      canPop: !(widget.active && _canGoBack),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.active && _canGoBack) {
          _invoke('back');
        }
      },
      child: Material(
        color: colors.background,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildHeader(colors),
              SizedBox(
                height: 2,
                child: _loading
                    ? LinearProgressIndicator(
                        value: _progress <= 0 ? null : _progress,
                        minHeight: 2,
                        color: colors.accent,
                        backgroundColor: colors.border,
                      )
                    : null,
              ),
              Expanded(child: _buildContent(colors)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(VisionColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _title.isEmpty ? 'Браузер' : _title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: colors.accent.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.shield_rounded,
                        size: 13, color: colors.accent),
                    const SizedBox(width: 4),
                    Text(
                      'Фильтры',
                      style: TextStyle(
                        color: colors.accent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            height: 46,
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                _NavButton(
                  icon: Icons.arrow_back_ios_new_rounded,
                  tooltip: 'Назад',
                  enabled: _canGoBack,
                  onTap: () => _invoke('back'),
                ),
                _NavButton(
                  icon: Icons.arrow_forward_ios_rounded,
                  tooltip: 'Вперёд',
                  enabled: _canGoForward,
                  onTap: () => _invoke('forward'),
                ),
                Expanded(
                  child: TextField(
                    controller: _address,
                    focusNode: _addressFocus,
                    textInputAction: TextInputAction.go,
                    onTap: () {
                      // Like mobile browser address bars: a tap selects the whole
                      // URL so typing a new address replaces it.
                      _address.selection = TextSelection(
                        baseOffset: 0,
                        extentOffset: _address.text.length,
                      );
                    },
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    style: TextStyle(color: colors.text, fontSize: 13.5),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: 'Адрес или поиск',
                      hintStyle: TextStyle(color: colors.muted, fontSize: 13.5),
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onSubmitted: _load,
                  ),
                ),
                if (_loading)
                  _NavButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Остановить',
                    enabled: true,
                    onTap: () => _invoke('stop'),
                  )
                else
                  _NavButton(
                    icon: Icons.refresh_rounded,
                    tooltip: 'Обновить',
                    enabled: true,
                    onTap: () => _invoke('reload'),
                  ),
                _NavButton(
                  icon: Icons.arrow_forward_rounded,
                  tooltip: 'Перейти',
                  enabled: true,
                  onTap: () => _load(_address.text),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 30,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _quickLinks.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final (label, url) = _quickLinks[index];
                final selected = _url == url;
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => _load(url),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? colors.accent.withValues(alpha: 0.16)
                            : colors.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: selected
                              ? colors.accent.withValues(alpha: 0.45)
                              : colors.border,
                        ),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          color: selected ? colors.accent : colors.muted,
                          fontSize: 11.5,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(VisionColors colors) {
    if (!_mobile) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Встроенный браузер с блокировкой рекламы доступен на Android и iOS.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.muted, fontSize: 13),
          ),
        ),
      );
    }
    final view = AndroidView(
      viewType: 'dev.example.vpn/browser',
      creationParams: <String, Object?>{'startUrl': _url},
      creationParamsCodec: const StandardMessageCodec(),
      onPlatformViewCreated: _onViewCreated,
      layoutDirection: TextDirection.ltr,
    );
    final iosView = UiKitView(
      viewType: 'dev.example.vpn/browser',
      creationParams: <String, Object?>{'startUrl': _url},
      creationParamsCodec: const StandardMessageCodec(),
      onPlatformViewCreated: _onViewCreated,
      layoutDirection: TextDirection.ltr,
    );
    return Stack(
      children: [
        Positioned.fill(
          child: Platform.isIOS ? iosView : view,
        ),
        if (_error != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.danger.withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline_rounded,
                      size: 16, color: colors.danger),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.text, fontSize: 11.5),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.close_rounded,
                        size: 16, color: colors.muted),
                    onPressed: () => setState(() => _error = null),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      iconSize: 18,
      icon: Icon(icon, color: enabled ? colors.text : colors.muted),
      onPressed: enabled ? onTap : null,
    );
  }
}
