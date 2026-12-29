use std::sync::{Arc, Once};
use std::time::{Duration, Instant};

use rustls::pki_types::ServerName;
use rustls::{ClientConfig, RootCertStore};
use serde::Serialize;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio_rustls::TlsConnector;

use crate::vless::{Security, VlessNode};

static PROVIDER: Once = Once::new();

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mode {
    /// Plain TCP connect, the cheapest and most forgiving check.
    Tcp,
    /// TCP + TLS handshake (default): shows how long a real session needs.
    Tls,
    /// TLS handshake + one HTTP HEAD request; closest to page load latency.
    Http,
}

impl Mode {
    pub fn parse(value: &str) -> Mode {
        match value.trim().to_ascii_lowercase().as_str() {
            "tcp" => Mode::Tcp,
            "http" | "https" => Mode::Http,
            _ => Mode::Tls,
        }
    }
}

#[derive(Debug, Clone, Copy, Serialize)]
pub struct Probe {
    pub tcp_ms: Option<u64>,
    pub tls_ms: Option<u64>,
    pub http_ms: Option<u64>,
}

/// TCP RTT, then TLS handshake RTT. For REALITY the certificate belongs to the
/// steal-target, so this measures reachability + handshake cost, not validity.
pub async fn probe(node: &VlessNode, timeout: Duration) -> Probe {
    probe_with(node, timeout, Mode::Tls).await
}

/// Same probe with a selectable depth: TCP only, TLS handshake, or a full
/// HEAD request over TLS (the "URL test" style check other clients offer).
pub async fn probe_with(node: &VlessNode, timeout: Duration, mode: Mode) -> Probe {
    let Some((stream, tcp_ms)) = connect(node, timeout).await else {
        return Probe {
            tcp_ms: None,
            tls_ms: None,
            http_ms: None,
        };
    };
    if node.security == Security::None || mode == Mode::Tcp {
        return Probe {
            tcp_ms: Some(tcp_ms),
            tls_ms: None,
            http_ms: None,
        };
    }

    PROVIDER.call_once(|| {
        #[allow(deprecated)]
        let _ = rustls::crypto::ring::default_provider().install_default();
    });

    let sni = node.sni.clone().unwrap_or_else(|| node.address.clone());
    let Ok(server_name) = ServerName::try_from(sni.clone()) else {
        return Probe {
            tcp_ms: Some(tcp_ms),
            tls_ms: None,
            http_ms: None,
        };
    };

    let started = Instant::now();
    let connect = TlsConnector::from(client_config(&node.alpn)).connect(server_name, stream);
    let Ok(Ok(mut tls)) = tokio::time::timeout(timeout, connect).await else {
        return Probe {
            tcp_ms: Some(tcp_ms),
            tls_ms: None,
            http_ms: None,
        };
    };
    let tls_ms = started.elapsed().as_millis() as u64;
    if mode == Mode::Tls {
        return Probe {
            tcp_ms: Some(tcp_ms),
            tls_ms: Some(tls_ms),
            http_ms: None,
        };
    }

    // HEAD to the root of the SNI host: a server that answers proves the path
    // end to end, and the time to first byte is what the user actually feels.
    let request = format!(
        "HEAD / HTTP/1.1\r\nHost: {sni}\r\nUser-Agent: VisionClient\r\nAccept: */*\r\nConnection: close\r\n\r\n"
    );
    let http_started = Instant::now();
    let mut buf = [0u8; 32];
    let http_ms = match tokio::time::timeout(timeout, async {
        tls.write_all(request.as_bytes()).await?;
        tls.flush().await?;
        tls.read(&mut buf).await
    })
    .await
    {
        Ok(Ok(n)) if n > 0 => Some(http_started.elapsed().as_millis() as u64),
        _ => None,
    };

    Probe {
        tcp_ms: Some(tcp_ms),
        tls_ms: Some(tls_ms),
        http_ms,
    }
}

async fn connect(node: &VlessNode, timeout: Duration) -> Option<(TcpStream, u64)> {
    let addrs = tokio::time::timeout(
        timeout,
        tokio::net::lookup_host((node.address.as_str(), node.port)),
    )
    .await
    .ok()?
    .ok()?;

    for addr in addrs {
        let started = Instant::now();
        if let Ok(Ok(stream)) = tokio::time::timeout(timeout, TcpStream::connect(addr)).await {
            let _ = stream.set_nodelay(true);
            return Some((stream, started.elapsed().as_millis() as u64));
        }
    }
    None
}

fn client_config(alpn: &[String]) -> Arc<ClientConfig> {
    let roots = RootCertStore::from_iter(webpki_roots::TLS_SERVER_ROOTS.iter().cloned());
    let mut cfg = ClientConfig::builder()
        .with_root_certificates(roots)
        .with_no_client_auth();
    cfg.alpn_protocols = if alpn.is_empty() {
        vec![b"h2".to_vec(), b"http/1.1".to_vec()]
    } else {
        alpn.iter().map(|p| p.as_bytes().to_vec()).collect()
    };
    Arc::new(cfg)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::vless::parse_vless;

    #[tokio::test]
    async fn unreachable_host_times_out_cleanly() {
        let node =
            parse_vless("vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@127.0.0.1:1?security=none")
                .unwrap();
        let p = probe(&node, Duration::from_millis(300)).await;
        assert!(p.tcp_ms.is_none());
        assert!(p.tls_ms.is_none());
        assert!(p.http_ms.is_none());
    }

    #[test]
    fn ping_modes_parse() {
        assert_eq!(Mode::parse("tcp"), Mode::Tcp);
        assert_eq!(Mode::parse("HTTP"), Mode::Http);
        assert_eq!(Mode::parse("tls"), Mode::Tls);
        assert_eq!(Mode::parse("nonsense"), Mode::Tls);
    }

    /// Network check, run manually: `cargo test -p vpn-core -- --ignored live_http`.
    #[tokio::test]
    #[ignore]
    async fn live_http_probe_measures_layers() {
        let node = parse_vless(
            "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@example.com:443?security=tls&sni=example.com",
        )
        .unwrap();
        let http = probe_with(&node, Duration::from_secs(8), Mode::Http).await;
        let tcp = probe_with(&node, Duration::from_secs(8), Mode::Tcp).await;
        println!("http={http:?} tcp={tcp:?}");
        assert!(tcp.tcp_ms.is_some(), "tcp probe failed");
        assert!(http.tls_ms.is_some(), "tls probe failed");
        assert!(http.http_ms.is_some(), "http probe failed");
        assert!(tcp.tls_ms.is_none() && tcp.http_ms.is_none());
    }
}
