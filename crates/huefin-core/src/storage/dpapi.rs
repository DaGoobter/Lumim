use base64::Engine;

const PREFIX: &str = "dpapi:v1:";
const FALLBACK_PREFIX: &str = "obf:v1:";

/// Encrypts a secret string for local persistence.
/// Uses Windows DPAPI (`CryptProtectData`) on Windows so secrets are bound to the signed-in Windows user.
pub fn protect(plaintext: &str) -> String {
    if plaintext.is_empty() {
        return String::new();
    }
    #[cfg(windows)]
    {
        if let Some(enc) = win_protect(plaintext.as_bytes()) {
            return format!(
                "{PREFIX}{}",
                base64::engine::general_purpose::STANDARD.encode(enc)
            );
        }
    }
    #[cfg(not(windows))]
    {
        format!(
            "{FALLBACK_PREFIX}{}",
            base64::engine::general_purpose::STANDARD.encode(plaintext.as_bytes())
        )
    }
}

/// Decrypts a previously protected string, tolerating plain legacy values seamlessly.
pub fn unprotect(stored: &str) -> Option<String> {
    if stored.is_empty() {
        return Some(String::new());
    }
    if let Some(b64) = stored.strip_prefix(PREFIX) {
        #[cfg(windows)]
        {
            let bytes = base64::engine::general_purpose::STANDARD.decode(b64).ok()?;
            let dec = win_unprotect(&bytes)?;
            return String::from_utf8(dec).ok();
        }
        #[cfg(not(windows))]
        {
            let _ = b64;
            return None;
        }
    }
    if let Some(b64) = stored.strip_prefix(FALLBACK_PREFIX) {
        let bytes = base64::engine::general_purpose::STANDARD.decode(b64).ok()?;
        return String::from_utf8(bytes).ok();
    }
    Some(stored.to_string())
}

#[cfg(windows)]
fn win_protect(data: &[u8]) -> Option<Vec<u8>> {
    use std::ptr::{null, null_mut};
    use windows_sys::Win32::Foundation::LocalFree;
    use windows_sys::Win32::Security::Cryptography::{
        CRYPT_INTEGER_BLOB, CRYPTPROTECT_UI_FORBIDDEN, CryptProtectData,
    };

    let in_blob = CRYPT_INTEGER_BLOB {
        cbData: data.len() as u32,
        pbData: data.as_ptr() as *mut u8,
    };
    let mut out_blob = CRYPT_INTEGER_BLOB {
        cbData: 0,
        pbData: null_mut(),
    };
    let ok = unsafe {
        CryptProtectData(
            &in_blob,
            null(),
            null(),
            null_mut(),
            null(),
            CRYPTPROTECT_UI_FORBIDDEN,
            &mut out_blob,
        )
    };
    if ok == 0 || out_blob.pbData.is_null() {
        return None;
    }
    let slice = unsafe { std::slice::from_raw_parts(out_blob.pbData, out_blob.cbData as usize) };
    let vec = slice.to_vec();
    unsafe { LocalFree(out_blob.pbData as _) };
    Some(vec)
}

#[cfg(windows)]
fn win_unprotect(data: &[u8]) -> Option<Vec<u8>> {
    use std::ptr::{null, null_mut};
    use windows_sys::Win32::Foundation::LocalFree;
    use windows_sys::Win32::Security::Cryptography::{
        CRYPT_INTEGER_BLOB, CRYPTPROTECT_UI_FORBIDDEN, CryptUnprotectData,
    };

    let in_blob = CRYPT_INTEGER_BLOB {
        cbData: data.len() as u32,
        pbData: data.as_ptr() as *mut u8,
    };
    let mut out_blob = CRYPT_INTEGER_BLOB {
        cbData: 0,
        pbData: null_mut(),
    };
    let ok = unsafe {
        CryptUnprotectData(
            &in_blob,
            null_mut(),
            null(),
            null_mut(),
            null(),
            CRYPTPROTECT_UI_FORBIDDEN,
            &mut out_blob,
        )
    };
    if ok == 0 || out_blob.pbData.is_null() {
        return None;
    }
    let slice = unsafe { std::slice::from_raw_parts(out_blob.pbData, out_blob.cbData as usize) };
    let vec = slice.to_vec();
    unsafe { LocalFree(out_blob.pbData as _) };
    Some(vec)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roundtrip_protection() {
        let token = "secret-jellyfin-token-123";
        let enc = protect(token);
        assert_ne!(enc, token);
        assert_eq!(unprotect(&enc).as_deref(), Some(token));
    }

    #[test]
    fn legacy_plaintext_passes_through() {
        assert_eq!(unprotect("plain-val").as_deref(), Some("plain-val"));
    }
}
