use std::path::Path;
use std::sync::Mutex;

use rusqlite::{Connection, OptionalExtension, params};

use crate::error::HuefinResult;
use crate::storage::dpapi;

/// Thread-safe WAL SQLite store for preferences, encrypted secrets, accounts, downloads, and reading progress.
pub struct SqliteStore {
    conn: Mutex<Connection>,
}

impl SqliteStore {
    pub fn open(path: &Path) -> HuefinResult<Self> {
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let conn = Connection::open(path)?;
        #[cfg(unix)]
        if path != Path::new(":memory:") {
            use std::os::unix::fs::PermissionsExt;
            let _ = std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600));
        }
        conn.pragma_update(None, "journal_mode", "WAL")?;
        conn.pragma_update(None, "synchronous", "NORMAL")?;
        conn.execute_batch(
            r#"
            CREATE TABLE IF NOT EXISTS prefs (
                key TEXT PRIMARY KEY,
                val TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS secrets (
                key TEXT PRIMARY KEY,
                cipher TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS json_blobs (
                bucket TEXT PRIMARY KEY,
                payload TEXT NOT NULL,
                updated_at INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS reading_positions (
                item_id TEXT PRIMARY KEY,
                page_index INTEGER NOT NULL,
                fraction REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS meta (
                key TEXT PRIMARY KEY,
                val TEXT NOT NULL
            );
            "#,
        )?;
        Ok(Self {
            conn: Mutex::new(conn),
        })
    }

    pub fn open_in_memory() -> HuefinResult<Self> {
        Self::open(Path::new(":memory:"))
    }

    pub fn get_pref(&self, key: &str) -> HuefinResult<Option<String>> {
        let conn = self.conn.lock().expect("sqlite lock poisoned");
        let val = conn
            .query_row(
                "SELECT val FROM prefs WHERE key = ?1",
                params![key],
                |row| row.get::<_, String>(0),
            )
            .optional()?;
        Ok(val)
    }

    pub fn set_pref(&self, key: &str, value: Option<&str>) -> HuefinResult<()> {
        let conn = self.conn.lock().expect("sqlite lock poisoned");
        match value {
            Some(v) => {
                conn.execute(
                    "INSERT INTO prefs (key, val) VALUES (?1, ?2) ON CONFLICT(key) DO UPDATE SET val = excluded.val",
                    params![key, v],
                )?;
            }
            None => {
                conn.execute("DELETE FROM prefs WHERE key = ?1", params![key])?;
            }
        }
        Ok(())
    }

    pub fn all_prefs(&self) -> HuefinResult<Vec<(String, String)>> {
        let conn = self.conn.lock().expect("sqlite lock poisoned");
        let mut stmt = conn.prepare("SELECT key, val FROM prefs ORDER BY key")?;
        let rows = stmt
            .query_map([], |row| {
                Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
            })?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    pub fn get_secret(&self, key: &str) -> HuefinResult<Option<String>> {
        let conn = self.conn.lock().expect("sqlite lock poisoned");
        let cipher = conn
            .query_row(
                "SELECT cipher FROM secrets WHERE key = ?1",
                params![key],
                |row| row.get::<_, String>(0),
            )
            .optional()?;
        Ok(cipher.and_then(|c| dpapi::unprotect(&c)))
    }

    pub fn set_secret(&self, key: &str, value: Option<&str>) -> HuefinResult<()> {
        let conn = self.conn.lock().expect("sqlite lock poisoned");
        match value {
            Some(v) if !v.is_empty() => {
                let protected = dpapi::protect(v);
                conn.execute(
                    "INSERT INTO secrets (key, cipher) VALUES (?1, ?2) ON CONFLICT(key) DO UPDATE SET cipher = excluded.cipher",
                    params![key, protected],
                )?;
            }
            _ => {
                conn.execute("DELETE FROM secrets WHERE key = ?1", params![key])?;
            }
        }
        Ok(())
    }

    pub fn get_blob(&self, bucket: &str) -> HuefinResult<Option<String>> {
        let conn = self.conn.lock().expect("sqlite lock poisoned");
        let v = conn
            .query_row(
                "SELECT payload FROM json_blobs WHERE bucket = ?1",
                params![bucket],
                |row| row.get::<_, String>(0),
            )
            .optional()?;
        Ok(v)
    }

    pub fn set_blob(&self, bucket: &str, payload: &str) -> HuefinResult<()> {
        let now = chrono::Utc::now().timestamp();
        let conn = self.conn.lock().expect("sqlite lock poisoned");
        conn.execute(
            "INSERT INTO json_blobs (bucket, payload, updated_at) VALUES (?1, ?2, ?3)
             ON CONFLICT(bucket) DO UPDATE SET payload = excluded.payload, updated_at = excluded.updated_at",
            params![bucket, payload, now],
        )?;
        Ok(())
    }

    pub fn get_reading_position(&self, item_id: &str) -> HuefinResult<(i32, f32)> {
        let conn = self.conn.lock().expect("sqlite lock poisoned");
        let row = conn
            .query_row(
                "SELECT page_index, fraction FROM reading_positions WHERE item_id = ?1",
                params![item_id],
                |row| Ok((row.get::<_, i32>(0)?, row.get::<_, f32>(1)?)),
            )
            .optional()?;
        Ok(row.unwrap_or((0, 0.0)))
    }

    pub fn set_reading_position(
        &self,
        item_id: &str,
        page_index: i32,
        fraction: f32,
    ) -> HuefinResult<()> {
        let conn = self.conn.lock().expect("sqlite lock poisoned");
        conn.execute(
            "INSERT INTO reading_positions (item_id, page_index, fraction) VALUES (?1, ?2, ?3)
             ON CONFLICT(item_id) DO UPDATE SET page_index = excluded.page_index, fraction = excluded.fraction",
            params![item_id, page_index, fraction],
        )?;
        Ok(())
    }

    pub fn get_meta(&self, key: &str) -> HuefinResult<Option<String>> {
        let conn = self.conn.lock().expect("sqlite lock poisoned");
        let v = conn
            .query_row("SELECT val FROM meta WHERE key = ?1", params![key], |row| {
                row.get::<_, String>(0)
            })
            .optional()?;
        Ok(v)
    }

    pub fn set_meta(&self, key: &str, val: &str) -> HuefinResult<()> {
        let conn = self.conn.lock().expect("sqlite lock poisoned");
        conn.execute(
            "INSERT INTO meta (key, val) VALUES (?1, ?2) ON CONFLICT(key) DO UPDATE SET val = excluded.val",
            params![key, val],
        )?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sqlite_prefs_and_secrets_roundtrip() {
        let db = SqliteStore::open_in_memory().unwrap();
        db.set_pref("huefin.accent", Some("coral")).unwrap();
        assert_eq!(
            db.get_pref("huefin.accent").unwrap().as_deref(),
            Some("coral")
        );
        db.set_pref("huefin.accent", None).unwrap();
        assert_eq!(db.get_pref("huefin.accent").unwrap(), None);

        db.set_secret("dj.openAIKey", Some("sk-test-123")).unwrap();
        assert_eq!(
            db.get_secret("dj.openAIKey").unwrap().as_deref(),
            Some("sk-test-123")
        );

        db.set_reading_position("book-1", 12, 0.42).unwrap();
        let (idx, frac) = db.get_reading_position("book-1").unwrap();
        assert_eq!(idx, 12);
        assert!((frac - 0.42).abs() < 1e-4);
    }
}
