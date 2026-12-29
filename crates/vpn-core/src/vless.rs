use std::collections::HashMap;

use serde::{Deserialize, Serialize};
use thiserror::Error;
use url::Url;

#[derive(Debug, Error)]
pub enum ParseError {
    #[error("scheme is not vless://")]
    Scheme,
    #[error("invalid uri: {0}")]
    Url(#[from] url::ParseError),
    #[error("invalid uuid")]
    Uuid,
    #[error("missing host")]
    Host,
    #[error("missing port")]
    Port,
    #[error("unsupported security: {0}")]
    Security(String),
    #[error("reality without pbk")]
    RealityKey,
    #[error("unsupported transport: {0}")]
    Transport(String),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum Security {
    None,
    Tls,
    Reality,
}

impl Security {
    pub fn as_str(self) -> &'static str {
        match self {
            Security::None => "none",
            Security::Tls => "tls",
            Security::Reality => "reality",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TransportKind {
    Tcp,
    Ws,
    Grpc,
    Http,
    Quic,
}

impl TransportKind {
    pub fn as_str(self) -> &'static str {
        match self {
            TransportKind::Tcp => "tcp",
            TransportKind::Ws => "ws",
            TransportKind::Grpc => "grpc",
            TransportKind::Http => "http",
            TransportKind::Quic => "quic",
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VlessNode {
    pub name: String,
    pub id: String,
    pub address: String,
    pub port: u16,
    pub encryption: String,
    pub flow: Option<String>,
    pub security: Security,
    pub sni: Option<String>,
    pub alpn: Vec<String>,
    pub fingerprint: Option<String>,
    pub reality_public_key: Option<String>,
    pub reality_short_id: Option<String>,
    pub reality_spider_x: Option<String>,
    pub allow_insecure: bool,
    pub transport: TransportKind,
    pub path: Option<String>,
    pub host: Option<String>,
    pub service_name: Option<String>,
    pub raw_uri: String,
}

fn is_uuid(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 36
        && [8, 13, 18, 23].iter().all(|&i| b[i] == b'-')
        && b.iter()
            .enumerate()
            .all(|(i, c)| [8, 13, 18, 23].contains(&i) || c.is_ascii_hexdigit())
}

pub fn parse_vless(uri: &str) -> Result<VlessNode, ParseError> {
    let url = Url::parse(uri.trim())?;
    if url.scheme() != "vless" {
        return Err(ParseError::Scheme);
    }

    let id = url.username().to_ascii_lowercase();
    if !is_uuid(&id) {
        return Err(ParseError::Uuid);
    }
    let address = url.host_str().ok_or(ParseError::Host)?.to_string();
    let port = url.port().ok_or(ParseError::Port)?;

    let q: HashMap<String, String> = url.query_pairs().into_owned().collect();
    let get = |k: &str| q.get(k).map(String::as_str).filter(|v| !v.is_empty());

    let security = match get("security").unwrap_or("none") {
        "none" => Security::None,
        "tls" | "xtls" => Security::Tls,
        "reality" => Security::Reality,
        other => return Err(ParseError::Security(other.into())),
    };

    let reality_public_key = get("pbk").map(str::to_string);
    if security == Security::Reality && reality_public_key.is_none() {
        return Err(ParseError::RealityKey);
    }

    let transport = match get("type").unwrap_or("tcp") {
        "tcp" | "raw" => TransportKind::Tcp,
        // httpupgrade shares ws path/host semantics for our config purposes
        "ws" | "httpupgrade" => TransportKind::Ws,
        "grpc" => TransportKind::Grpc,
        "http" | "h2" => TransportKind::Http,
        "quic" => TransportKind::Quic,
        other => return Err(ParseError::Transport(other.into())),
    };

    let alpn = get("alpn")
        .map(|v| {
            v.split(',')
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty())
                .collect()
        })
        .unwrap_or_default();

    let name = url
        .fragment()
        .map(|f| {
            percent_encoding::percent_decode_str(f)
                .decode_utf8_lossy()
                .to_string()
        })
        .filter(|f| !f.is_empty())
        .unwrap_or_else(|| format!("{address}:{port}"));

    Ok(VlessNode {
        name,
        id,
        address,
        port,
        encryption: get("encryption").unwrap_or("none").to_string(),
        flow: get("flow").map(str::to_string),
        security,
        sni: get("sni").or_else(|| get("peer")).map(str::to_string),
        alpn,
        fingerprint: get("fp").map(str::to_string),
        reality_public_key,
        reality_short_id: get("sid").map(str::to_string),
        reality_spider_x: get("spx").map(str::to_string),
        allow_insecure: matches!(get("allowInsecure"), Some("1") | Some("true")),
        transport,
        path: get("path").map(str::to_string),
        host: get("host").map(str::to_string),
        service_name: get("serviceName").map(str::to_string),
        raw_uri: uri.trim().to_string(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_reality_vision_grpc() {
        let uri = "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@example.com:443\
                   ?encryption=none&security=reality&sni=www.microsoft.com&fp=chrome\
                   &pbk=Z84J2IelR9cUNhR8VQ0gW7kQn3n0r2c1lQ&sid=6ba85179e30d4fc2\
                   &type=grpc&serviceName=grpcsvc&flow=xtls-rprx-vision#Tokyo%20%231";
        let n = parse_vless(uri).unwrap();
        assert_eq!(n.port, 443);
        assert_eq!(n.security, Security::Reality);
        assert_eq!(n.transport, TransportKind::Grpc);
        assert_eq!(n.service_name.as_deref(), Some("grpcsvc"));
        assert_eq!(n.flow.as_deref(), Some("xtls-rprx-vision"));
        assert_eq!(n.name, "Tokyo #1");
    }

    #[test]
    fn parses_ws_tls_leading_slash_path() {
        let uri = "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@1.2.3.4:8443\
                   ?security=tls&sni=cdn.example.com&type=ws&path=%2Fws%3Fed%3D2048&host=cdn.example.com\
                   &alpn=h2,http/1.1#WS";
        let n = parse_vless(uri).unwrap();
        assert_eq!(n.transport, TransportKind::Ws);
        assert_eq!(n.path.as_deref(), Some("/ws?ed=2048"));
        assert_eq!(n.alpn, vec!["h2", "http/1.1"]);
        assert_eq!(n.security, Security::Tls);
    }

    #[test]
    fn rejects_bad_uuid() {
        assert!(matches!(
            parse_vless("vless://nope@example.com:443?security=tls"),
            Err(ParseError::Uuid)
        ));
    }

    #[test]
    fn rejects_reality_without_key() {
        assert!(matches!(
            parse_vless("vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@a.b:443?security=reality"),
            Err(ParseError::RealityKey)
        ));
    }
}
