use std::time::Duration;

use base64::engine::general_purpose::{STANDARD, STANDARD_NO_PAD, URL_SAFE, URL_SAFE_NO_PAD};
use base64::Engine;
use thiserror::Error;

use crate::vless::{parse_vless, VlessNode};

const UA: &str = "vpn-client/0.1 (sing-box compatible)";

#[derive(Debug, Error)]
pub enum SubError {
    #[error("http: {0}")]
    Http(#[from] reqwest::Error),
    #[error("subscription contains no usable vless:// nodes")]
    Empty,
}

#[derive(Debug, Default)]
pub struct Parsed {
    pub nodes: Vec<VlessNode>,
    pub skipped: usize,
    pub first_error: Option<String>,
}

pub fn decode_base64(text: &str) -> Option<String> {
    let compact: String = text.chars().filter(|c| !c.is_whitespace()).collect();
    for engine in [&STANDARD, &STANDARD_NO_PAD, &URL_SAFE, &URL_SAFE_NO_PAD] {
        if let Ok(bytes) = engine.decode(&compact) {
            if let Ok(s) = String::from_utf8(bytes) {
                if s.contains("://") {
                    return Some(s);
                }
            }
        }
    }
    None
}

pub fn parse_text(text: &str) -> Parsed {
    let body = if text.contains("://") {
        text.to_string()
    } else {
        decode_base64(text).unwrap_or_else(|| text.to_string())
    };

    let mut out = Parsed::default();
    for line in body.lines() {
        let line = line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        if !line.starts_with("vless://") {
            out.skipped += 1;
            continue;
        }
        match parse_vless(line) {
            Ok(node) => out.nodes.push(node),
            Err(e) => {
                out.skipped += 1;
                out.first_error.get_or_insert_with(|| e.to_string());
            }
        }
    }
    out
}

pub async fn fetch(url: &str, timeout: Duration) -> Result<Parsed, SubError> {
    let client = reqwest::Client::builder()
        .user_agent(UA)
        .timeout(timeout)
        .connect_timeout(Duration::from_secs(10))
        .build()?;

    let resp = client.get(url).send().await?.error_for_status()?;
    let text = resp.text().await?;
    let parsed = parse_text(&text);

    if parsed.nodes.is_empty() {
        return Err(SubError::Empty);
    }
    Ok(parsed)
}

#[cfg(test)]
mod tests {
    use super::*;

    const LINK: &str =
        "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@a.b:443?security=tls&sni=a.b#n1\n\
                        vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@c.d:8443?security=none#n2\n";

    #[test]
    fn parses_plain_and_base64_bodies() {
        assert_eq!(parse_text(LINK).nodes.len(), 2);
        let encoded = STANDARD.encode(LINK);
        assert_eq!(parse_text(&encoded).nodes.len(), 2);
        let encoded_url = URL_SAFE_NO_PAD.encode(LINK);
        assert_eq!(parse_text(&encoded_url).nodes.len(), 2);
    }

    #[test]
    fn counts_skipped_lines() {
        let body = format!("{LINK}ss://not-supported\n");
        let parsed = parse_text(&body);
        assert_eq!(parsed.nodes.len(), 2);
        assert_eq!(parsed.skipped, 1);
    }
}
