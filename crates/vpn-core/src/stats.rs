//! Live traffic counters and exit IP for the connection screen.
//!
//! sing-box exposes a Clash-compatible API on localhost. `uploadTotal`/
//! `downloadTotal` are cumulative byte counters; the UI wants a rate, so this
//! module keeps the previous sample and divides by the elapsed time. The exit
//! IP is fetched through the tunnel's own SOCKS inbound, so it shows what the
//! outside world sees, not the ISP address.

use std::sync::Mutex;
use std::time::{Duration, Instant};

use serde_json::Value;

use crate::config::{CLASH_ADDR, CLASH_SECRET};

/// One traffic sample: totals since engine start plus bytes/second since the
/// previous call.
#[derive(Debug, Clone, Copy, Default)]
pub struct Traffic {
    pub up_total: u64,
    pub down_total: u64,
    pub up_bps: u64,
    pub down_bps: u64,
}

static LAST: Mutex<Option<(u64, u64, Instant)>> = Mutex::new(None);

/// Forgets the previous sample. Called when the engine stops so the next
/// connection does not report a huge spike built from stale counters.
pub fn reset() {
    *LAST.lock().unwrap() = None;
}

/// Reads the Clash totals and derives a rate. The first call after a reset has
/// zero speed but already returns the totals.
pub async fn traffic() -> Result<Traffic, String> {
    let (up, down) = clash_totals().await?;
    let now = Instant::now();
    let mut guard = LAST.lock().unwrap();
    let (up_bps, down_bps) = match *guard {
        Some((prev_up, prev_down, prev_at)) => {
            let secs = now.duration_since(prev_at).as_secs_f64().max(0.2);
            // Counters restart from zero with a new engine process; drop the
            // negative delta instead of wrapping around.
            let du = up.saturating_sub(prev_up);
            let dd = down.saturating_sub(prev_down);
            (
                (du as f64 / secs).round() as u64,
                (dd as f64 / secs).round() as u64,
            )
        }
        None => (0, 0),
    };
    *guard = Some((up, down, now));
    Ok(Traffic {
        up_total: up,
        down_total: down,
        up_bps,
        down_bps,
    })
}

async fn clash_totals() -> Result<(u64, u64), String> {
    let client = reqwest::Client::builder()
        .no_proxy()
        .timeout(Duration::from_secs(2))
        .build()
        .map_err(|e| e.to_string())?;
    let body = client
        .get(format!("http://{CLASH_ADDR}/connections"))
        .bearer_auth(CLASH_SECRET)
        .send()
        .await
        .map_err(|e| e.to_string())?
        .text()
        .await
        .map_err(|e| e.to_string())?;
    let value: Value = serde_json::from_str(&body).map_err(|e| e.to_string())?;
    let up = value
        .get("uploadTotal")
        .and_then(Value::as_u64)
        .ok_or("no uploadTotal")?;
    let down = value
        .get("downloadTotal")
        .and_then(Value::as_u64)
        .ok_or("no downloadTotal")?;
    Ok((up, down))
}

/// Downloads a fixed payload through the tunnel and returns the achieved
/// throughput in megabits per second. Used by the "test speed" action so the
/// app can rank servers by measured speed, not only by latency.
pub async fn speed_test() -> Result<f64, String> {
    let proxy = reqwest::Proxy::all(format!(
        "socks5h://127.0.0.1:{}",
        crate::health::SOCKS_PORT
    ))
    .map_err(|e| e.to_string())?;
    let client = reqwest::Client::builder()
        .proxy(proxy)
        .no_proxy()
        .timeout(Duration::from_secs(30))
        .build()
        .map_err(|e| e.to_string())?;
    let started = Instant::now();
    let body = client
        .get("https://speed.cloudflare.com/__down?bytes=4000000")
        .send()
        .await
        .map_err(|e| e.to_string())?
        .error_for_status()
        .map_err(|e| e.to_string())?
        .bytes()
        .await
        .map_err(|e| e.to_string())?;
    let secs = started.elapsed().as_secs_f64();
    if body.len() < 64 * 1024 {
        return Err("speed test returned too little data".into());
    }
    if secs <= 0.01 {
        return Err("speed test finished too fast".into());
    }
    Ok((body.len() as f64 * 8.0 / secs / 1_000_000.0 * 100.0).round() / 100.0)
}

/// Public IP as seen through the tunnel. Uses the loopback SOCKS inbound that
/// both TUN and proxy configs expose, so it reflects the exit node even in
/// proxy mode where the OS is not routed by us.
pub async fn external_ip() -> Result<String, String> {
    let proxy = reqwest::Proxy::all(format!(
        "socks5h://127.0.0.1:{}",
        crate::health::SOCKS_PORT
    ))
    .map_err(|e| e.to_string())?;
    let client = reqwest::Client::builder()
        .proxy(proxy)
        .timeout(Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;
    let body = client
        .get("https://1.1.1.1/cdn-cgi/trace")
        .send()
        .await
        .map_err(|e| e.to_string())?
        .text()
        .await
        .map_err(|e| e.to_string())?;
    body.lines()
        .find_map(|line| line.strip_prefix("ip="))
        .map(|ip| ip.trim().to_string())
        .filter(|ip| !ip.is_empty())
        .ok_or_else(|| "no ip in trace response".to_string())
}
