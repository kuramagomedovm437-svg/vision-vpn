//! Windows kill switch (defense in depth).
//!
//! This creates explicit Windows Firewall block rules for outbound traffic and
//! allow rules for the engine binary + loopback. It is intentionally a separate
//! step: a production build replaces these rules with WFP filters
//! (FWPM_LAYER_ALE_AUTH_CONNECT_V4) so the switch cannot be bypassed by a
//! firewall profile change.
//!
//! Android's kill switch is `VpnService.Builder.setBlocking(true)` in
//! VlessVpnService plus keeping the interface established while reconnecting.

use std::io;
use std::process::Command;

const GROUP: &str = "VPNClient";

#[cfg(windows)]
fn netsh(args: &[&str]) -> io::Result<()> {
    let out = Command::new("netsh").args(args).output()?;
    if out.status.success() {
        Ok(())
    } else {
        Err(io::Error::new(
            io::ErrorKind::Other,
            String::from_utf8_lossy(&out.stderr).trim().to_string(),
        ))
    }
}

#[cfg(windows)]
fn rule(name: &str, extra: &[&str]) -> io::Result<()> {
    let full = format!("{GROUP}-{name}");
    let mut args = vec![
        "advfirewall",
        "firewall",
        "add",
        "rule",
        "name",
        full.as_str(),
        "dir",
        "out",
        "profile",
        "any",
        "enable",
        "yes",
    ];
    args.extend_from_slice(extra);
    netsh(&args)
}

/// Block all outbound traffic, then allow loopback and the engine process.
/// Must run elevated. Call after the tunnel is up, before removing on stop.
#[cfg(windows)]
pub fn enable(engine_exe: &str) -> io::Result<()> {
    disable()?;
    rule("BlockAll", &["action", "block"])?;
    rule(
        "AllowLoopback",
        &["action", "allow", "remoteip", "127.0.0.1,::1"],
    )?;
    rule("AllowEngine", &["action", "allow", "program", engine_exe])?;
    Ok(())
}

#[cfg(windows)]
pub fn disable() -> io::Result<()> {
    for suffix in ["BlockAll", "AllowLoopback", "AllowEngine"] {
        let name = format!("{GROUP}-{suffix}");
        let _ = netsh(&[
            "advfirewall",
            "firewall",
            "delete",
            "rule",
            "name",
            name.as_str(),
        ]);
    }
    Ok(())
}

#[cfg(not(windows))]
pub fn enable(_engine_exe: &str) -> io::Result<()> {
    Err(io::Error::new(
        io::ErrorKind::Unsupported,
        "kill switch is implemented for Windows and Android VpnService only",
    ))
}

#[cfg(not(windows))]
pub fn disable() -> io::Result<()> {
    Ok(())
}
