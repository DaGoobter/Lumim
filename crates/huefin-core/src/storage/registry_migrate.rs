use std::collections::BTreeMap;
use std::path::Path;

use tracing::info;

use crate::error::HuefinResult;
use crate::storage::paths::AppPaths;
use crate::storage::sqlite::SqliteStore;

const MIGRATION_MARKER: &str = "legacy_kotlin_migrated_v1";
const SPLIT_MARKER: &str = "\u{0001}split";

/// Decodes Java `WindowsPreferences` escaped key/value names (`/X` -> uppercase X, `//` -> `/`).
/// Java's WindowsPreferences encodes uppercase letters as `/A` and `/` as `//`.
pub fn decode_java_pref_name(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let mut chars = raw.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '/' {
            match chars.peek().copied() {
                Some('/') => {
                    out.push('/');
                    chars.next();
                }
                Some(next) if next.is_ascii_lowercase() || next.is_ascii_uppercase() => {
                    out.push(next.to_ascii_uppercase());
                    chars.next();
                }
                Some(next) => {
                    out.push(next);
                    chars.next();
                }
                None => {}
            }
        } else {
            out.push(c);
        }
    }
    out
}

/// Reassembles multi-part split values written by Kotlin `Prefs.kt` (`\u0001split`, `key.parts`, `key.0..N`).
pub fn assemble_pref_map(raw_entries: &BTreeMap<String, String>) -> BTreeMap<String, String> {
    let mut result = BTreeMap::new();
    for (k, v) in raw_entries {
        if k.ends_with(".parts") {
            continue;
        }
        // Check if this key is part of a split series (`base.0`, etc.)
        if let Some((base, suffix)) = k.rsplit_once('.')
            && suffix.chars().all(|c| c.is_ascii_digit())
            && raw_entries.get(base).map(|s| s.as_str()) == Some(SPLIT_MARKER)
        {
            continue;
        }
        if v == SPLIT_MARKER {
            let count = raw_entries
                .get(&format!("{k}.parts"))
                .and_then(|s| s.parse::<usize>().ok())
                .unwrap_or(0);
            let mut joined = String::new();
            for i in 0..count {
                if let Some(chunk) = raw_entries.get(&format!("{k}.{i}")) {
                    joined.push_str(chunk);
                }
            }
            result.insert(k.clone(), joined);
        } else {
            result.insert(k.clone(), v.clone());
        }
    }
    result
}

/// Performs a one-time read-only migration from legacy Kotlin desktop settings (`HKCU\Software\JavaSoft\Prefs\huefin`
/// and `%USERPROFILE%\.huefin\downloads.json`) without modifying any legacy data so users can roll back safely.
pub fn run_one_time_migration(db: &SqliteStore, paths: &AppPaths) -> HuefinResult<bool> {
    if db.get_meta(MIGRATION_MARKER)?.is_some() {
        return Ok(false);
    }

    let mut migrated_anything = false;

    #[cfg(windows)]
    {
        if let Some(entries) = read_windows_javasoft_huefin() {
            let assembled = assemble_pref_map(&entries);
            for (k, v) in assembled {
                if is_secret_key(&k) {
                    db.set_secret(&k, Some(&v))?;
                } else {
                    db.set_pref(&k, Some(&v))?;
                }
                migrated_anything = true;
            }
        }
    }

    if let Some(legacy_dir) = AppPaths::legacy_home_dir() {
        let legacy_dl = legacy_dir.join("downloads.json");
        if legacy_dl.exists() && migrate_legacy_downloads(db, &legacy_dl).is_ok() {
            migrated_anything = true;
        }
    }

    let _ = paths;
    db.set_meta(MIGRATION_MARKER, "1")?;
    if migrated_anything {
        info!("One-time migration from legacy Huefin desktop completed (read-only).");
    }
    Ok(migrated_anything)
}

pub fn is_secret_key(key: &str) -> bool {
    key == "session"
        || key == "accounts"
        || key.starts_with("seerr.cookie.")
        || key == "dj.openAIKey"
        || key == "dj.elevenKey"
        || key == "dj.voice.apiKey"
}

fn migrate_legacy_downloads(db: &SqliteStore, path: &Path) -> HuefinResult<()> {
    if db.get_blob("downloads")?.is_some() {
        return Ok(());
    }
    let raw = std::fs::read_to_string(path)?;
    if !raw.trim().is_empty() {
        let _: serde_json::Value = serde_json::from_str(&raw)?;
        db.set_blob("downloads", &raw)?;
    }
    Ok(())
}

#[cfg(windows)]
fn read_windows_javasoft_huefin() -> Option<BTreeMap<String, String>> {
    use winreg::RegKey;
    use winreg::enums::HKEY_CURRENT_USER;

    let hkcu = RegKey::predef(HKEY_CURRENT_USER);
    let node = hkcu.open_subkey("Software\\JavaSoft\\Prefs\\huefin").ok()?;
    let mut map = BTreeMap::new();
    for item in node.enum_values().flatten() {
        let key = decode_java_pref_name(&item.0);
        if let Ok(val) = node.get_value::<String, _>(&item.0) {
            map.insert(key, val);
        }
    }
    Some(map)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decodes_java_windows_pref_keys() {
        assert_eq!(
            decode_java_pref_name("prism.auto/Skip/Intro"),
            "prism.autoSkipIntro"
        );
        assert_eq!(
            decode_java_pref_name("huefin.audio/Passthrough"),
            "huefin.audioPassthrough"
        );
        assert_eq!(decode_java_pref_name("dj.open/A/I/Key"), "dj.openAIKey");
        assert_eq!(decode_java_pref_name("path//slash"), "path/slash");
    }

    #[test]
    fn reassembles_split_account_values() {
        let mut raw = BTreeMap::new();
        raw.insert("accounts".to_string(), SPLIT_MARKER.to_string());
        raw.insert("accounts.parts".to_string(), "2".to_string());
        raw.insert("accounts.0".to_string(), "[{\"userName\":".to_string());
        raw.insert("accounts.1".to_string(), "\"Alex\"}]".to_string());
        raw.insert("huefin.accent".to_string(), "sky".to_string());

        let assembled = assemble_pref_map(&raw);
        assert_eq!(
            assembled.get("accounts").map(String::as_str),
            Some("[{\"userName\":\"Alex\"}]")
        );
        assert_eq!(
            assembled.get("huefin.accent").map(String::as_str),
            Some("sky")
        );
        assert!(!assembled.contains_key("accounts.0"));
        assert!(!assembled.contains_key("accounts.parts"));
    }
}
