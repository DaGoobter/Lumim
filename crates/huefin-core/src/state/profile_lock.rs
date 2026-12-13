use sha2::{Digest, Sha256};

use crate::error::HuefinResult;
use crate::state::prefs::PrefsStore;

/// Per-profile 4-digit PIN lock matching Kotlin `ProfileLock.kt` (`sha256("huefin|$key|$pin")`).
pub struct ProfileLock;

impl ProfileLock {
    pub fn hash_pin(pin: &str, key: &str) -> String {
        let mut hasher = Sha256::new();
        hasher.update(format!("huefin|{key}|{pin}").as_bytes());
        hex::encode(hasher.finalize())
    }

    pub fn has_pin(prefs: &PrefsStore, key: &str) -> bool {
        prefs.string(&format!("pin.{key}")).is_some()
    }

    pub fn set_pin(prefs: &PrefsStore, pin: &str, key: &str) -> HuefinResult<()> {
        let digest = Self::hash_pin(pin, key);
        prefs.set_string(&format!("pin.{key}"), Some(&digest))
    }

    pub fn remove_pin(prefs: &PrefsStore, key: &str) -> HuefinResult<()> {
        prefs.set_string(&format!("pin.{key}"), None)
    }

    pub fn check_pin(prefs: &PrefsStore, pin: &str, key: &str) -> bool {
        match prefs.string(&format!("pin.{key}")) {
            Some(expected) => expected == Self::hash_pin(pin, key),
            None => true,
        }
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use super::*;
    use crate::storage::sqlite::SqliteStore;

    #[test]
    fn pin_hash_matches_kotlin_format_and_verifies() {
        let db = Arc::new(SqliteStore::open_in_memory().unwrap());
        let prefs = PrefsStore::new(db);
        let key = "srv1|user1";
        assert!(!ProfileLock::has_pin(&prefs, key));
        assert!(ProfileLock::check_pin(&prefs, "0000", key));

        ProfileLock::set_pin(&prefs, "1234", key).unwrap();
        assert!(ProfileLock::has_pin(&prefs, key));
        assert!(ProfileLock::check_pin(&prefs, "1234", key));
        assert!(!ProfileLock::check_pin(&prefs, "9999", key));

        ProfileLock::remove_pin(&prefs, key).unwrap();
        assert!(!ProfileLock::has_pin(&prefs, key));
    }
}
