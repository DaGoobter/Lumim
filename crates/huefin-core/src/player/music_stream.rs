//! Music anywhere: the quality songs stream at, songs saved ahead of time so playback survives dead zones,
//! and the addresses the server is asked for. Shared by the Windows and Linux apps.

use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{Duration, SystemTime};

use crate::jellyfin::client::JellyfinClient;
use crate::jellyfin::models::BaseItem;
use crate::state::prefs::PrefsStore;

pub const PREF_QUALITY: &str = "music.quality";
pub const PREF_CACHE_MB: &str = "music.cacheMb";
pub const PREF_SMART: &str = "music.smartCache";
const PREF_SMART_AT: &str = "music.smartAt";

/// How good music sounds when it isn't already saved on this computer.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MusicQuality {
    Auto,
    Lossless,
    High,
    Normal,
    Saver,
}

impl MusicQuality {
    pub const LEVELS: [MusicQuality; 4] = [Self::Lossless, Self::High, Self::Normal, Self::Saver];

    pub fn key(self) -> &'static str {
        match self {
            Self::Auto => "auto",
            Self::Lossless => "lossless",
            Self::High => "high",
            Self::Normal => "normal",
            Self::Saver => "saver",
        }
    }

    pub fn from_key(s: &str) -> Option<Self> {
        Some(match s {
            "auto" => Self::Auto,
            "lossless" => Self::Lossless,
            "high" => Self::High,
            "normal" => Self::Normal,
            "saver" => Self::Saver,
            _ => return None,
        })
    }

    /// Kilobits per second the server converts to; None plays the untouched original.
    pub fn kbps(self) -> Option<u32> {
        match self {
            Self::High => Some(256),
            Self::Normal => Some(128),
            Self::Saver => Some(64),
            Self::Lossless | Self::Auto => None,
        }
    }

    pub fn rank(self) -> u8 {
        match self {
            Self::Lossless => 4,
            Self::High => 3,
            Self::Normal => 2,
            Self::Saver => 1,
            Self::Auto => 0,
        }
    }

    pub fn lowered(self, steps: u8) -> Self {
        if steps == 0 || self == Self::Auto {
            return self;
        }
        let i = Self::LEVELS.iter().position(|q| *q == self).unwrap_or(0);
        Self::LEVELS[(i + steps as usize).min(Self::LEVELS.len() - 1)]
    }
}

/// True when the server address is on the home network (no internet in between).
pub fn is_home_address(base_url: &str) -> bool {
    let host = base_url
        .split("://")
        .nth(1)
        .unwrap_or(base_url)
        .split(['/', ':'])
        .next()
        .unwrap_or("")
        .to_ascii_lowercase();
    if host == "localhost"
        || host.ends_with(".local")
        || host.ends_with(".lan")
        || host.ends_with(".home")
    {
        return true;
    }
    match host.parse::<std::net::Ipv4Addr>() {
        Ok(ip) => ip.is_private() || ip.is_loopback() || ip.is_link_local(),
        Err(_) => false,
    }
}

/// The quality to fetch at: the chosen one, or with Automatic the original at home and High away, lowered by how
/// many steps the signal has forced.
pub fn effective_quality(
    prefs: &PrefsStore,
    client: &JellyfinClient,
    step_down: u8,
) -> MusicQuality {
    let chosen = prefs
        .string(PREF_QUALITY)
        .and_then(|s| MusicQuality::from_key(&s))
        .unwrap_or(MusicQuality::Auto);
    let q = if chosen == MusicQuality::Auto {
        if is_home_address(&client.base_url) {
            MusicQuality::Lossless
        } else {
            MusicQuality::High
        }
    } else {
        chosen
    };
    q.lowered(step_down)
}

/// Address for playing while it downloads. Converted streams use HLS so seeking mid-song works.
pub fn stream_url(
    client: &JellyfinClient,
    item_id: &str,
    q: MusicQuality,
    hls: bool,
) -> Option<String> {
    let kbps = q.kbps()?;
    let rate = (kbps * 1000).to_string();
    let (container, protocol, codec) = if hls {
        ("ts", "hls", "aac")
    } else {
        ("mp3", "http", "mp3")
    };
    client
        .url(
            &format!("Audio/{item_id}/universal"),
            &[
                ("userId", client.user_id.as_deref()),
                ("deviceId", Some(&client.device_id)),
                ("ApiKey", client.access_token.as_deref()),
                ("maxStreamingBitrate", Some(&rate)),
                ("audioBitRate", Some(&rate)),
                ("container", Some("mp3,aac,m4a,m4b,opus,ogg")),
                ("transcodingContainer", Some(container)),
                ("audioCodec", Some(codec)),
                ("transcodingProtocol", Some(protocol)),
            ],
        )
        .ok()
}

/// Address for saving a whole song as one file.
fn file_url(client: &JellyfinClient, item_id: &str, q: MusicQuality) -> Option<String> {
    match q.kbps() {
        None => client.audio_url(item_id).ok(),
        Some(_) => stream_url(client, item_id, q, false),
    }
}

/// Songs saved on this computer: the next few in the queue and (at home) favorites and most played.
pub struct MusicCache {
    dir: PathBuf,
    in_flight: Mutex<HashSet<String>>,
    /// Not removed while trimming (playing and coming up).
    pub keep: Mutex<HashSet<String>>,
}

impl MusicCache {
    pub fn new(dir: PathBuf) -> Self {
        let _ = std::fs::create_dir_all(&dir);
        Self {
            dir,
            in_flight: Mutex::new(HashSet::new()),
            keep: Mutex::new(HashSet::new()),
        }
    }

    /// Saved files are named "<item id>.<quality>.<ext>".
    fn files(&self) -> Vec<(PathBuf, String, MusicQuality, u64, SystemTime)> {
        let Ok(rd) = std::fs::read_dir(&self.dir) else {
            return Vec::new();
        };
        rd.flatten()
            .filter_map(|e| {
                let name = e.file_name().to_string_lossy().to_string();
                if name.ends_with(".part") {
                    return None;
                }
                let mut parts = name.split('.');
                let id = parts.next()?.to_string();
                let q = MusicQuality::from_key(parts.next()?)?;
                parts.next()?;
                let meta = e.metadata().ok()?;
                Some((
                    e.path(),
                    id,
                    q,
                    meta.len(),
                    meta.modified().unwrap_or(SystemTime::UNIX_EPOCH),
                ))
            })
            .collect()
    }

    pub fn used_bytes(&self) -> u64 {
        self.files().iter().map(|f| f.3).sum()
    }

    /// The best saved copy of a song.
    pub fn saved(&self, item_id: &str) -> Option<(PathBuf, MusicQuality)> {
        self.files()
            .into_iter()
            .filter(|f| f.1 == item_id)
            .max_by_key(|f| f.2.rank())
            .map(|f| (f.0, f.2))
    }

    /// The saved copy to play instead of streaming: at least as good as wanted, or any when the signal struggles.
    pub fn playable(
        &self,
        item_id: &str,
        wanted: MusicQuality,
        struggling: bool,
    ) -> Option<(PathBuf, MusicQuality)> {
        let s = self.saved(item_id)?;
        if s.1.rank() < wanted.rank() && !struggling {
            return None;
        }
        touch(&s.0);
        Some(s)
    }

    pub fn discard(&self, path: &Path) {
        let _ = std::fs::remove_file(path);
    }

    /// Save a song at this quality (nothing to do if a copy that good is already saved).
    pub async fn fetch(
        &self,
        client: &JellyfinClient,
        item: &BaseItem,
        q: MusicQuality,
        limit_mb: i32,
    ) -> Option<PathBuf> {
        if let Some(s) = self.saved(&item.id)
            && s.1.rank() >= q.rank()
        {
            return Some(s.0);
        }
        if !self.in_flight.lock().unwrap().insert(item.id.clone()) {
            return None;
        }
        let result = self.download(client, item, q).await;
        self.in_flight.lock().unwrap().remove(&item.id);
        if let Some(dest) = &result {
            for f in self.files() {
                if f.1 == item.id && &f.0 != dest && f.2.rank() <= q.rank() {
                    let _ = std::fs::remove_file(&f.0);
                }
            }
            self.trim(limit_mb);
        }
        result
    }

    async fn download(
        &self,
        client: &JellyfinClient,
        item: &BaseItem,
        q: MusicQuality,
    ) -> Option<PathBuf> {
        let url = file_url(client, &item.id, q)?;
        let res = client
            .http
            .get(&url)
            .header("Authorization", client.auth_header())
            .timeout(Duration::from_secs(300))
            .send()
            .await
            .ok()?;
        if !res.status().is_success() {
            return None;
        }
        let mime = res
            .headers()
            .get(reqwest::header::CONTENT_TYPE)
            .and_then(|v| v.to_str().ok())
            .unwrap_or("")
            .to_ascii_lowercase();
        let container = item
            .media_sources
            .as_ref()
            .and_then(|m| m.first())
            .and_then(|m| m.container.clone())
            .unwrap_or_default();
        let ext = extension(&mime, &container);
        let bytes = res.bytes().await.ok()?;
        let tmp = self.dir.join(format!("{}.{}.{ext}.part", item.id, q.key()));
        let dest = self.dir.join(format!("{}.{}.{ext}", item.id, q.key()));
        tokio::fs::write(&tmp, &bytes).await.ok()?;
        tokio::fs::rename(&tmp, &dest).await.ok()?;
        Some(dest)
    }

    /// Remove the least recently played songs until the cache fits.
    pub fn trim(&self, limit_mb: i32) {
        let limit = (limit_mb.max(100) as u64) * 1_048_576;
        let keep = self.keep.lock().unwrap().clone();
        let mut all = self.files();
        all.sort_by_key(|f| f.4);
        let mut total: u64 = all.iter().map(|f| f.3).sum();
        for f in all {
            if total <= limit {
                break;
            }
            if keep.contains(&f.1) {
                continue;
            }
            if std::fs::remove_file(&f.0).is_ok() {
                total = total.saturating_sub(f.3);
            }
        }
    }

    pub fn clear(&self) {
        let keep = self.keep.lock().unwrap().clone();
        for f in self.files() {
            if !keep.contains(&f.1) {
                let _ = std::fs::remove_file(&f.0);
            }
        }
    }

    /// At home, save favorites, most played and recently played songs (at most every 6 hours).
    pub async fn smart_fill(&self, client: &JellyfinClient, prefs: &PrefsStore) {
        if !prefs.bool(PREF_SMART, true) || !is_home_address(&client.base_url) {
            return;
        }
        let now = SystemTime::now()
            .duration_since(SystemTime::UNIX_EPOCH)
            .map(|d| d.as_secs_f64())
            .unwrap_or(0.0);
        if now - prefs.double(PREF_SMART_AT, 0.0) < 6.0 * 3600.0 {
            return;
        }
        let _ = prefs.set_string(PREF_SMART_AT, Some(&now.to_string()));
        let limit_mb = prefs.int(PREF_CACHE_MB, 2048);
        let mut songs = client
            .songs(None, "Random", "Descending", Some("IsFavorite"), None, 60)
            .await;
        songs.extend(
            client
                .songs(None, "PlayCount", "Descending", None, None, 60)
                .await,
        );
        songs.extend(
            client
                .songs(None, "DatePlayed", "Descending", Some("IsPlayed"), None, 60)
                .await,
        );
        let mut seen = HashSet::new();
        let room = (limit_mb.max(100) as u64) * 1_048_576 * 8 / 10;
        for s in songs {
            if !seen.insert(s.id.clone()) || s.item_type.as_deref() == Some("AudioBook") {
                continue;
            }
            if self.used_bytes() >= room {
                break;
            }
            // Saved at High: small, and fine for listening away from home later.
            self.fetch(client, &s, MusicQuality::High, limit_mb).await;
        }
    }
}

fn touch(path: &Path) {
    if let Ok(f) = std::fs::File::options().append(true).open(path) {
        let _ = f.set_modified(SystemTime::now());
    }
}

fn extension(mime: &str, container: &str) -> String {
    let from_mime = match mime.split(';').next().unwrap_or("").trim() {
        "audio/mpeg" | "audio/mp3" => "mp3",
        "audio/aac" | "audio/x-aac" => "aac",
        "audio/mp4" | "audio/x-m4a" | "audio/m4a" => "m4a",
        "audio/flac" | "audio/x-flac" => "flac",
        "audio/ogg" | "audio/opus" => "ogg",
        "audio/wav" | "audio/x-wav" => "wav",
        _ => "",
    };
    if !from_mime.is_empty() {
        return from_mime.into();
    }
    let c = container
        .split(',')
        .next()
        .unwrap_or("")
        .to_ascii_lowercase();
    if c.chars().all(|ch| ch.is_ascii_alphanumeric()) && !c.is_empty() {
        c
    } else {
        "mp3".into()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn home_addresses() {
        assert!(is_home_address("http://192.168.1.20:8096"));
        assert!(is_home_address("http://10.0.0.5"));
        assert!(is_home_address("http://localhost:8096/"));
        assert!(!is_home_address("https://jellyfin.example.com"));
        assert!(!is_home_address("http://8.8.8.8:8096"));
    }

    #[test]
    fn stepping_down() {
        assert_eq!(MusicQuality::Lossless.lowered(1), MusicQuality::High);
        assert_eq!(MusicQuality::High.lowered(5), MusicQuality::Saver);
        assert_eq!(MusicQuality::Normal.lowered(0), MusicQuality::Normal);
    }

    #[test]
    fn file_extensions() {
        assert_eq!(extension("audio/mpeg", ""), "mp3");
        assert_eq!(extension("application/octet-stream", "flac"), "flac");
        assert_eq!(extension("", ""), "mp3");
    }
}
