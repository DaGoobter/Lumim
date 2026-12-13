use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use reqwest::Client;
use sha2::{Digest, Sha256};
use tokio::sync::{Mutex, Notify, RwLock};
use url::Url;

use crate::error::{HuefinError, HuefinResult};

pub const DEFAULT_MAX_BYTES: u64 = 512 * 1024 * 1024;

#[derive(Debug, Clone)]
struct CacheEntry {
    path: PathBuf,
    bytes: u64,
    last_access_ms: u64,
}

/// Bounded LRU disk cache for Jellyfin / Seerr artwork with in-flight deduplication.
pub struct ImageCache {
    dir: PathBuf,
    max_bytes: u64,
    http: Client,
    entries: RwLock<HashMap<String, CacheEntry>>,
    in_flight: Mutex<HashMap<String, Arc<Notify>>>,
}

impl ImageCache {
    pub fn new(dir: PathBuf) -> Self {
        Self::with_capacity(dir, DEFAULT_MAX_BYTES)
    }

    pub fn with_capacity(dir: PathBuf, max_bytes: u64) -> Self {
        let _ = std::fs::create_dir_all(&dir);
        let initial = scan_dir(&dir);
        Self {
            dir,
            max_bytes: max_bytes.max(1024),
            http: Client::builder()
                .connect_timeout(Duration::from_secs(10))
                .timeout(Duration::from_secs(20))
                .build()
                .unwrap_or_else(|_| Client::new()),
            entries: RwLock::new(initial),
            in_flight: Mutex::new(HashMap::new()),
        }
    }

    pub fn key_for_url(url: &str) -> String {
        let mut h = Sha256::new();
        h.update(url.as_bytes());
        hex::encode(h.finalize())
    }

    pub async fn get_or_fetch(
        &self,
        url: &str,
        auth_header: Option<&str>,
        allowed_auth_host: Option<&str>,
    ) -> HuefinResult<(Vec<u8>, &'static str)> {
        let key = Self::key_for_url(url);
        if let Some(bytes) = self.read_hit(&key).await {
            let mime = mime_for_bytes(&bytes);
            return Ok((bytes, mime));
        }

        // Deduplicate concurrent fetches for the exact same image URL.
        loop {
            let waiter = {
                let mut map = self.in_flight.lock().await;
                if let Some(existing) = map.get(&key) {
                    Some(Arc::clone(existing))
                } else {
                    map.insert(key.clone(), Arc::new(Notify::new()));
                    None
                }
            };
            if let Some(notify) = waiter {
                notify.notified().await;
                if let Some(bytes) = self.read_hit(&key).await {
                    let mime = mime_for_bytes(&bytes);
                    return Ok((bytes, mime));
                }
                // Previous fetcher failed or missed; loop and become the leader.
                continue;
            }
            break;
        }

        let fetch_result = self
            .download_and_store(&key, url, auth_header, allowed_auth_host)
            .await;

        let notify = { self.in_flight.lock().await.remove(&key) };
        if let Some(n) = notify {
            n.notify_waiters();
        }

        let bytes = fetch_result?;
        let mime = mime_for_bytes(&bytes);
        Ok((bytes, mime))
    }

    async fn read_hit(&self, key: &str) -> Option<Vec<u8>> {
        let path = {
            let mut guard = self.entries.write().await;
            let entry = guard.get_mut(key)?;
            entry.last_access_ms = now_ms();
            entry.path.clone()
        };
        tokio::fs::read(&path).await.ok()
    }

    async fn download_and_store(
        &self,
        key: &str,
        url: &str,
        auth_header: Option<&str>,
        allowed_auth_host: Option<&str>,
    ) -> HuefinResult<Vec<u8>> {
        let parsed = Url::parse(url)?;
        let mut req = self.http.get(url);
        if let (Some(auth), Some(allowed)) = (auth_header, allowed_auth_host)
            && same_origin_host(&parsed, allowed)
        {
            req = req.header("Authorization", auth);
        }

        let resp = req.send().await?;
        let status = resp.status();
        if !status.is_success() {
            return Err(HuefinError::from_status(status.as_u16()));
        }
        let bytes = resp.bytes().await?.to_vec();
        if bytes.is_empty() {
            return Err(HuefinError::NotFound);
        }

        self.put_bytes(key, &bytes).await?;
        Ok(bytes)
    }

    pub async fn put_bytes(&self, key: &str, bytes: &[u8]) -> HuefinResult<()> {
        let final_path = self.dir.join(format!("{key}.bin"));
        let tmp_path = self.dir.join(format!("{key}.{}.tmp", now_ms()));
        tokio::fs::create_dir_all(&self.dir).await?;
        tokio::fs::write(&tmp_path, bytes).await?;
        let _ = tokio::fs::rename(&tmp_path, &final_path).await;

        let mut guard = self.entries.write().await;
        guard.insert(
            key.to_string(),
            CacheEntry {
                path: final_path,
                bytes: bytes.len() as u64,
                last_access_ms: now_ms(),
            },
        );
        self.evict_locked(&mut guard);
        Ok(())
    }

    pub async fn clear(&self) -> HuefinResult<()> {
        let mut guard = self.entries.write().await;
        for (_, e) in guard.drain() {
            let _ = std::fs::remove_file(e.path);
        }
        Ok(())
    }

    pub async fn total_bytes(&self) -> u64 {
        self.entries.read().await.values().map(|e| e.bytes).sum()
    }

    fn evict_locked(&self, map: &mut HashMap<String, CacheEntry>) {
        let mut total: u64 = map.values().map(|e| e.bytes).sum();
        if total <= self.max_bytes {
            return;
        }
        let mut ordered: Vec<(String, u64, u64)> = map
            .iter()
            .map(|(k, e)| (k.clone(), e.last_access_ms, e.bytes))
            .collect();
        ordered.sort_by_key(|(_, ts, _)| *ts);
        for (k, _, sz) in ordered {
            if total <= self.max_bytes {
                break;
            }
            if let Some(removed) = map.remove(&k) {
                let _ = std::fs::remove_file(&removed.path);
                total = total.saturating_sub(sz);
            }
        }
    }
}

fn scan_dir(dir: &Path) -> HashMap<String, CacheEntry> {
    let mut map = HashMap::new();
    let Ok(rd) = std::fs::read_dir(dir) else {
        return map;
    };
    for ent in rd.flatten() {
        let path = ent.path();
        if path.extension().and_then(|s| s.to_str()) != Some("bin") {
            continue;
        }
        let Some(stem) = path.file_stem().and_then(|s| s.to_str()) else {
            continue;
        };
        let Ok(meta) = ent.metadata() else {
            continue;
        };
        let ts = meta
            .modified()
            .ok()
            .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
            .map(|d| d.as_millis() as u64)
            .unwrap_or(0);
        map.insert(
            stem.to_string(),
            CacheEntry {
                path,
                bytes: meta.len(),
                last_access_ms: ts,
            },
        );
    }
    map
}

fn same_origin_host(parsed: &Url, allowed_base: &str) -> bool {
    let Ok(base) = Url::parse(allowed_base) else {
        return false;
    };
    parsed.host_str().is_some()
        && parsed.host_str() == base.host_str()
        && parsed.port() == base.port()
}

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

pub fn mime_for_bytes(bytes: &[u8]) -> &'static str {
    if bytes.starts_with(&[0xFF, 0xD8, 0xFF]) {
        "image/jpeg"
    } else if bytes.starts_with(&[0x89, 0x50, 0x4E, 0x47]) {
        "image/png"
    } else if bytes.len() >= 12 && &bytes[0..4] == b"RIFF" && &bytes[8..12] == b"WEBP" {
        "image/webp"
    } else if bytes.starts_with(b"GIF8") {
        "image/gif"
    } else if bytes.len() >= 12 && &bytes[4..8] == b"ftyp" {
        "image/avif"
    } else {
        "application/octet-stream"
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_image_mimes() {
        assert_eq!(mime_for_bytes(&[0xFF, 0xD8, 0xFF, 0xE0]), "image/jpeg");
        assert_eq!(mime_for_bytes(&[0x89, 0x50, 0x4E, 0x47, 0x0D]), "image/png");
        assert_eq!(mime_for_bytes(b"RIFF1234WEBP"), "image/webp");
        assert_eq!(mime_for_bytes(b"GIF89a"), "image/gif");
    }

    #[tokio::test]
    async fn evicts_oldest_entries_beyond_budget() {
        let dir = tempfile::tempdir().unwrap();
        let cache = ImageCache::with_capacity(dir.path().to_path_buf(), 2048);
        cache.put_bytes("a", &vec![1u8; 900]).await.unwrap();
        tokio::time::sleep(Duration::from_millis(5)).await;
        cache.put_bytes("b", &vec![2u8; 900]).await.unwrap();
        tokio::time::sleep(Duration::from_millis(5)).await;
        // Touch "a" so "b" becomes least recently used.
        assert!(cache.read_hit("a").await.is_some());
        tokio::time::sleep(Duration::from_millis(5)).await;
        cache.put_bytes("c", &vec![3u8; 900]).await.unwrap();

        assert!(cache.total_bytes().await <= 2048);
        assert!(cache.read_hit("a").await.is_some());
        assert!(cache.read_hit("b").await.is_none());
        assert!(cache.read_hit("c").await.is_some());
    }
}
