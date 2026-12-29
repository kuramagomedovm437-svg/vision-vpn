//! DPAPI-backed secret storage (Windows) for subscription URLs and node UUIDs.
//!
//! Android should use Keystore via a platform channel; the trait-shaped API is
//! kept identical so the Dart layer does not change.

use base64::engine::general_purpose::STANDARD;
use base64::Engine;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum SecretError {
    #[error("dpapi: {0}")]
    Dpapi(String),
    #[error("encoding: {0}")]
    Encoding(String),
    #[error("secret storage is not implemented on this platform")]
    Unsupported,
}

pub fn protect(plain: &[u8]) -> Result<Vec<u8>, SecretError> {
    imp::protect(plain)
}

pub fn unprotect(blob: &[u8]) -> Result<Vec<u8>, SecretError> {
    imp::unprotect(blob)
}

pub fn protect_to_string(plain: &str) -> Result<String, SecretError> {
    Ok(STANDARD.encode(protect(plain.as_bytes())?))
}

pub fn unprotect_from_str(encoded: &str) -> Result<String, SecretError> {
    let blob = STANDARD
        .decode(encoded.trim())
        .map_err(|e| SecretError::Encoding(e.to_string()))?;
    let plain = unprotect(&blob)?;
    String::from_utf8(plain).map_err(|e| SecretError::Encoding(e.to_string()))
}

#[cfg(windows)]
mod imp {
    use std::ptr;

    use windows_sys::Win32::Foundation::{GetLastError, LocalFree};
    use windows_sys::Win32::Security::Cryptography::{
        CryptProtectData, CryptUnprotectData, CRYPTPROTECT_UI_FORBIDDEN, CRYPT_INTEGER_BLOB,
    };

    use super::SecretError;

    fn input_blob(data: &[u8]) -> CRYPT_INTEGER_BLOB {
        CRYPT_INTEGER_BLOB {
            cbData: data.len() as u32,
            pbData: data.as_ptr() as *mut u8,
        }
    }

    fn empty_blob() -> CRYPT_INTEGER_BLOB {
        CRYPT_INTEGER_BLOB {
            cbData: 0,
            pbData: ptr::null_mut(),
        }
    }

    fn take(out: CRYPT_INTEGER_BLOB) -> Vec<u8> {
        if out.pbData.is_null() {
            return Vec::new();
        }
        let bytes = unsafe { std::slice::from_raw_parts(out.pbData, out.cbData as usize) }.to_vec();
        unsafe {
            LocalFree(out.pbData as _);
        }
        bytes
    }

    pub fn protect(data: &[u8]) -> Result<Vec<u8>, SecretError> {
        let input = input_blob(data);
        let mut out = empty_blob();
        let ok = unsafe {
            CryptProtectData(
                &input,
                ptr::null(),
                ptr::null(),
                ptr::null(),
                ptr::null(),
                CRYPTPROTECT_UI_FORBIDDEN,
                &mut out,
            )
        };
        if ok == 0 {
            let code = unsafe { GetLastError() };
            return Err(SecretError::Dpapi(format!(
                "CryptProtectData failed: {code}"
            )));
        }
        Ok(take(out))
    }

    pub fn unprotect(blob: &[u8]) -> Result<Vec<u8>, SecretError> {
        let input = input_blob(blob);
        let mut out = empty_blob();
        let ok = unsafe {
            CryptUnprotectData(
                &input,
                ptr::null_mut(),
                ptr::null(),
                ptr::null(),
                ptr::null(),
                CRYPTPROTECT_UI_FORBIDDEN,
                &mut out,
            )
        };
        if ok == 0 {
            let code = unsafe { GetLastError() };
            return Err(SecretError::Dpapi(format!(
                "CryptUnprotectData failed: {code}"
            )));
        }
        Ok(take(out))
    }
}

#[cfg(not(windows))]
mod imp {
    use super::SecretError;

    pub fn protect(_data: &[u8]) -> Result<Vec<u8>, SecretError> {
        Err(SecretError::Unsupported)
    }

    pub fn unprotect(_blob: &[u8]) -> Result<Vec<u8>, SecretError> {
        Err(SecretError::Unsupported)
    }
}

#[cfg(all(test, windows))]
mod tests {
    use super::*;

    #[test]
    fn dpapi_roundtrip() {
        let secret = "vless://8f3a1f5e-6a1b-4c2d-9e8f-1234567890ab@example.com:443#test";
        let sealed = protect_to_string(secret).unwrap();
        assert!(!sealed.contains("vless"));
        assert_eq!(unprotect_from_str(&sealed).unwrap(), secret);
    }

    #[test]
    fn corrupted_blob_fails() {
        assert!(unprotect_from_str("bm90LWEtYmxvYg==").is_err());
    }
}
