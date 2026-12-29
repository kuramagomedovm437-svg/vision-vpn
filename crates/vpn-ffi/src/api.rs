//! Flutter-facing surface. Every `pub` item here is mirrored to Dart by
//! `flutter_rust_bridge_codegen`.

use std::sync::atomic::{AtomicBool, AtomicI32, AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::Duration;

use vpn_core::config::{self, Settings};
use vpn_core::reconnect::HealthTracker;
use vpn_core::vless::{parse_vless, VlessNode};
use vpn_core::{engine, ping, sub};

static RUNNING: AtomicBool = AtomicBool::new(false);
static TUN_FD: AtomicI32 = AtomicI32::new(-1);
static HEALTH_GEN: AtomicU64 = AtomicU64::new(0);

fn last_config() -> &'static Mutex<Option<String>> {
    static LAST: OnceLock<Mutex<Option<String>>> = OnceLock::new();
    LAST.get_or_init(|| Mutex::new(None))
}

#[derive(Debug, Clone)]
pub struct NodeDto {
    pub name: String,
    pub id: String,
    pub address: String,
    pub port: u16,
    pub security: String,
    pub flow: Option<String>,
    pub sni: Option<String>,
    pub fingerprint: Option<String>,
    pub alpn: Vec<String>,
    pub public_key: Option<String>,
    pub short_id: Option<String>,
    pub transport: String,
    pub path: Option<String>,
    pub host: Option<String>,
    pub service_name: Option<String>,
    pub raw_uri: String,
}

/// One live traffic sample pushed to the connection screen.
#[derive(Debug, Clone, Copy, Default)]
pub struct TrafficDto {
    pub up_bps: u64,
    pub down_bps: u64,
    pub up_total: u64,
    pub down_total: u64,
}

#[derive(Debug, Clone, Copy)]
pub struct PingDto {
    pub tcp_ms: Option<u64>,
    pub tls_ms: Option<u64>,
    pub http_ms: Option<u64>,
}

impl From<&VlessNode> for NodeDto {
    fn from(n: &VlessNode) -> Self {
        Self {
            name: n.name.clone(),
            id: n.id.clone(),
            address: n.address.clone(),
            port: n.port,
            security: n.security.as_str().to_string(),
            flow: n.flow.clone(),
            sni: n.sni.clone(),
            fingerprint: n.fingerprint.clone(),
            alpn: n.alpn.clone(),
            public_key: n.reality_public_key.clone(),
            short_id: n.reality_short_id.clone(),
            transport: n.transport.as_str().to_string(),
            path: n.path.clone(),
            host: n.host.clone(),
            service_name: n.service_name.clone(),
            raw_uri: n.raw_uri.clone(),
        }
    }
}

pub fn init_app() {
    let _ = tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::from_default_env())
        .try_init();
    vpn_core::init();
}

/// Android only: `ParcelFileDescriptor.detachFd()`. Must be called before
/// `start_vpn`, which injects the descriptor into the TUN inbound.
pub fn set_tun_fd(fd: i32) {
    TUN_FD.store(fd, Ordering::SeqCst);
}

pub fn start_vpn(config_json: String) -> Result<(), String> {
    if RUNNING.swap(true, Ordering::SeqCst) {
        return Err("vpn is already running".into());
    }
    vpn_core::stats::reset();

    let fd = TUN_FD.swap(-1, Ordering::SeqCst);
    let result = inject_fd(&config_json, fd)
        .and_then(|cfg| {
            if fd >= 0 {
                engine::set_fd(fd).map_err(|e| e.to_string())?;
            }
            engine::start(&cfg).map(|()| cfg).map_err(|e| e.to_string())
        });

    match result {
        Ok(cfg) => {
            *last_config().lock().unwrap() = Some(cfg);
            Ok(())
        }
        Err(e) => {
            RUNNING.store(false, Ordering::SeqCst);
            Err(e)
        }
    }
}

pub fn stop_vpn() -> Result<(), String> {
    HEALTH_GEN.fetch_add(1, Ordering::SeqCst);
    *last_config().lock().unwrap() = None;
    vpn_core::stats::reset();
    let result = engine::stop().map_err(|e| e.to_string());
    RUNNING.store(false, Ordering::SeqCst);
    result
}

pub fn is_running() -> bool {
    RUNNING.load(Ordering::SeqCst)
}

pub async fn fetch_sub(url: String) -> Result<Vec<NodeDto>, String> {
    let parsed = sub::fetch(&url, Duration::from_secs(30))
        .await
        .map_err(|e| e.to_string())?;
    Ok(parsed.nodes.iter().map(NodeDto::from).collect())
}

pub fn parse_sub(text: String) -> Vec<NodeDto> {
    sub::parse_text(&text)
        .nodes
        .iter()
        .map(NodeDto::from)
        .collect()
}

pub async fn ping_node(node: NodeDto, timeout_ms: u32, mode: String) -> Result<PingDto, String> {
    let parsed = parse_vless(&node.raw_uri).map_err(|e| e.to_string())?;
    let probe = ping::probe_with(
        &parsed,
        Duration::from_millis(u64::from(timeout_ms.max(500))),
        ping::Mode::parse(&mode),
    )
    .await;
    Ok(PingDto {
        tcp_ms: probe.tcp_ms,
        tls_ms: probe.tls_ms,
        http_ms: probe.http_ms,
    })
}

/// Builds the engine JSON. `tun_fd` is normally -1 here; the real Android fd is
/// injected by `start_vpn` after `set_tun_fd`.
pub fn build_config(
    node: NodeDto,
    dns_doh: String,
    mtu: u32,
    tun_fd: i32,
    block_ads: bool,
    ipv6: bool,
    stack: String,
    proxy_mode: bool,
    proxy_port: u16,
    routing: String,
    direct_domains: Vec<String>,
    direct_cidrs: Vec<String>,
    geo_geosite: String,
    geo_geoip: String,
    tls_fragment: bool,
    mux: bool,
) -> Result<String, String> {
    let parsed = parse_vless(&node.raw_uri).map_err(|e| e.to_string())?;
    let settings = Settings {
        mtu,
        tun_fd,
        dns_doh,
        block_ads,
        ipv6,
        direct_domains,
        direct_cidrs,
        routing: if routing.is_empty() {
            "lan".into()
        } else {
            routing
        },
        geo_geosite,
        geo_geoip,
        stack: if stack.is_empty() {
            "mixed".into()
        } else {
            stack
        },
        proxy_mode,
        proxy_port,
        tls_fragment,
        mux,
        ..Settings::default()
    };
    config::build(&parsed, &settings).map_err(|e| e.to_string())
}

/// Live speed/total counters from the engine's local Clash API.
pub async fn traffic() -> Result<TrafficDto, String> {
    let t = vpn_core::stats::traffic().await?;
    Ok(TrafficDto {
        up_bps: t.up_bps,
        down_bps: t.down_bps,
        up_total: t.up_total,
        down_total: t.down_total,
    })
}

/// Exit IP as seen through the tunnel (empty string when not connected or the
/// probe fails).
pub async fn external_ip() -> String {
    vpn_core::stats::external_ip().await.unwrap_or_default()
}

/// Measured throughput of the active tunnel in Mbit/s.
pub async fn speed_test() -> Result<f64, String> {
    vpn_core::stats::speed_test().await
}

/// True when an HTTPS request through the tunnel succeeds. Used by the Android
/// side (desktop has its own background watchdog).
pub async fn probe_tunnel() -> bool {
    vpn_core::health::probe(Duration::from_secs(6)).await
}

/// Restarts the engine with the last config. Desktop only: on Android the TUN fd
/// is owned by the VpnService and must be re-established there.
pub fn restart_vpn() -> Result<(), String> {
    let config = last_config()
        .lock()
        .unwrap()
        .clone()
        .ok_or("no active config")?;
    engine::stop().map_err(|e| e.to_string())?;
    engine::start(&config).map_err(|e| e.to_string())?;
    Ok(())
}

/// Replaces the primary DoH server with a hard-coded fallback. DoH names are
/// resolved by the bootstrap resolver, so the fallback stays IP-literal.
fn with_fallback_dns(config: &str) -> String {
    let Ok(mut value) = serde_json::from_str::<serde_json::Value>(config) else {
        return config.to_string();
    };
    if let Some(servers) = value
        .get_mut("dns")
        .and_then(|d| d.get_mut("servers"))
        .and_then(|s| s.as_array_mut())
    {
        for server in servers.iter_mut() {
            if server.get("tag").and_then(|t| t.as_str()) == Some("doh") {
                server["address"] = serde_json::json!("https://1.1.1.1/dns-query");
                break;
            }
        }
    }
    serde_json::to_string_pretty(&value).unwrap_or_else(|_| config.to_string())
}

/// Watches the tunnel end-to-end and restarts the engine with exponential
/// backoff after `failures` consecutive misses. Every restart alternates the
/// primary DoH server with a fallback, so a broken resolver does not stick.
pub async fn start_health_check(node: NodeDto, interval_secs: u32, failures: u32) {
    let Ok(parsed) = parse_vless(&node.raw_uri) else {
        return;
    };
    let _ = parsed;
    let generation = HEALTH_GEN.fetch_add(1, Ordering::SeqCst) + 1;
    let interval = Duration::from_secs(u64::from(interval_secs.max(5)));
    let mut tracker = HealthTracker::new(failures);
    let mut use_fallback = false;

    tokio::spawn(async move {
        loop {
            tokio::time::sleep(interval).await;
            if HEALTH_GEN.load(Ordering::SeqCst) != generation || !RUNNING.load(Ordering::SeqCst) {
                break;
            }
            let ok = vpn_core::health::probe(Duration::from_secs(6)).await;
            if !tracker.record(ok) {
                if ok {
                    use_fallback = false;
                }
                continue;
            }

            let Some(base) = last_config().lock().unwrap().clone() else {
                break;
            };
            let candidate = if use_fallback {
                with_fallback_dns(&base)
            } else {
                base.clone()
            };
            use_fallback = !use_fallback;

            tracing::warn!("health check: restarting engine");
            let mut delay = Duration::from_secs(1);
            let mut recovered = false;
            for attempt in 0..5 {
                let _ = engine::stop();
                match engine::start(&candidate) {
                    Ok(()) => {
                        recovered = true;
                        break;
                    }
                    Err(e) => {
                        tracing::error!("engine restart {attempt} failed: {e}");
                        tokio::time::sleep(delay).await;
                        delay = (delay * 2).min(Duration::from_secs(16));
                    }
                }
            }
            if !recovered {
                tracing::error!("engine restart exhausted retries; dropping to stopped");
                RUNNING.store(false, Ordering::SeqCst);
                break;
            }
        }
    });
}

/// Windows fail-closed firewall rules; requires elevation. Android uses
/// `VpnService.Builder.setBlocking(true)` instead.
pub fn enable_kill_switch() -> Result<(), String> {
    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    vpn_core::netfw::enable(&exe.to_string_lossy()).map_err(|e| e.to_string())
}

pub fn disable_kill_switch() -> Result<(), String> {
    vpn_core::netfw::disable().map_err(|e| e.to_string())
}

pub fn protect_secret(plain: String) -> Result<String, String> {
    vpn_core::secret::protect_to_string(&plain).map_err(|e| e.to_string())
}

pub fn unprotect_secret(encoded: String) -> Result<String, String> {
    vpn_core::secret::unprotect_from_str(&encoded).map_err(|e| e.to_string())
}

/// Last `lines` lines of `vpnengine.log` (desktop) for the diagnostics sheet.
pub fn engine_log(lines: u32) -> String {
    engine::log_tail(lines as usize)
}

/// Opens Telegram's "add SOCKS5 proxy" dialog pointed at our local proxy.
/// Telegram only stores this after the user confirms with "Connect"/"Enable".
pub fn open_telegram_proxy(port: u16) -> Result<(), String> {
    let link = format!("tg://socks?server=127.0.0.1&port={port}");
    #[cfg(windows)]
    {
        std::process::Command::new("cmd")
            .args(["/C", "start", "", &link])
            .spawn()
            .map(|_| ())
            .map_err(|e| format!("не удалось открыть Telegram: {e}"))
    }
    #[cfg(not(windows))]
    {
        let _ = link;
        Err("открытие Telegram поддерживается только в Windows".into())
    }
}

fn inject_fd(config_json: &str, fd: i32) -> Result<String, String> {
    if fd < 0 {
        return Ok(config_json.to_string());
    }
    let mut value: serde_json::Value =
        serde_json::from_str(config_json).map_err(|e| format!("invalid config: {e}"))?;

    let inbounds = value
        .get_mut("inbounds")
        .and_then(|v| v.as_array_mut())
        .ok_or("config has no inbounds array")?;

    let mut found_tun = false;
    for inbound in inbounds.iter_mut() {
        if inbound.get("type").and_then(|t| t.as_str()) == Some("tun") {
            inbound["auto_route"] = serde_json::json!(false);
            inbound["strict_route"] = serde_json::json!(false);
            // "mixed"/"system" need netlink on the VpnService interface; the
            // userspace gvisor stack is the only one that works with a raw fd.
            if inbound.get("stack").and_then(|s| s.as_str()) == Some("mixed") {
                inbound["stack"] = serde_json::json!("gvisor");
            }
            found_tun = true;
            break;
        }
    }
    if !found_tun {
        return Err("config has no tun inbound".into());
    }

    // Android 11+ forbids netlink access for apps, so sing-box's
    // auto_detect_interface would fail at startup. The app is excluded from its
    // own VPN (addDisallowedApplication), so outbound sockets already bypass
    // the tunnel and no interface detection is needed.
    if let Some(route) = value.get_mut("route").and_then(|v| v.as_object_mut()) {
        route.insert("auto_detect_interface".into(), serde_json::json!(false));
    }

    serde_json::to_string(&value).map_err(|e| e.to_string())
}
