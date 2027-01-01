# Vision client (Rust control plane + Flutter UI)

Cross-platform VLESS client: Windows `.exe` and Android `.apk`.
Protocols/transports: VLESS over REALITY, TLS, Vision (`xtls-rprx-vision`),
TCP, WS, gRPC. TUN data plane on both platforms, DNS-leak protection, kill
switch, split tunneling.

## Architecture

```
Flutter (Dart)  ──flutter_rust_bridge──►  vpn-ffi (Rust cdylib)
                                              │
                         vpn-core: vless parse, subscription fetch,
                         TLS ping, engine config, kill switch
                                              │ libloading (runtime)
                                              ▼
                                   libvpnengine.so / vpnengine.dll
                                   (Go shim over sing-box 1.14.9)
                                              │
                                   TUN fd / wintun adapter
```

Rust owns the control plane only; packet payload never enters Rust or Dart.
The engine is loaded at runtime, so the Rust cdylib has **no link-time
dependency on the Go toolchain** and the MSVC/Go object format mismatch is
avoided.

### Engine choice and license

sing-box (GPL-3.0) gives reference-grade REALITY/Vision/WS/gRPC, native TUN,
DoH/DoT and GeoIP/GeoSite routing, with a memory-safe Go data plane. Pure Rust
(`shoes`, `clash-rs`) has no production-grade REALITY+Vision stack and would
cost months. **If this client must be closed source, sing-box's GPL-3.0 is a
blocker**: switch the shim to xray-core (MPL-2.0) and keep the same C ABI and
config generator.

## Layout

```
crates/vpn-core     parser, subscriptions, ping, config builder, netfw
crates/vpn-ffi      Flutter-facing API + Android JNI + FRB generated glue
engine/shim         Go C ABI over sing-box
app                 Flutter UI, Android VpnService, Kotlin JNI caller
scripts             build_windows.ps1 / build_android.ps1
```

## Status

Working and unit-tested (`cargo test -p vpn-core`, 27 tests):

- `vless://` parser: UUID validation, REALITY (`pbk`/`sid`/`spx`/`fp`), TLS,
  Vision flow, WS (path/host), gRPC (`serviceName`), HTTP/QUIC, ALPN, names.
- Subscription fetch over rustls (no OpenSSL), base64 (standard/url-safe,
  padded/unpadded) and plain-text bodies, per-line error accounting.
- TCP + TLS-handshake latency probe with SNI/ALPN, hard timeouts.
- sing-box config builder: REALITY/TLS outbound, transports, DoH DNS pinned to
  the proxy detour, ad blocking, direct CIDR/domain rules, Android fd mode.
- FFI API: `initApp`, `setTunFd`, `startVpn`, `stopVpn`, `isRunning`,
  `fetchSub`, `parseSub`, `pingNode`, `buildConfig`, `startHealthCheck`,
  `probeTunnel`, `restartVpn`, `engineLog`, `traffic`, `externalIp`,
  `speedTest`, `enableKillSwitch`, `disableKillSwitch`, `protectSecret`, `unprotectSecret`;
  Android JNI entry points.
- End-to-end health probe: a loopback SOCKS inbound (`127.0.0.1:2081`) plus an
  HTTPS request to `generate_204` verifies DNS, proxy and TLS through the
  tunnel itself. Desktop restarts the engine with exponential backoff and
  alternates the DoH endpoint; Android asks the VpnService to re-establish the
  TUN fd (Dart watchdog every 20 s).
- Android default-network callback: `setUnderlyingNetworks` follows Wi-Fi/cellular
  handovers and triggers a debounced engine restart.
- DNS: DoH plus an IP-literal DoH bootstrap (`https://1.1.1.1/dns-query`, detour
  `direct`) for the DoH hostname, so the first lookup cannot deadlock. When the
  VLESS server itself is a hostname, the main DoH transport goes `direct` too,
  otherwise resolving the server address recurses through the proxy
  (`DNS query loopback in transport[doh]`).
- Proxy mode (desktop): no TUN, a `mixed` inbound on `127.0.0.1:1080` (SOCKS5 +
  HTTP) with the same VLESS outbound. The status card shows the address and a
  "Настроить Telegram" button that opens `tg://socks?server=127.0.0.1&port=…`.
- Live connection stats: sing-box Clash API on `127.0.0.1:9099` (secret) provides
  cumulative up/down totals; the Rust `stats` module derives B/s between 1 s
  polls. The exit IP is fetched through the tunnel's own SOCKS inbound
  (`1.1.1.1/cdn-cgi/trace`), so proxy mode shows the real exit address too.
- Routing presets: `global` (everything via VPN), `lan` (bypass private
  networks), `ru` (bypass popular Russian domain suffixes + LAN) and `custom`
  (user domain/CIDR lists), all editable in Settings and applied on reconnect.
- Server list: favourites (starred first, persisted), search by name/address,
  sorting by list order / ping / name, and an "Авто" button that pings when
  needed and connects to the fastest node.
- Multiple subscriptions: saved list in SharedPreferences with an active index,
  add from URL or clipboard, switch/delete in the subscription sheet. Android
  accepts `vpnclient://add?url=<encoded-subscription-url>` deep links
  (`MainActivity` intent filter + MethodChannel); cold-start links are kept
  natively until Dart asks for them.
- Default MTU 1500 (Android clamps to 1280–1500).
- Windows kill switch via firewall rules, wired into connect/disconnect and the
  settings switch (elevation required).
- UI: three-tab shell (Home / Servers / Settings) built on a custom theme layer
  (`app/lib/theme/`). Home has the animated power orb, live stats card, provider
  card and quick server list; Servers has search, favourites filter, sorting
  (order / ping / name / quality) and "Лучший сервер"; Settings opens dedicated
  pages for Connection, Tunnel, Routing, Subscriptions and Appearance. Desktop
  shows a side rail instead of the bottom bar.
- Appearance: seven themes (Авто / Зелёная / Фиолетовая / Стекло / Янтарь /
  Светлая / Тёмная) persisted in SharedPreferences and applied instantly;
  preview card mirrors the home screen. «Стекло» is a Liquid Glass palette:
  aurora backdrop, BackdropFilter panels, specular sheen and translucent
  navigation bars. «Янтарь» is an original warm palette (roasted brown,
  amber, terracotta) with a soft ambient light backdrop and no shared visual
  language with other clients.
- Auto-connect on launch (Android) and auto-best: the power button awaits the
  parallel ping test (live results only; stale measurements older than 2 min
  are redone) and connects to the fastest reachable node, so the first
  connection never lands on an untested or unreachable server. A speed test
  (`speed_test` through the tunnel's SOCKS inbound) stores measured Mbit/s per
  server; score combines ping, availability and measured throughput.
- Android per-app VPN: `off` («Все приложения») / `include` («Только
  выбранные») / `exclude` («Кроме выбранных») with an installed-app picker
  (`apps.list`, `openVpnSettings` channel methods). The set of allowed and
  disallowed packages is applied by `VlessVpnService` on every start (the
  include/exclude mode and packages are passed as intent extras, also stored in
  `tile_state` prefs for tile/widget restarts). In include mode only the
  selected apps are added to the allowed list (Android rejects mixing allowed
  and disallowed lists; our own package is not allowed there automatically);
  in exclude/off modes the app itself is always disallowed so the engine can
  reach the VLESS server. An empty include list is rejected both in Dart and in
  `establishTun` with a clear message instead of building a VPN for all apps.
- DPAPI secret sealing (`secret.rs`, round-trip tested) for subscription URLs
  and UUIDs; persistence layer still lives in Dart memory.
- QR scanning (Android/iOS) via `mobile_scanner`; clipboard and `vpnclient://`
  deep links remain available everywhere.
- Failover: the watchdog probes the tunnel and, when enabled, reconnects to the
  next best-scoring node; Android still falls back to a service restart.
- Backup: JSON export/import of subscriptions, favorites, routing, tunnel and
  appearance settings to the clipboard.
- Android Quick Settings tile (`VpnTileService`) to start/stop the VPN without
  opening the app; long-pressing the tile opens the Vision app itself (the
  activity handles `android.service.quicksettings.action.QS_TILE_PREFERENCES`).
  Home-screen widget (`VisionWidgetProvider`) provides the same one-tap toggle.
- Android per-app traffic report (`usageAccess` / `usageStats` channel methods,
  `NetworkStatsManager` for Wi-Fi + mobile over 1/7/30 days).
- Optional GeoIP/GeoSite rule-sets: `.srs` files are downloaded to app support
  and referenced as local sing-box `rule_set`s; built-in RU domain suffixes are
  the offline fallback.
- Mini-games in Settings (`lib/ui/games/`): Snake (swipe, arrows, on-screen pad,
  starts on the first input, persisted best score) and 2048 (swipe, arrows/WASD,
  undo, persisted best). Both use a non-scrollable `PageBody` and delta-based
  drag detection so swipes reach the board instead of the page scroll view.
- Latency probes have three depths (`ping::Mode`, `ping_node(node, timeout, mode)`
  and the «Проверка пинга» setting): `tcp` (connect only), `tls` (TCP + TLS
  handshake, default) and `http` (TLS + HEAD request, first-byte latency).
- Throughput work: `tcp_fast_open` on the VLESS outbound, TUN `gso` on the
  Android fd path, `setMetered(false)` on the VpnService, shorter GeoIP
  download timeouts, and six parallel ping workers instead of sequential pings.
- Ad blocking: a ~150-entry built-in ad/tracker suffix list (Google, Meta,
  Yandex, Taboola, AppLovin, exchanges, analytics) rejected via a route
  `domain_suffix` rule; matching uses sniffed SNI/Host in TUN mode and the
  requested domain in proxy mode. Unit tests cover presence, toggle-off and
  uniqueness; runtime verified with the engine (ad host blocked, example.com
  still served).
- Engine upgraded to sing-box 1.14.9: route actions (`sniff`, `reject`,
  `hijack-dns`), legacy `block`/`dns` outbounds removed, DNS servers in the new
  `type`/`server`/`server_port` form, `independent_cache` dropped, and no
  explicit `detour: direct` (1.14 rejects it). Both TUN and proxy configs pass
  `vpnengine run -c ... -check`, and the ad-block run was re-verified on 1.14.9.
- Fake-IP DNS (TUN mode): every `A`/`AAAA` query gets a synthetic `198.18.0.0/15`
  address and the domain is resolved at connect time through the tunnel; no
  per-domain DoH round-trip before the first packet. Direct domains, `RU_DOMAINS`
  in `ru` mode and the RU geosite stay on real DNS. Ad suffixes also answer
  `NXDOMAIN` at DNS level while the route-level reject remains as fallback.
- Subscription cache: the node list and selected node are stored with the
  subscription and restored on cold start, so the app no longer shows an empty
  list when launch refresh is disabled or mobile data is down. Refresh happens
  only when the cached data is older than 12 hours and connectivity is present.
- Verified on a real Android device (Android 17, arm64): connect, fake-IP
  resolution, DNS ad block, speed test, and cold-start restore of 58 nodes.
- Tunnel settings MTU/Stack use option dialogs instead of non-opening
  dropdowns; node selection while connected now reconnects automatically
  (disconnect -> connect to the picked node).
- On the same device: x.com, youtube.com, instagram.com, facebook.com,
  discord.com, web.telegram.org, rutracker.org and meduza.io all time out
  without VPN and load with VPN. Node #1 serves all of them (Google/YouTube
  TLS is slow, ~4-10 s); node #2 is fast for Google/YouTube but rejects
  rutracker.org — an upstream node limitation.
- Android engine diagnostics: the in-process engine now keeps a 500-line log
  (visible in «Лог движка»), writes its cache file to the app cache directory
  (the default relative `cache.db` is read-only on Android) and persists fake-IP
  mappings.
- Mobile-data fix: on carriers that block foreign DNS/DoH, a domain-based node
  hostname could not be resolved through the configured DoH server, so the
  tunnel connected but passed 0 traffic. The Go shim now resolves the node
  hostname with the Android system resolver (netd) before starting sing-box and
  only then sends DNS through the tunnel. Verified on MegaFon/t2 mobile data:
  x.com, youtube.com, instagram.com, discord.com, web.telegram.org,
  rutracker.org and meduza.io load through the tunnel (exit IP 152.89.244.76),
  while without VPN they time out; DNS ad block still returns NXDOMAIN.
- Faster ping: up to 24 parallel probes (12 for 8-23 nodes), 1.5-2 s timeouts,
  progress updates every 6 probes, re-runs cancel stale workers, and the
  «Пинг всех» button shows a spinner while running.
- Built-in Android browser with ad blocking (the «Браузер» tab): a native
  WebView (Android only) with address bar/search, back/forward/reload, progress
  and quick links (Google, YouTube, X, Rutracker). Google is the default: the
  start page is google.com, and text entered in the address bar that is not a
  URL opens Google search. Bundled filter lists are shipped in the APK and loaded once
  at startup: ~2 750 ad/tracker host suffixes (AdGuard Base ad servers + RU
  AdvBlock, also used by the tunnel DNS block), 30 URL substrings for video-ad
  manifests/playback (YouTube ad stats hooks, pagead, adfox, vast…),
  and ~23 000 cosmetic `domain<TAB>selector` rules turned into a per-site
  `<style>` with `display:none !important` (including modern YouTube ad slots:
  `.video-ads`, `.ytp-ad-module`, overlay/player ad containers, `#player-ads`,
  `ytd-ad-slot-renderer`, `ytd-display-ad-renderer` and others). Subresource
  requests to blocked hosts/URL parts are answered with an empty body; clicks
  to ad hosts are swallowed; non-http(s) links open externally. Because the app
  UID is excluded from the VPN, the WebView is routed through sing-box's
  loopback mixed inbound (`127.0.0.1:2081`) via AndroidX WebKit
  `ProxyController` while the VPN runs (cleared when it stops), so the browser
  both uses the tunnel and keeps ad filters. Verified on a realme phone with VPN:
  google.com is the start page, address-bar text is fully selected on focus and
  a query goes to Google search; on the Google results page doubleclick/1p-conversion
  ad requests are blocked and the cosmetic CSS is injected; m.youtube.com search and
  video playback work with ad requests (`/api/stats/atr`, doubleclick) blocked and
  `/api/stats/playback` left alone so watch history keeps working; anekdot.ru blocked
  ~10 ad/analytics requests (googlesyndication, google-analytics, adfox, etc.);
  with VPN off the proxy override is cleared and pages load directly. Limits: filtering works only in
  this tab (not in other apps or the native YouTube app), YouTube ads are
  reduced/hidden rather than guaranteed absent, and sites may require consent
  or detect WebView. The window has `usesCleartextTraffic` for local http.
  `flutter analyze`: no errors/warnings.
- Cleanup: `androidx.webkit:webkit:1.14.0` added to `app/android/app/build.gradle.kts`.

Not wired yet (explicitly):

- WFP fail-closed filters (current kill switch is firewall-rule based). Android
  always-on is a shortcut to the system VPN settings, not an in-app toggle.
- Windows route-change notifications (`NotifyIpInterfaceChange`); the
  probe-based watchdog covers the common handover case on both platforms.
- Persisting DPAPI-sealed secrets (keystore/SharedPreferences) and Wintun.dll
  packaging in CI.

## Prerequisites

Rust stable (1.85+), Flutter 3.24+, Go 1.22+, NDK r26+ for Android, VS 2022 C++
tools + Windows SDK for Windows.

```powershell
cargo install flutter_rust_bridge_codegen --version 2.13.0
cargo install cargo-ndk
rustup target add x86_64-pc-windows-msvc
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
```

Generate the Flutter platform folders once, then keep the files in `app/`:

```bash
cd app && flutter create . --platforms=windows,android --org dev.example --project-name vpn_app
```

The generated `lib/main.dart` and `test/widget_test.dart` must be replaced by
the versions in this repo (already present). FRB codegen writes
`app/lib/src/rust/` and `crates/vpn-ffi/src/frb_generated.rs`:

```bash
flutter_rust_bridge_codegen generate
```

The Rust side compiles `frb_generated.rs` only with `--features frb-generated`,
so `cargo test` works before codegen has ever run.

## Build: Windows (x86_64-pc-windows-msvc)

```powershell
.\scripts\build_windows.ps1
```

Manual equivalent:

```powershell
flutter_rust_bridge_codegen generate
cargo build -p vpn-ffi --release --features frb-generated
Copy-Item target\release\vpn_ffi.dll app\build\windows\x64\runner\Release\
# engine: standalone Go binary, no C toolchain required
cd engine; go mod tidy
$tags = "with_gvisor with_quic with_utls with_wireguard with_dhcp with_clash_api"
go build -trimpath -ldflags "-s -w" -tags $tags -o ..\app\build\windows\x64\runner\Release\vpnengine.exe .\cmd\vpnengine
cd ..; cd app; flutter build windows --release; cd ..
```

Ship `vision.exe`, `vpn_ffi.dll`, `vpnengine.exe` and `data/` together. `wintun.dll`
is embedded in the Go engine and extracted to %TEMP% on first TUN start, so no
extra file is needed. The runner is linked with
`/MANIFESTUAC:level='requireAdministrator'` (TUN adapter + firewall rules).

`vpn-core` has two engine back ends: `engine-process` (default on Windows, spawns
`vpnengine.exe`) and `engine-ffi` (dlopen `vpnengine.dll`, used when the library
is present, e.g. Android). `vpn-core::engine::start` prefers the library and
falls back to the process.

## Build: Android (aarch64-linux-android via cargo-ndk)

```powershell
$env:ANDROID_HOME = "D:\dev\android-sdk"
$env:ANDROID_NDK_HOME = "D:\dev\android-sdk\ndk\27.2.12479018"
cargo install cargo-ndk --locked
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
.\scripts\build_android.ps1
```

`android/app/build.gradle.kts` pins `ndkVersion = "27.2.12479018"`; point it
at whatever NDK you install. The script builds `libvpn_ffi.so` (cargo-ndk,
`--platform 26`) and `libvpnengine.so` (Go `c-shared`, NDK clang) into
`app/src/main/jniLibs/<abi>/`, then runs `flutter build apk --release`.

`android/app/build.gradle.kts` needs `minSdk = 26` and
`android:extractNativeLibs="true"` (or keep native libs uncompressed and
page-aligned) so both `.so` files load.

`AndroidManifest.xml` additions:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
<uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>

<service
    android:name=".VlessVpnService"
    android:exported="false"
    android:permission="android.permission.BIND_VPN_SERVICE"
    android:foregroundServiceType="specialUse">
    <intent-filter>
        <action android:name="android.net.VpnService"/>
    </intent-filter>
    <property
        android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE"
        android:value="vpn"/>
</service>
```

If `libvpnengine.so` cannot be `dlopen`-ed on API 29+, set
`android:extractNativeLibs="true"` in `<application>`.

## Runtime flow

1. Dart calls `fetchSub(url)` → nodes. `pingNode` fills the latency column.
2. Connect: `buildConfig(node, dnsDoh, mtu, -1, blockAds, ipv6, stack, proxyMode, proxyPort)` → JSON.
3. Android: MethodChannel → `VlessVpnService` establishes TUN (`setBlocking`
   kill switch, per-app disallow list) → `nativeSetTunFd(detachFd())` →
   `nativeStart(json)`; Rust injects `file_descriptor` and disables `auto_route`.
4. Windows: `startVpn(json)` directly; sing-box creates the wintun adapter.
5. On stop: `nativeStop`/`stopVpn`, then the kill switch is removed.

## Security notes

- Subscription URLs and node UUIDs are secrets. They are currently held in Dart
  memory; before shipping, move them to DPAPI/Keystore-backed storage and
  zeroize Rust copies.
- DoH is pinned to the proxy detour, so DNS cannot bypass the tunnel. TUN DNS
  is set to the engine resolver on both platforms.
- REALITY `allowInsecure` is parsed but should stay off in production; the ping
  probe ignores certificate validity by design (it measures the steal-target
  handshake, not trust).

## iOS port

The Flutter UI is shared with Android/Windows. Platform integration lives in `app/ios`:

- `PacketTunnel/PacketTunnelProvider.swift` - Network Extension (`NEPacketTunnelProvider`).
  Builds `NEPacketTunnelNetworkSettings` from the tun inbound of the Rust JSON config
  (IPv4/IPv6 addresses, prefix masks, MTU, DNS `172.19.0.2`), fetches the utun fd from
  `packetFlow` (`socket.fileDescriptor`), passes it to the Go engine via
  `vpn_engine_set_fd` and starts sing-box via `vpn_engine_start`.
  `stopTunnel` calls `vpn_engine_stop`.
- Engine log ring buffer is queried through `vpn_engine_logs`; traffic totals/rates come
  from the local Clash API (`/connections`, bearer secret from `experimental.clash_api`);
  health probe goes through sing-box's loopback mixed inbound (`127.0.0.1:2081`, HTTP
  CONNECT) so hostnames are resolved by the engine, not by the OS.
- `Runner/AppDelegate.swift` - Flutter engine channel `dev.example.vpn/engine`
  (`start`/`stop`/`status`/`restart`/`logs`/`probe`/`traffic`/`speedTest`/`externalIp`),
  `NETunnelProviderManager` save/start/stop, status observer emitting `state` events,
  `includeAllNetworks` for kill switch, external IP via `https://1.1.1.1/cdn-cgi/trace`,
  speed test via Cloudflare download.
- `Runner/BrowserView.swift` + `Runner/AdBlocker.swift` - WKWebView platform view for the
  "Браузер" tab with the same bundled lists (`Runner/Resources/adblock_*.txt`) compiled
  into a `WKContentRuleList` plus cosmetic CSS injection and top-level navigation blocking.
  On iOS the app itself is routed through the system tunnel, so no per-WebView proxy is used.
- `Engine` side: `engine/shim/platform_ios.go` implements the sing-tun
  `PlatformInterface` for iOS (`UnderNetworkExtension() == true`,
  `NetworkExtensionIncludeAllNetworks() == true`), cache lives in the extension's
  `Library/Caches` container. `crates/vpn-core/src/engine.rs` calls the Go symbols
  directly on iOS (static c-archive `libvpnengine.a`) instead of `dlopen`.
- UI: `vpn_controller.dart` routes start/stop/status/logs/traffic/probe/speedTest through
  the native channel on iOS; the Браузер tab is enabled on iOS too.

### Known platform differences / limitations

- Requires signing with a certificate that has the **Network Extension
  (`packet-tunnel-provider`) entitlement** (paid Apple Developer Program). Free personal
  teams do not include this entitlement, so plain Sideloadly/AltStore re-signing with a
  free Apple ID will fail to start the tunnel.
- Per-app VPN ("Раздельное туннелирование") is not implemented on iOS; kill switch maps to
  `includeAllNetworks` (iOS 15+).
- RU geo routing (`geoRules`) is skipped on iOS because the geoip/geosite files are not
  bundled there.
- Quick Settings tile, usage-access traffic report and Android intent settings are
  Android-only. The in-app browser replaces ads only inside the Браузер tab.
- No local macOS/Xcode toolchain on the development machine: iOS builds are produced by
  `.github/workflows/ios.yml` on GitHub-hosted macOS runners and published to the
  `ios-latest` release (unsigned `Vision-unsigned.ipa` + `App.dylib`).
  The workflow uses `macos-26-intel` (x64): arm64 `macos-26`/`macos-15` runners stayed
  queued for this account, while cross-compilation still targets arm64 devices.
- Signing note: the Packet Tunnel entitlement requires an Apple Developer Program
  certificate with Network Extension capability (a free personal team is not enough).

### Building

Push to `main` or run the "iOS IPA" workflow manually. The workflow:

1. builds `engine/shim` with `CGO_ENABLED=1 GOOS=ios GOARCH=arm64 -buildmode=c-archive`
   into `app/ios/Libraries/libvpnengine.a`;
2. builds `vpn-ffi` for `aarch64-apple-ios` (`--features frb-generated`) into
   `app/ios/Libraries/libvpn_ffi.a`;
3. runs `flutter build ios --release --no-codesign`;
4. packages the unsigned IPA and uploads it to the `ios-latest` release.


## iOS: Control Center, logs, AUTO modes

- **App Group** `group.dev.example.vpn` is enabled in `Runner.entitlements`, `PacketTunnel.entitlements` and `VisionControl.entitlements`. Register the group and enable Network Extension (Packet Tunnel) for `dev.example.vpnApp`, `dev.example.vpnApp.PacketTunnel` and `dev.example.vpnApp.ControlWidget` in the Apple Developer portal; for the widget also enable the same capability if Control Center is allowed to start the tunnel directly.
- **Control Center (iOS 18+)**: target `VisionControl` (`app/ios/VisionControl`) embeds `VisionControl.appex` with `ControlWidgetToggle` (`ToggleVisionVpnIntent: SetValueIntent`). It starts/stops the existing `NETunnelProviderManager` profile; state and active profile are shared via App Group `UserDefaults` keys `vpn.running`, `vpn.status`, `vpn.nodeName`, `vpn.protocolTag`, `vpn.autoModeId`, `vpn.autoModeTitle` and Darwin notification `dev.example.vpn.stateChanged`, then `ControlCenter.shared.reloadAllControls()` + `WidgetCenter.reloadAllTimelines()` are called.
- **Shared file log**: `app/ios/Shared/VpnShared.swift` (`VpnLog`) writes `vision-vpn.log` (1 MiB rotation) to the App Group container `Library/Application Support/VisionVPN`; entries come from `[APP]`, `[TUNNEL]` (including sing-box `vpn_engine_logs` tail) and `[WIDGET]`. The log sheet (`showEngineLog`) refreshes live every 1.5 s, can clear the file, and on iOS exports a `.log` copy through `UIActivityViewController` (channel methods `readLogs`, `exportLog`, `clearLogs`).
- **Memory limit in the extension**: `vpn_engine_set_memory_limit(40 MiB)` lowers Go `GOMEMLIMIT` and GC percent right before the engine starts; `vpn_engine_free_memory()` runs `runtime.GC()` + `debug.FreeOSMemory()` on stop (and on the `free` provider message). This keeps the Go sing-box core inside the ~50 MB Network Extension jetsam limit.
- **AUTO modes**: virtual profiles «⚡ Быстрый | AUTO», «🌍 Остальные | AUTO», «⭐ Gemini | AUTO», «📱 LTE | AUTO» are shown above the server list on Home and Servers. Tapping one pings the group (reusing the existing concurrent ping pass if fresh), connects to the node with the best score (latency + measured throughput + health) and remembers `auto.mode`. On a health failure (`_health` / failover), only nodes of the active AUTO group are candidates; manual selection clears the AUTO mode.
- Add the shared/helper sources and target with `python scripts/add_ios_control_target.py` (already applied; script is idempotent). The Xcode project links `ControlCenter` weakly in Runner/PacketTunnel so iOS 15-17 still launch. The Control Widget requires iOS 18+ and a real device to verify.
