//! Builds a sing-box 1.14.x configuration from a parsed VLESS node.
//!
//! Android note: the VpnService owns addresses/routes/DNS (configured in
//! `VlessVpnService`); the fd is handed to the Go engine through
//! `vpn_engine_set_fd` and sing-box's platform hook, with auto_route off.
//! Windows: the engine creates its own wintun adapter.

use serde_json::{json, Value};
use thiserror::Error;

use crate::vless::{Security, TransportKind, VlessNode};

#[derive(Debug, Clone)]
pub struct Settings {
    pub mtu: u32,
    /// < 0: engine creates the TUN device (Windows).
    /// >= 0: pre-established Android VpnService fd.
    pub tun_fd: i32,
    pub dns_doh: String,
    pub block_ads: bool,
    pub direct_cidrs: Vec<String>,
    pub direct_domains: Vec<String>,
    pub ipv6: bool,
    /// TUN stack: "mixed" (default), "gvisor" or "system".
    pub stack: String,
    /// Local SOCKS/HTTP proxy mode (no TUN, no admin, desktop).
    pub proxy_mode: bool,
    /// Port of the local proxy listener in proxy mode.
    pub proxy_port: u16,
    /// Routing preset: "global", "lan", "ru" or "custom".
    pub routing: String,
    /// Local binary rule-set paths (downloaded by the app). Empty means the
    /// built-in curated Russian domain list is used instead.
    pub geo_geosite: String,
    pub geo_geoip: String,
    /// Splits the ClientHello in several TLS records. Helps on links that
    /// throttle or reset long TLS handshakes (mobile carriers, DPI).
    pub tls_fragment: bool,
    /// VLESS multiplexing (smux). Fewer TCP connections to the server, which
    /// lowers handshake overhead; only works when the server allows it.
    pub mux: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            mtu: 1500,
            tun_fd: -1,
            dns_doh: "https://1.1.1.1/dns-query".into(),
            block_ads: true,
            direct_cidrs: Vec::new(),
            direct_domains: Vec::new(),
            ipv6: false,
            stack: "mixed".into(),
            proxy_mode: false,
            proxy_port: 1080,
            routing: "lan".into(),
            geo_geosite: String::new(),
            geo_geoip: String::new(),
            tls_fragment: false,
            mux: false,
        }
    }
}

/// Popular Russian sites, used by the "ru" routing preset. A domain-suffix list
/// keeps the engine self-contained: geoip/geosite databases would have to be
/// downloaded at startup and once broke engine boot on a fresh install.
pub const RU_DOMAINS: &[&str] = &[
    "ru",
    "xn--p1ai",
    "yandex.ru",
    "yandex.net",
    "ya.ru",
    "vk.com",
    "vk.ru",
    "mail.ru",
    "ok.ru",
    "sber.ru",
    "sberbank.ru",
    "tinkoff.ru",
    "gosuslugi.ru",
    "avito.ru",
    "ozon.ru",
    "wildberries.ru",
    "dns-shop.ru",
    "kinopoisk.ru",
    "rutube.ru",
    "ria.ru",
    "lenta.ru",
    "mos.ru",
    "nalog.gov.ru",
    "mts.ru",
    "beeline.ru",
    "megafon.ru",
    "tele2.ru",
    "rostelecom.ru",
];

/// Clash API is used only for live traffic counters (speed/total), localhost.
pub const CLASH_ADDR: &str = "127.0.0.1:9099";
pub const CLASH_SECRET: &str = "vpnclient";

/// Bundled ad/tracker suffix list (AdGuard Base adservers + RU AdvBlock plain
/// rules), loaded once from `data/ad_domains.txt`. Matching happens on the
/// sniffed SNI/Host (TUN) or on the requested domain (proxy), so third-party
/// banners, video ads and trackers fail to connect while first-party site
/// content keeps working.
fn ad_domains() -> &'static [&'static str] {
    static AD_DOMAINS: std::sync::OnceLock<Vec<&'static str>> = std::sync::OnceLock::new();
    AD_DOMAINS.get_or_init(|| {
        include_str!("../data/ad_domains.txt")
            .lines()
            .map(str::trim)
            .filter(|line| !line.is_empty())
            .collect()
    })
}

#[derive(Debug, Error)]
pub enum ConfigError {
    #[error("unsupported vless encryption: {0}")]
    Encryption(String),
    #[error("serialize: {0}")]
    Json(#[from] serde_json::Error),
}

/// Local GeoIP/Geosite rule-sets, used by the "ru" preset when the app has
/// downloaded them. Remote rule-sets are deliberately avoided: a failed
/// download aborts engine startup, so the caller pre-fetches the binary files
/// and only passes paths to existing files.
fn geo_rule_sets(s: &Settings) -> Vec<Value> {
    if s.routing != "ru" {
        return Vec::new();
    }
    let mut sets = Vec::new();
    if !s.geo_geosite.trim().is_empty()
        && std::path::Path::new(s.geo_geosite.trim()).is_file()
    {
        sets.push(json!({
            "tag": "geosite-ru",
            "type": "local",
            "format": "binary",
            "path": s.geo_geosite.trim()
        }));
    }
    if !s.geo_geoip.trim().is_empty() && std::path::Path::new(s.geo_geoip.trim()).is_file() {
        sets.push(json!({
            "tag": "geoip-ru",
            "type": "local",
            "format": "binary",
            "path": s.geo_geoip.trim()
        }));
    }
    sets
}

/// Preset "lan" sends only private networks around the tunnel, "ru" also
/// bypasses popular Russian sites, "custom" uses the user's lists, "global"
/// sends everything through the proxy (ad-block still applies everywhere).
fn base_rules(s: &Settings) -> Vec<Value> {
    let mut rules = Vec::new();
    // sing-box 1.12+ replaced the special `block` outbound with the `reject`
    // rule action, and matching ads by domain needs the sniffed SNI/Host.
    if s.block_ads {
        rules.push(json!({ "domain_suffix": ad_domains(), "action": "reject" }));
    }
    for cidr in &s.direct_cidrs {
        if !cidr.trim().is_empty() {
            rules.push(json!({
                "ip_cidr": [cidr.trim()],
                "action": "route",
                "outbound": "direct"
            }));
        }
    }
    for domain in &s.direct_domains {
        let domain = domain.trim();
        if !domain.is_empty() {
            rules.push(json!({
                "domain_suffix": [domain],
                "action": "route",
                "outbound": "direct"
            }));
        }
    }
    match s.routing.as_str() {
        "global" => {}
        "ru" => {
            rules.push(json!({
                "domain_suffix": RU_DOMAINS,
                "action": "route",
                "outbound": "direct"
            }));
            let sets = geo_rule_sets(s);
            if !sets.is_empty() {
                let tags: Vec<&str> = sets
                    .iter()
                    .filter_map(|v| v.get("tag").and_then(Value::as_str))
                    .collect();
                rules.push(json!({
                    "rule_set": tags,
                    "action": "route",
                    "outbound": "direct"
                }));
            }
            rules.push(json!({
                "ip_is_private": true,
                "action": "route",
                "outbound": "direct"
            }));
        }
        _ => rules.push(json!({
            "ip_is_private": true,
            "action": "route",
            "outbound": "direct"
        })),
    }
    rules
}

/// DNS sniffing plus hijacking, expressed as route rule actions since
/// sing-box 1.12 removed the `dns` outbound and the inbound `sniff` field.
fn sniff_and_dns_rules() -> Vec<Value> {
    vec![
        json!({
            "action": "sniff",
            "sniffer": ["tls", "http", "quic", "dns", "stun"],
            "timeout": "300ms"
        }),
        json!({ "protocol": "dns", "action": "hijack-dns" }),
        json!({ "port": [53], "action": "hijack-dns" }),
    ]
}

pub fn build(node: &VlessNode, s: &Settings) -> Result<String, ConfigError> {
    if node.encryption != "none" {
        return Err(ConfigError::Encryption(node.encryption.clone()));
    }

    if s.proxy_mode {
        return build_proxy(node, s);
    }

    let tun = json!({
        "type": "tun",
        "tag": "tun-in",
        "address": ["172.19.0.1/30", "fdfe:dcba:9876::1/126"],
        "mtu": s.mtu,
        "auto_route": s.tun_fd < 0,
        "strict_route": s.tun_fd < 0,
        "stack": s.stack,
        // GSO is automatic on the Android/Linux fd path in sing-tun 0.9; the
        // old `gso` switch was removed from the schema. QUIC/calls survive
        // Wi-Fi <-> LTE handovers better with endpoint-independent NAT, which
        // is the default UDP mapping behaviour.
        "udp_timeout": "5m"
    });

    // Loopback SOCKS used by the watchdog to test the whole tunnel path.
    let health_in = json!({
        "type": "mixed",
        "tag": "health-in",
        "listen": "127.0.0.1",
        "listen_port": crate::health::SOCKS_PORT
    });

    let mut rules = sniff_and_dns_rules();
    // IPv6 is routed into the tunnel so it cannot leak around it. When IPv6 is
    // switched off it is refused at once, so apps (Telegram included) fall back
    // to IPv4 immediately instead of hanging on a dead IPv6 path.
    if !s.ipv6 {
        rules.push(json!({ "ip_version": 6, "action": "reject" }));
    }
    rules.extend(base_rules(s));
    let geo_sets = geo_rule_sets(s);

    let config = json!({
        "log": { "level": "info", "timestamp": true },
        "experimental": {
            "clash_api": {
                "external_controller": CLASH_ADDR,
                "secret": CLASH_SECRET
            }
        },
        "dns": {
            "servers": dns_servers_with_fakeip(&s.dns_doh, dns_detour(node)),
            "rules": dns_rules(s),
            "final": "doh",
            "reverse_mapping": true,
            "strategy": if s.ipv6 { "prefer_ipv4" } else { "ipv4_only" }
        },
        "inbounds": [tun, health_in],
        "outbounds": [
            outbound(node, &s),
            { "type": "direct", "tag": "direct" }
        ],
        "route": {
            "auto_detect_interface": true,
            "rule_set": geo_sets,
            "rules": rules,
            "final": "proxy"
        }
    });

    Ok(serde_json::to_string_pretty(&config)?)
}

/// Proxy mode: no TUN device, no elevation. Apps point their HTTP/SOCKS5
/// settings at `127.0.0.1:<port>`; the engine still terminates VLESS.
fn build_proxy(node: &VlessNode, s: &Settings) -> Result<String, ConfigError> {
    let mut rules = sniff_and_dns_rules();
    rules.extend(base_rules(s));
    let geo_sets = geo_rule_sets(s);
    let port = if s.proxy_port == 0 { 1080 } else { s.proxy_port };

    let config = json!({
        "log": { "level": "info", "timestamp": true },
        "experimental": {
            "clash_api": {
                "external_controller": CLASH_ADDR,
                "secret": CLASH_SECRET
            }
        },
        "dns": {
            "servers": dns_servers(&s.dns_doh, dns_detour(node)),
            "final": "doh",
            "strategy": if s.ipv6 { "prefer_ipv4" } else { "ipv4_only" }
        },
        "inbounds": [
            {
                "type": "mixed",
                "tag": "mixed-in",
                "listen": "127.0.0.1",
                "listen_port": port
            },
            {
                "type": "mixed",
                "tag": "health-in",
                "listen": "127.0.0.1",
                "listen_port": crate::health::SOCKS_PORT
            }
        ],
        "outbounds": [
            outbound(node, &s),
            { "type": "direct", "tag": "direct" }
        ],
        "route": {
            "auto_detect_interface": true,
            "rule_set": geo_sets,
            "rules": rules,
            "final": "proxy"
        }
    });

    Ok(serde_json::to_string_pretty(&config)?)
}

/// DoH is dialled through the proxy so queries do not leak... unless the
/// proxy server itself is given by hostname: then dialling the proxy needs a
/// DNS answer, resolving it through DoH-over-that-proxy recurses, and sing-dns
/// aborts with "DNS query loopback in transport[doh]". In that case send DoH
/// out directly (still encrypted) and let bootstrap resolve it.
fn dns_detour(node: &VlessNode) -> &'static str {
    if node.address.parse::<std::net::IpAddr>().is_ok() {
        "proxy"
    } else {
        "direct"
    }
}

/// Host part of a DNS server address (`https://host/path`, `tls://host`,
/// `host:port`, bare IP).
fn dns_host(address: &str) -> String {
    dns_authority(address).0
}

/// Authority split into (host, explicit port).
fn dns_authority(address: &str) -> (String, Option<u16>) {
    let rest = address.split_once("://").map_or(address, |(_, r)| r);
    let authority = rest.split(['/', '?']).next().unwrap_or(rest);
    if let Some(stripped) = authority.strip_prefix('[') {
        let host = stripped.split(']').next().unwrap_or(stripped);
        let port = stripped
            .split_once("]:")
            .and_then(|(_, p)| p.parse::<u16>().ok());
        return (host.to_string(), port);
    }
    if authority.parse::<std::net::Ipv6Addr>().is_ok() {
        return (authority.to_string(), None);
    }
    match authority.rsplit_once(':') {
        Some((host, port)) if port.parse::<u16>().is_ok() => {
            (host.to_string(), port.parse().ok())
        }
        _ => (authority.to_string(), None),
    }
}

/// Builds one DNS server in the sing-box 1.12+ schema. The legacy
/// `{"address": "https://..."}` form was removed in 1.14, and `address_resolver`
/// was renamed to `domain_resolver`.
fn dns_server(tag: &str, address: &str, detour: &str) -> Value {
    let address = address.trim();
    let (kind, rest, default_port, default_path) =
        if let Some(rest) = address.strip_prefix("https://") {
            ("https", rest, 443, Some("/dns-query"))
        } else if let Some(rest) = address.strip_prefix("h3://") {
            ("h3", rest, 443, Some("/dns-query"))
        } else if let Some(rest) = address.strip_prefix("quic://") {
            ("quic", rest, 853, None)
        } else if let Some(rest) = address.strip_prefix("tls://") {
            ("tls", rest, 853, None)
        } else if let Some(rest) = address.strip_prefix("tcp://") {
            ("tcp", rest, 53, None)
        } else if let Some(rest) = address.strip_prefix("udp://") {
            ("udp", rest, 53, None)
        } else {
            ("udp", address, 53, None)
        };
    let (authority, path) = match rest.split_once('/') {
        Some((authority, tail)) => (authority, Some(format!("/{tail}"))),
        None => (rest, default_path.map(str::to_string)),
    };
    let (host, port) = dns_authority(authority);
    let mut server = json!({
        "type": kind,
        "tag": tag,
        "server": host,
        "server_port": port.unwrap_or(default_port)
    });
    // "detour" routes the query through another outbound. Direct is the
    // default and sing-box 1.12+ rejects the explicit empty/direct detour
    // ("detour to an empty direct outbound makes no sense").
    if !detour.is_empty() && detour != "direct" {
        server["detour"] = json!(detour);
    }
    if let Some(path) = path {
        server["path"] = json!(path);
    }
    if host.parse::<std::net::IpAddr>().is_err() {
        server["domain_resolver"] = json!({
            "server": "bootstrap",
            "strategy": "ipv4_only"
        });
    }
    server
}

/// The selected resolver goes through the proxy. If it is given by name, a
/// small bootstrap resolver (direct, so it works before the tunnel is usable)
/// resolves that name. Bootstrap is DoH over an IP, not UDP/53: mobile and some
/// ISPs block plain DNS, which previously made sing-box fall back to resolving
/// the DoH host through the DoH transport itself ("DNS query loopback").
fn dns_servers(selected: &str, detour: &str) -> Value {
    let address = {
        let t = selected.trim();
        if t.is_empty() {
            "https://1.1.1.1/dns-query"
        } else {
            t
        }
    };
    json!([
        dns_server("doh", address, detour),
        dns_server("bootstrap", "https://1.1.1.1/dns-query", "direct")
    ])
}

/// Fake-IP gives out an instant synthetic address instead of waiting for a DoH
/// round-trip (which, for an IP-only server, goes through the tunnel); the
/// domain is restored from the mapping for routing/sniffing. It is only used
/// in TUN mode: in proxy mode apps send the domain to the proxy directly.
fn dns_servers_with_fakeip(selected: &str, detour: &str) -> Value {
    let mut servers = dns_servers(selected, detour);
    if let Some(list) = servers.as_array_mut() {
        list.push(json!({
            "type": "fakeip",
            "tag": "fakeip",
            "inet4_range": "198.18.0.0/15",
            "inet6_range": "fc00::/18"
        }));
    }
    servers
}

/// DNS routing for TUN mode. Ads are answered locally with NXDOMAIN; domains
/// that must be dialed directly (user list and the "ru" preset) are resolved
/// for real, because a direct outbound cannot connect to a fake IP; everything
/// else gets a fake IP with a 1 s TTL so apps re-resolve quickly after the
/// tunnel restarts.
fn dns_rules(s: &Settings) -> Vec<Value> {
    let mut rules = Vec::new();
    if s.block_ads {
        rules.push(json!({
            "domain_suffix": ad_domains(),
            "action": "predefined",
            "rcode": "NXDOMAIN"
        }));
    }
    let mut real: Vec<&str> = s
        .direct_domains
        .iter()
        .map(|d| d.trim())
        .filter(|d| !d.is_empty())
        .collect();
    if s.routing == "ru" {
        real.extend_from_slice(RU_DOMAINS);
    }
    if !real.is_empty() {
        rules.push(json!({
            "query_type": ["A", "AAAA"],
            "domain_suffix": real,
            "action": "route",
            "server": "doh"
        }));
    }
    if s.routing == "ru" {
        let tags: Vec<String> = geo_rule_sets(s)
            .iter()
            .filter_map(|v| v.get("tag").and_then(Value::as_str))
            .filter(|t| *t == "geosite-ru")
            .map(str::to_string)
            .collect();
        if !tags.is_empty() {
            rules.push(json!({
                "query_type": ["A", "AAAA"],
                "rule_set": tags,
                "action": "route",
                "server": "doh"
            }));
        }
    }
    rules.push(json!({
        "query_type": ["A", "AAAA"],
        "action": "route",
        "server": "fakeip",
        "rewrite_ttl": 1
    }));
    rules
}

fn outbound(n: &VlessNode, s: &Settings) -> Value {
    let mut o = json!({
        "type": "vless",
        "tag": "proxy",
        "server": n.address,
        "server_port": n.port,
        "uuid": n.id,
        "packet_encoding": "xudp",
        // TFO removes one round-trip from every new TLS connection when the
        // server and network support it; otherwise it silently falls back.
        "tcp_fast_open": true
    });

    if let Some(flow) = &n.flow {
        o["flow"] = json!(flow);
    }

    // Multiplexing packs several streams into one connection: fewer handshakes
    // and less per-connection overhead, at the cost of head-of-line blocking.
    if s.mux && n.transport == TransportKind::Tcp {
        o["multiplex"] = json!({
            "enabled": true,
            "protocol": "smux",
            "max_connections": 4,
            "min_streams": 4,
            "max_streams": 16,
            "padding": true
        });
    }

    if n.security != Security::None {
        let sni = n.sni.clone().unwrap_or_else(|| n.address.clone());
        let mut tls = json!({
            "enabled": true,
            "server_name": sni
        });
        if let Some(fp) = &n.fingerprint {
            tls["utls"] = json!({ "enabled": true, "fingerprint": fp });
        }
        if !n.alpn.is_empty() {
            tls["alpn"] = json!(n.alpn);
        }
        // Providers that put an IP in `sni` always use a self-signed certificate
        // (no IP SAN), so strict validation would make the node unusable. Reality
        // authenticates with its own key and is never relaxed here.
        if n.allow_insecure
            || (n.security == Security::Tls
                && tls["server_name"].as_str().is_some_and(|s| {
                    !s.is_empty() && s.parse::<std::net::IpAddr>().is_ok()
                }))
        {
            tls["insecure"] = json!(true);
        }
        if n.security == Security::Reality {
            tls["reality"] = json!({
                "enabled": true,
                "public_key": n.reality_public_key,
                "short_id": n.reality_short_id.clone().unwrap_or_default()
            });
        }
        // Record fragmentation hides the size/pattern of the ClientHello from
        // DPI that throttles or resets TLS on mobile links.
        if s.tls_fragment {
            tls["record_fragment"] = json!(true);
        }
        o["tls"] = tls;
    }

    match n.transport {
        TransportKind::Tcp => {}
        TransportKind::Ws => {
            let mut ws = json!({
                "type": "ws",
                "path": n.path.clone().unwrap_or_else(|| "/".into())
            });
            if let Some(host) = &n.host {
                ws["headers"] = json!({ "Host": host });
            }
            o["transport"] = ws;
        }
        TransportKind::Grpc => {
            o["transport"] = json!({
                "type": "grpc",
                "service_name": n.service_name.clone().unwrap_or_default()
            });
        }
        TransportKind::Http => {
            o["transport"] = json!({
                "type": "http",
                "path": n.path.clone().unwrap_or_else(|| "/".into()),
                "host": n.host.iter().cloned().collect::<Vec<_>>()
            });
        }
        TransportKind::Quic => {
            o["transport"] = json!({ "type": "quic" });
        }
    }

    o
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::vless::parse_vless;

    #[test]
    fn builds_reality_grpc_config() {
        let uri = "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@example.com:443\
                   ?security=reality&sni=www.microsoft.com&fp=chrome&pbk=abc&sid=de\
                   &type=grpc&serviceName=svc&flow=xtls-rprx-vision#n";
        let node = parse_vless(uri).unwrap();
        let cfg: Value =
            serde_json::from_str(&build(&node, &Settings::default()).unwrap()).unwrap();
        let ob = &cfg["outbounds"][0];
        assert_eq!(ob["type"], "vless");
        assert_eq!(ob["tls"]["reality"]["public_key"], "abc");
        assert_eq!(ob["transport"]["type"], "grpc");
        assert_eq!(ob["transport"]["service_name"], "svc");
        assert_eq!(ob["flow"], "xtls-rprx-vision");
        assert_eq!(cfg["utls_placeholder"], Value::Null);
    }

    #[test]
    fn tls_with_ip_sni_is_insecure() {
        let node = parse_vless(
            "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@1.2.3.4:443?security=tls&sni=1.2.3.4&type=ws&path=%2Fws",
        )
        .unwrap();
        let cfg: Value =
            serde_json::from_str(&build(&node, &Settings::default()).unwrap()).unwrap();
        assert_eq!(cfg["outbounds"][0]["tls"]["insecure"], true);
    }

    #[test]
    fn tls_with_domain_sni_stays_strict() {
        let node = parse_vless(
            "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@1.2.3.4:443?security=tls&sni=example.com&type=ws",
        )
        .unwrap();
        let cfg: Value =
            serde_json::from_str(&build(&node, &Settings::default()).unwrap()).unwrap();
        assert_eq!(cfg["outbounds"][0]["tls"]["insecure"], Value::Null);
    }

    #[test]
    fn android_fd_disables_autoroute() {
        let node = parse_vless(
            "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@a.b:443?security=tls&type=ws&path=%2Fws",
        )
        .unwrap();
        let s = Settings {
            tun_fd: 42,
            ..Default::default()
        };
        let cfg: Value = serde_json::from_str(&build(&node, &s).unwrap()).unwrap();
        assert_eq!(cfg["inbounds"][0]["stack"], "mixed");
        assert_eq!(cfg["inbounds"][0]["auto_route"], false);
        assert_eq!(cfg["inbounds"][0]["udp_timeout"], "5m");
        assert!(cfg["inbounds"][0].get("gso").is_none());
        assert_eq!(cfg["outbounds"][0]["tcp_fast_open"], true);
        assert_eq!(cfg["outbounds"][0]["transport"]["path"], "/ws");
    }

    #[test]
    fn mux_and_tls_fragment_are_opt_in() {
        let node = parse_vless(
            "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@1.2.3.4:443?security=tls",
        )
        .unwrap();
        let off = Settings::default();
        let cfg: Value = serde_json::from_str(&build(&node, &off).unwrap()).unwrap();
        assert!(cfg["outbounds"][0].get("multiplex").is_none());
        assert!(cfg["outbounds"][0]["tls"].get("record_fragment").is_none());

        let on = Settings {
            mux: true,
            tls_fragment: true,
            ..Settings::default()
        };
        let cfg: Value = serde_json::from_str(&build(&node, &on).unwrap()).unwrap();
        assert_eq!(cfg["outbounds"][0]["multiplex"]["enabled"], true);
        assert_eq!(cfg["outbounds"][0]["multiplex"]["protocol"], "smux");
        assert_eq!(cfg["outbounds"][0]["tls"]["record_fragment"], true);
    }

    #[test]
    fn desktop_tun_uses_system_stack_and_autoroute() {
        let node = parse_vless(
            "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@1.2.3.4:443?security=tls",
        )
        .unwrap();
        let cfg: Value =
            serde_json::from_str(&build(&node, &Settings::default()).unwrap()).unwrap();
        assert_eq!(cfg["inbounds"][0]["stack"], "mixed");
        assert_eq!(cfg["inbounds"][0]["auto_route"], true);
        assert!(cfg["inbounds"][0].get("gso").is_none());
        assert_eq!(cfg["outbounds"][0]["tcp_fast_open"], true);
    }

    #[test]
    fn sniffing_and_dns_hijack_are_route_actions() {
        let cfg = built(NODE, "lan");
        let rules = routes(&cfg);
        assert!(rules.iter().any(|r| r["action"] == "sniff"));
        assert!(rules
            .iter()
            .any(|r| r["protocol"] == "dns" && r["action"] == "hijack-dns"));
        assert!(cfg["outbounds"]
            .as_array()
            .unwrap()
            .iter()
            .all(|o| o["type"] != "block" && o["type"] != "dns"));
        assert!(cfg["dns"].get("independent_cache").is_none());
    }

    #[test]
    fn dns_detour_follows_proxy_host_form() {
        let ip = parse_vless(
            "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@1.2.3.4:443?security=tls&type=ws",
        )
        .unwrap();
        let domain = parse_vless(
            "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@node.example.com:443?security=tls&type=ws",
        )
        .unwrap();
        assert_eq!(dns_detour(&ip), "proxy");
        assert_eq!(dns_detour(&domain), "direct");

        let s = Settings {
            proxy_mode: true,
            proxy_port: 2080,
            ..Settings::default()
        };
        let cfg: Value = serde_json::from_str(&build(&domain, &s).unwrap()).unwrap();
        // Direct is the implicit default: an explicit detour would be rejected.
        assert_eq!(cfg["dns"]["servers"][0]["detour"], Value::Null);
    }

    #[test]
    fn dns_by_ip_has_no_bootstrap_resolver() {
        let servers = dns_servers("tls://8.8.8.8", "proxy");
        assert_eq!(servers[0]["type"], "tls");
        assert_eq!(servers[0]["server"], "8.8.8.8");
        assert_eq!(servers[0]["server_port"], 853);
        assert!(servers[0].get("domain_resolver").is_none());
    }

    #[test]
    fn dns_by_name_uses_bootstrap_resolver() {
        let servers = dns_servers("https://dns.adguard-dns.com/dns-query", "proxy");
        assert_eq!(servers[0]["type"], "https");
        assert_eq!(servers[0]["server"], "dns.adguard-dns.com");
        assert_eq!(servers[0]["path"], "/dns-query");
        assert_eq!(servers[0]["domain_resolver"]["server"], "bootstrap");
        assert_eq!(servers[1]["tag"], "bootstrap");
    }

    #[test]
    fn bootstrap_never_needs_plain_dns() {
        let servers = dns_servers("https://dns.adguard-dns.com/dns-query", "proxy");
        assert_eq!(servers[1]["type"], "https");
        assert_eq!(servers[1]["server"], "1.1.1.1");
    }

    #[test]
    fn dns_host_parsing() {
        assert_eq!(dns_host("https://1.1.1.1/dns-query"), "1.1.1.1");
        assert_eq!(dns_host("tls://dns.google:853"), "dns.google");
        assert_eq!(dns_host("https://[2606:4700::1111]/dns-query"), "2606:4700::1111");
        assert_eq!(dns_host("8.8.8.8"), "8.8.8.8");
    }

    #[test]
    fn proxy_mode_has_no_tun() {
        let node = parse_vless(
            "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@a.b:443?security=tls&type=ws&path=%2Fws",
        )
        .unwrap();
        let s = Settings {
            proxy_mode: true,
            proxy_port: 7890,
            ..Default::default()
        };
        let cfg: Value = serde_json::from_str(&build(&node, &s).unwrap()).unwrap();
        let inbounds = cfg["inbounds"].as_array().unwrap();
        assert!(inbounds.iter().all(|i| i["type"] != "tun"));
        assert_eq!(inbounds[0]["type"], "mixed");
        assert_eq!(inbounds[0]["listen"], "127.0.0.1");
        assert_eq!(inbounds[0]["listen_port"], 7890);
        assert_eq!(cfg["route"]["final"], "proxy");
        assert_eq!(cfg["outbounds"][0]["type"], "vless");
    }

    #[test]
    fn clash_api_is_local_and_secret() {
        let node = parse_vless(
            "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@a.b:443?security=tls&type=ws",
        )
        .unwrap();
        let cfg: Value =
            serde_json::from_str(&build(&node, &Settings::default()).unwrap()).unwrap();
        assert_eq!(
            cfg["experimental"]["clash_api"]["external_controller"],
            CLASH_ADDR
        );
        assert_eq!(cfg["experimental"]["clash_api"]["secret"], CLASH_SECRET);
    }

    #[test]
    fn ad_block_rule_is_emitted_and_toggleable() {
        let node = parse_vless(NODE).unwrap();
        let s = Settings {
            block_ads: true,
            ..Default::default()
        };
        let cfg: Value = serde_json::from_str(&build(&node, &s).unwrap()).unwrap();
        let rule = routes(&cfg)
            .into_iter()
            .find(|r| r["action"] == "reject" && r["domain_suffix"].is_array())
            .expect("ad rule missing");
        let domains = rule["domain_suffix"].as_array().unwrap();
        assert!(domains.iter().any(|d| d == "doubleclick.net"));
        assert!(domains.len() > 100, "ad list is too short");

        let off = built(NODE, "lan");
        assert!(
            !routes(&off).iter().any(|r| r["domain_suffix"]
                .as_array()
                .is_some_and(|d| d.iter().any(|v| v == "doubleclick.net"))),
            "ads must not be blocked when the toggle is off"
        );
    }

    #[test]
    fn ad_domains_are_unique() {
        let domains = ad_domains();
    let unique: std::collections::HashSet<&str> = domains.iter().copied().collect();
        assert_eq!(unique.len(), domains.len(), "duplicate ad domains");
        assert!(domains.iter().any(|d| d.contains("yandex")));
        assert!(domains.iter().any(|d| d.contains("taboola")));
    }

    #[test]
    fn tun_dns_uses_fakeip_but_direct_domains_keep_real_dns() {
        let node = parse_vless(NODE).unwrap();
        let s = Settings {
            direct_domains: vec!["example.com".into()],
            ..Default::default()
        };
        let cfg: Value = serde_json::from_str(&build(&node, &s).unwrap()).unwrap();
        let servers = cfg["dns"]["servers"].as_array().unwrap();
        assert!(servers
            .iter()
            .any(|s| s["tag"] == "fakeip" && s["type"] == "fakeip"));
        assert_eq!(cfg["dns"]["reverse_mapping"], true);
        let rules = cfg["dns"]["rules"].as_array().unwrap();
        let real = rules
            .iter()
            .position(|r| r["domain_suffix"] == json!(["example.com"]) && r["server"] == "doh")
            .expect("direct domain must bypass fake-ip");
        let fake = rules
            .iter()
            .position(|r| r["server"] == "fakeip")
            .expect("fake-ip rule missing");
        assert!(real < fake, "fake-ip rule must come after direct domains");
        assert_eq!(rules[fake]["rewrite_ttl"], 1);
    }

    #[test]
    fn dns_blocks_ads_and_ru_preset_uses_real_dns() {
        let node = parse_vless(NODE).unwrap();
        let s = Settings {
            routing: "ru".into(),
            block_ads: true,
            ..Default::default()
        };
        let cfg: Value = serde_json::from_str(&build(&node, &s).unwrap()).unwrap();
        let rules = cfg["dns"]["rules"].as_array().unwrap();
        assert!(rules.iter().any(|r| r["action"] == "predefined"
            && r["rcode"] == "NXDOMAIN"
            && r["domain_suffix"].is_array()));
        assert!(rules
            .iter()
            .any(|r| r["domain_suffix"] == json!(RU_DOMAINS) && r["server"] == "doh"));
        let off = built(NODE, "lan");
        let dr = off["dns"]["rules"].as_array().unwrap();
        assert!(!dr.iter().any(|r| r["action"] == "predefined"));
        assert!(!dr.iter().any(|r| r["domain_suffix"] == json!(RU_DOMAINS)));
    }

    #[test]
    fn proxy_mode_has_no_fakeip() {
        let node = parse_vless(NODE).unwrap();
        let s = Settings {
            proxy_mode: true,
            ..Default::default()
        };
        let cfg: Value = serde_json::from_str(&build(&node, &s).unwrap()).unwrap();
        assert!(cfg["dns"].get("rules").is_none());
        assert!(!cfg["dns"]["servers"]
            .as_array()
            .unwrap()
            .iter()
            .any(|s| s["type"] == "fakeip"));
    }

    fn built(node: &str, routing: &str) -> Value {
        let node = parse_vless(node).unwrap();
        let s = Settings {
            routing: routing.into(),
            block_ads: false,
            ..Default::default()
        };
        serde_json::from_str(&build(&node, &s).unwrap()).unwrap()
    }

    fn routes(cfg: &Value) -> Vec<&Value> {
        cfg["route"]["rules"].as_array().unwrap().iter().collect()
    }

    const NODE: &str =
        "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@a.b:443?security=tls&type=ws";

    #[test]
    fn global_routing_has_no_bypass_rules() {
        let cfg = built(NODE, "global");
        assert!(
            !routes(&cfg).iter().any(|r| (r["outbound"] == "direct"
                || r["domain_suffix"] == json!(RU_DOMAINS))
                && r["action"] == "route"),
            "global must not bypass"
        );
    }

    #[test]
    fn lan_routing_bypasses_private_only() {
        let cfg = built(NODE, "lan");
        assert!(routes(&cfg)
            .iter()
            .any(|r| r["ip_is_private"] == true && r["action"] == "route" && r["outbound"] == "direct"));
        assert!(!routes(&cfg)
            .iter()
            .any(|r| r["domain_suffix"] == json!(RU_DOMAINS)));
    }

    #[test]
    fn ru_routing_bypasses_russian_sites() {
        let cfg = built(NODE, "ru");
        assert!(routes(&cfg)
            .iter()
            .any(|r| r["domain_suffix"] == json!(RU_DOMAINS)));
    }

    #[test]
    fn ru_routing_uses_local_rule_sets_when_present() {
        let node = parse_vless(NODE).unwrap();
        let dir = std::env::temp_dir();
        let geosite = dir.join("vpn-test-geosite.srs");
        let geoip = dir.join("vpn-test-geoip.srs");
        std::fs::write(&geosite, b"test").unwrap();
        std::fs::write(&geoip, b"test").unwrap();
        let s = Settings {
            routing: "ru".into(),
            block_ads: false,
            geo_geosite: geosite.display().to_string(),
            geo_geoip: geoip.display().to_string(),
            ..Default::default()
        };
        let cfg: Value = serde_json::from_str(&build(&node, &s).unwrap()).unwrap();
        let sets = cfg["route"]["rule_set"].as_array().unwrap();
        assert_eq!(sets.len(), 2);
        assert_eq!(sets[0]["type"], "local");
        assert_eq!(sets[0]["format"], "binary");
        assert!(routes(&cfg)
            .iter()
            .any(|r| r["rule_set"] == json!(["geosite-ru", "geoip-ru"])));
        let _ = std::fs::remove_file(geosite);
        let _ = std::fs::remove_file(geoip);
    }

    #[test]
    fn missing_geo_files_fall_back_to_builtin() {
        let node = parse_vless(NODE).unwrap();
        let s = Settings {
            routing: "ru".into(),
            block_ads: false,
            geo_geosite: "C:/definitely/missing.srs".into(),
            geo_geoip: String::new(),
            ..Default::default()
        };
        let cfg: Value = serde_json::from_str(&build(&node, &s).unwrap()).unwrap();
        assert!(cfg["route"]["rule_set"].as_array().unwrap().is_empty());
        assert!(routes(&cfg)
            .iter()
            .any(|r| r["domain_suffix"] == json!(RU_DOMAINS)));
    }

    #[test]
    fn custom_routing_uses_user_lists() {
        let node = parse_vless(NODE).unwrap();
        let s = Settings {
            routing: "custom".into(),
            block_ads: false,
            direct_domains: vec!["example.com".into(), "  ".into()],
            direct_cidrs: vec!["10.0.0.0/8".into()],
            ..Default::default()
        };
        let cfg: Value = serde_json::from_str(&build(&node, &s).unwrap()).unwrap();
        let rules = routes(&cfg);
        assert!(rules.iter().any(|r| {
            r["domain_suffix"] == json!(["example.com"])
                && r["action"] == "route"
                && r["outbound"] == "direct"
        }));
        assert!(rules.iter().any(|r| {
            r["ip_cidr"] == json!(["10.0.0.0/8"])
                && r["action"] == "route"
                && r["outbound"] == "direct"
        }));
    }
}
