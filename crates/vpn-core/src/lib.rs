pub mod config;
pub mod engine;
pub mod health;
pub mod netfw;
pub mod ping;
pub mod reconnect;
pub mod secret;
pub mod stats;
pub mod sub;
pub mod vless;

/// Installs the rustls crypto provider exactly once. Call from FFI init.
///
/// `ring` is deprecated upstream in favour of `aws-lc-rs` (post-quantum), but
/// aws-lc-rs needs cmake/perl in every Android cross build; ring cross-compiles
/// with the NDK clang only. Revisit when aws-lc-rs Android builds are trivial.
#[allow(deprecated)]
pub fn init() {
    let _ = rustls::crypto::ring::default_provider().install_default();
}
