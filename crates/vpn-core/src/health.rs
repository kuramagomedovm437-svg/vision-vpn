//! End-to-end health probe through the tunnel.
//!
//! The engine exposes a loopback SOCKS inbound (`health-in`). A request through
//! it exercises the whole path: TUN/socket -> route -> VLESS -> server -> DNS ->
//! internet. A direct TCP probe to the node cannot detect a dead tunnel.

use std::sync::{Arc, Once};
use std::time::Duration;

use rustls::pki_types::ServerName;
use rustls::{ClientConfig, RootCertStore};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio_rustls::TlsConnector;

/// Must match the `health-in` inbound in `config::build`.
pub const SOCKS_PORT: u16 = 2081;

const PROBE_HOST: &str = "www.gstatic.com";
const PROBE_PATH: &str = "/generate_204";

static PROVIDER: Once = Once::new();

/// True when an HTTPS request over the tunnel returns HTTP 204/200.
pub async fn probe(timeout: Duration) -> bool {
    matches!(
        tokio::time::timeout(timeout, inner()).await,
        Ok(Ok(true))
    )
}

async fn inner() -> Result<bool, std::io::Error> {
    let mut stream = TcpStream::connect(("127.0.0.1", SOCKS_PORT)).await?;
    let _ = stream.set_nodelay(true);

    // SOCKS5 greeting: no authentication.
    stream.write_all(&[0x05, 0x01, 0x00]).await?;
    let mut greet = [0u8; 2];
    stream.read_exact(&mut greet).await?;
    if greet != [0x05, 0x00] {
        return Ok(false);
    }

    // CONNECT www.gstatic.com:443
    let host = PROBE_HOST.as_bytes();
    let mut request = Vec::with_capacity(7 + host.len());
    request.extend_from_slice(&[0x05, 0x01, 0x00, 0x03, host.len() as u8]);
    request.extend_from_slice(host);
    request.extend_from_slice(&443u16.to_be_bytes());
    stream.write_all(&request).await?;

    let mut head = [0u8; 4];
    stream.read_exact(&mut head).await?;
    if head[0] != 0x05 || head[1] != 0x00 {
        return Ok(false);
    }
    let skip = match head[3] {
        0x01 => 4 + 2,
        0x03 => {
            let mut len = [0u8; 1];
            stream.read_exact(&mut len).await?;
            len[0] as usize + 2
        }
        0x04 => 16 + 2,
        _ => return Ok(false),
    };
    let mut discard = vec![0u8; skip];
    stream.read_exact(&mut discard).await?;

    PROVIDER.call_once(|| {
        #[allow(deprecated)]
        let _ = rustls::crypto::ring::default_provider().install_default();
    });

    let server_name = ServerName::try_from(PROBE_HOST)
        .map_err(|_| std::io::Error::new(std::io::ErrorKind::InvalidInput, "bad SNI"))?;
    let tls = TlsConnector::from(client_config()).connect(server_name, stream);
    let mut tls = tls.await?;

    let req = format!(
        "GET {PROBE_PATH} HTTP/1.1\r\nHost: {PROBE_HOST}\r\nConnection: close\r\n\r\n"
    );
    tls.write_all(req.as_bytes()).await?;

    let mut buf = [0u8; 16];
    let n = tls.read(&mut buf).await?;
    let line = String::from_utf8_lossy(&buf[..n]);
    Ok(line.starts_with("HTTP/1.1 204") || line.starts_with("HTTP/1.1 200"))
}

fn client_config() -> Arc<ClientConfig> {
    let roots = RootCertStore::from_iter(webpki_roots::TLS_SERVER_ROOTS.iter().cloned());
    let mut cfg = ClientConfig::builder()
        .with_root_certificates(roots)
        .with_no_client_auth();
    cfg.alpn_protocols = vec![b"http/1.1".to_vec()];
    Arc::new(cfg)
}
