use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, Instant};

use futures_util::StreamExt;
use reqwest::Client;
use serde::{Deserialize, Serialize};
use tokio::fs::OpenOptions;
use tokio::io::AsyncWriteExt;
use tokio::sync::{Mutex, Notify, RwLock, broadcast};
use tokio::task::JoinHandle;

use crate::error::HuefinResult;
use crate::events::{AppEvent, DownloadRecord, DownloadState};
use crate::jellyfin::client::JellyfinClient;
use crate::jellyfin::models::BaseItem;
use crate::state::prefs::{PrefsStore, keys};
use crate::storage::sqlite::SqliteStore;

const MAX_CONCURRENT: usize = 2;
const DOWNLOADS_BUCKET: &str = "downloads";

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SmartRule {
    pub series_id: String,
    pub name: String,
    pub count: usize,
}

pub struct DownloadManager {
    db: Arc<SqliteStore>,
    prefs: Arc<PrefsStore>,
    downloads_dir: PathBuf,
    events: broadcast::Sender<AppEvent>,
    http: Client,
    records: Arc<RwLock<HashMap<String, DownloadRecord>>>,
    rules: Arc<RwLock<HashMap<String, SmartRule>>>,
    client: Arc<RwLock<Option<JellyfinClient>>>,
    jobs: Arc<Mutex<HashMap<String, JoinHandle<()>>>>,
    pump_notify: Arc<Notify>,
    pump_task: std::sync::Mutex<Option<JoinHandle<()>>>,
    last_smart_run: Arc<Mutex<Option<Instant>>>,
}

impl DownloadManager {
    pub fn new(
        db: Arc<SqliteStore>,
        prefs: Arc<PrefsStore>,
        downloads_dir: PathBuf,
        events: broadcast::Sender<AppEvent>,
    ) -> Arc<Self> {
        let _ = std::fs::create_dir_all(&downloads_dir);
        let initial_records: Vec<DownloadRecord> = db
            .get_blob(DOWNLOADS_BUCKET)
            .ok()
            .flatten()
            .and_then(|s| serde_json::from_str(&s).ok())
            .unwrap_or_default();
        let mut rec_map = HashMap::new();
        for mut r in initial_records {
            if r.state == DownloadState::Downloading {
                r.state = DownloadState::Queued;
            }
            rec_map.insert(r.item_id.clone(), r);
        }

        let initial_rules: Vec<SmartRule> = prefs
            .string(keys::SMART_RULES)
            .and_then(|s| serde_json::from_str(&s).ok())
            .unwrap_or_default();
        let mut rule_map = HashMap::new();
        for rule in initial_rules {
            rule_map.insert(rule.series_id.clone(), rule);
        }

        Arc::new(Self {
            db,
            prefs,
            downloads_dir,
            events,
            http: Client::builder()
                .connect_timeout(Duration::from_secs(15))
                .timeout(Duration::from_secs(3600))
                .build()
                .unwrap_or_else(|_| Client::new()),
            records: Arc::new(RwLock::new(rec_map)),
            rules: Arc::new(RwLock::new(rule_map)),
            client: Arc::new(RwLock::new(None)),
            jobs: Arc::new(Mutex::new(HashMap::new())),
            pump_notify: Arc::new(Notify::new()),
            pump_task: std::sync::Mutex::new(None),
            last_smart_run: Arc::new(Mutex::new(None)),
        })
    }

    pub async fn attach(self: &Arc<Self>, client: Option<JellyfinClient>) {
        *self.client.write().await = client.clone();
        if client.is_some() {
            self.pump().await;
            let mgr = Arc::clone(self);
            tokio::spawn(async move {
                mgr.sync_offline_progress().await;
                mgr.run_smart_rules(false).await;
            });
        }
    }

    pub async fn list_records(&self) -> Vec<DownloadRecord> {
        let mut list: Vec<DownloadRecord> = self.records.read().await.values().cloned().collect();
        list.sort_by_key(|a| std::cmp::Reverse(a.queued_at));
        list
    }

    pub async fn list_rules(&self) -> Vec<SmartRule> {
        let mut list: Vec<SmartRule> = self.rules.read().await.values().cloned().collect();
        list.sort_by(|a, b| a.name.cmp(&b.name));
        list
    }

    pub async fn completed_path(&self, item_id: &str) -> Option<String> {
        let guard = self.records.read().await;
        let rec = guard.get(item_id)?;
        if rec.state == DownloadState::Completed
            && let Some(p) = rec.local_path.as_deref()
            && Path::new(p).exists()
        {
            return Some(p.to_string());
        }
        None
    }

    pub async fn start(self: &Arc<Self>, item: BaseItem) {
        {
            let guard = self.records.read().await;
            if let Some(existing) = guard.get(&item.id)
                && existing.state != DownloadState::Failed
            {
                return;
            }
        }
        let rec = DownloadRecord {
            item_id: item.id.clone(),
            item,
            state: DownloadState::Queued,
            progress: 0.0,
            local_path: None,
            size_bytes: None,
            error_text: None,
            queued_at: chrono::Utc::now().timestamp_millis(),
            position_ticks: None,
            local_played: false,
            needs_sync: false,
        };
        self.records.write().await.insert(rec.item_id.clone(), rec);
        self.save_records().await;
        self.pump().await;
    }

    pub async fn retry(self: &Arc<Self>, item_id: &str) {
        let item = self.records.write().await.remove(item_id).map(|r| r.item);
        if let Some(it) = item {
            self.start(it).await;
        }
    }

    pub async fn pause(&self, item_id: &str) {
        if let Some(handle) = self.jobs.lock().await.remove(item_id) {
            handle.abort();
        }
        let mut changed = false;
        if let Some(rec) = self.records.write().await.get_mut(item_id)
            && matches!(
                rec.state,
                DownloadState::Queued | DownloadState::Downloading
            )
        {
            rec.state = DownloadState::Paused;
            changed = true;
        }
        if changed {
            self.save_records().await;
        }
    }

    pub async fn resume(self: &Arc<Self>, item_id: &str) {
        let mut changed = false;
        if let Some(rec) = self.records.write().await.get_mut(item_id)
            && rec.state == DownloadState::Paused
        {
            rec.state = DownloadState::Queued;
            changed = true;
        }
        if changed {
            self.save_records().await;
            self.pump().await;
        }
    }

    pub async fn remove(&self, item_id: &str) {
        if let Some(handle) = self.jobs.lock().await.remove(item_id) {
            handle.abort();
        }
        let removed = self.records.write().await.remove(item_id);
        if let Some(rec) = removed {
            if let Some(p) = rec.local_path {
                let _ = tokio::fs::remove_file(&p).await;
            }
            let part = self.part_file_path(item_id);
            let _ = tokio::fs::remove_file(part).await;
        }
        self.save_records().await;
    }

    pub async fn set_smart_rule(self: &Arc<Self>, series_id: String, name: String, count: usize) {
        if count == 0 {
            self.rules.write().await.remove(&series_id);
        } else {
            self.rules.write().await.insert(
                series_id.clone(),
                SmartRule {
                    series_id,
                    name,
                    count: count.clamp(1, 20),
                },
            );
        }
        self.save_rules().await;
        self.run_smart_rules(true).await;
    }

    pub async fn record_offline_progress(&self, item_id: &str, position_ticks: i64, played: bool) {
        let mut updated = false;
        if let Some(rec) = self.records.write().await.get_mut(item_id) {
            rec.position_ticks = Some(position_ticks);
            rec.local_played = rec.local_played || played;
            rec.needs_sync = true;
            updated = true;
        }
        if updated {
            self.save_records().await;
        }
    }

    pub async fn sync_offline_progress(&self) {
        let Some(client) = self.client.read().await.clone() else {
            return;
        };
        let pending: Vec<(String, i64, bool)> = self
            .records
            .read()
            .await
            .values()
            .filter(|r| r.needs_sync)
            .map(|r| {
                (
                    r.item_id.clone(),
                    r.position_ticks.unwrap_or(0),
                    r.local_played,
                )
            })
            .collect();

        for (id, ticks, played) in pending {
            if client.update_user_data(&id, ticks, played).await {
                if let Some(rec) = self.records.write().await.get_mut(&id) {
                    rec.needs_sync = false;
                }
                self.save_records().await;
            }
        }
    }

    pub async fn run_smart_rules(self: &Arc<Self>, force: bool) {
        if !force
            && let Some(last) = *self.last_smart_run.lock().await
            && last.elapsed() < Duration::from_secs(300)
        {
            return;
        }
        let Some(client) = self.client.read().await.clone() else {
            return;
        };
        let rules: Vec<SmartRule> = self.rules.read().await.values().cloned().collect();
        if rules.is_empty() {
            return;
        }
        *self.last_smart_run.lock().await = Some(Instant::now());

        for rule in rules {
            let seasons = match client.seasons(&rule.series_id).await {
                Ok(s) => s,
                Err(_) => continue,
            };
            let mut all_eps = Vec::new();
            for s in seasons {
                if let Ok(eps) = client.episodes(&rule.series_id, &s.id).await {
                    all_eps.extend(eps);
                }
            }
            // Keep next `rule.count` unwatched episodes queued, remove downloaded watched episodes for this series.
            let mut unwatched_needed = 0usize;
            let mut keep_ids = HashSet::new();
            for ep in &all_eps {
                let is_played = ep
                    .user_data
                    .as_ref()
                    .and_then(|u| u.played)
                    .unwrap_or(false);
                if !is_played && unwatched_needed < rule.count {
                    unwatched_needed += 1;
                    keep_ids.insert(ep.id.clone());
                    self.start(ep.clone()).await;
                }
            }
            let to_prune: Vec<String> = {
                let guard = self.records.read().await;
                guard
                    .values()
                    .filter(|r| {
                        r.item.series_id.as_deref() == Some(&rule.series_id)
                            && !keep_ids.contains(&r.item_id)
                    })
                    .filter(|r| {
                        r.local_played
                            || all_eps
                                .iter()
                                .find(|e| e.id == r.item_id)
                                .and_then(|e| e.user_data.as_ref()?.played)
                                .unwrap_or(false)
                    })
                    .map(|r| r.item_id.clone())
                    .collect()
            };
            for id in to_prune {
                self.remove(&id).await;
            }
        }
    }

    fn ensure_pump_loop(self: &Arc<Self>) {
        let mut guard = self.pump_task.lock().unwrap();
        if guard.is_none() {
            let mgr = Arc::clone(self);
            *guard = Some(tokio::spawn(async move {
                loop {
                    mgr.pump_notify.notified().await;
                    mgr.pump_once().await;
                }
            }));
        }
    }

    pub async fn pump(self: &Arc<Self>) {
        self.ensure_pump_loop();
        self.pump_once().await;
    }

    async fn pump_once(self: &Arc<Self>) {
        let Some(client) = self.client.read().await.clone() else {
            return;
        };
        let active_count = self.jobs.lock().await.len();
        if active_count >= MAX_CONCURRENT {
            return;
        }
        let slots = MAX_CONCURRENT - active_count;
        let next_ids: Vec<String> = {
            let mut list: Vec<DownloadRecord> = self
                .records
                .read()
                .await
                .values()
                .filter(|r| r.state == DownloadState::Queued)
                .cloned()
                .collect();
            list.sort_by_key(|r| r.queued_at);
            list.into_iter().take(slots).map(|r| r.item_id).collect()
        };

        for id in next_ids {
            {
                let mut guard = self.records.write().await;
                if let Some(rec) = guard.get_mut(&id) {
                    rec.state = DownloadState::Downloading;
                    rec.error_text = None;
                }
            }
            self.save_records().await;
            let mgr = Arc::clone(self);
            let cli = client.clone();
            let id_clone = id.clone();
            let handle = tokio::spawn(async move {
                mgr.execute_download(cli, id_clone).await;
            });
            self.jobs.lock().await.insert(id, handle);
        }
    }

    async fn execute_download(self: Arc<Self>, client: JellyfinClient, item_id: String) {
        let res = self.download_inner(&client, &item_id).await;
        self.jobs.lock().await.remove(&item_id);

        if let Err(err) = res {
            if let Some(rec) = self.records.write().await.get_mut(&item_id)
                && rec.state != DownloadState::Paused
            {
                rec.state = DownloadState::Failed;
                rec.error_text = Some(err.to_string());
            }
            self.save_records().await;
        }
        self.pump_notify.notify_one();
    }

    async fn download_inner(&self, client: &JellyfinClient, item_id: &str) -> HuefinResult<()> {
        let item = {
            let guard = self.records.read().await;
            guard.get(item_id).map(|r| r.item.clone())
        };
        let ext = item
            .as_ref()
            .and_then(|i| i.media_sources.as_ref()?.first()?.container.clone())
            .and_then(|c| c.split(',').next().map(ToString::to_string))
            .filter(|s| !s.is_empty())
            .unwrap_or_else(
                || match item.as_ref().and_then(|i| i.item_type.as_deref()) {
                    Some("Audio") => "flac".into(),
                    Some("Book") => "epub".into(),
                    _ => "mkv".into(),
                },
            );

        let part_path = self.part_file_path(item_id);
        let final_path = self.final_file_path(item_id, &ext);
        let url = client.original_download_url(item_id)?;
        let existing_len = tokio::fs::metadata(&part_path)
            .await
            .map(|m| m.len())
            .unwrap_or(0);

        let mut req = self
            .http
            .get(&url)
            .header("Authorization", client.auth_header());
        if existing_len > 0 {
            req = req.header("Range", format!("bytes={existing_len}-"));
        }

        let resp = req.send().await?;
        let status = resp.status();
        if status == reqwest::StatusCode::RANGE_NOT_SATISFIABLE && existing_len > 0 {
            tokio::fs::rename(&part_path, &final_path).await?;
            self.mark_completed(item_id, &final_path, existing_len)
                .await;
            return Ok(());
        }
        if !status.is_success() {
            return Err(crate::error::HuefinError::from_status(status.as_u16()));
        }

        let append = status == reqwest::StatusCode::PARTIAL_CONTENT && existing_len > 0;
        let offset = if append { existing_len } else { 0 };
        let total = resp.content_length().map(|len| len + offset).unwrap_or(0);

        let mut file = if append {
            OpenOptions::new()
                .create(true)
                .append(true)
                .open(&part_path)
                .await?
        } else {
            OpenOptions::new()
                .create(true)
                .write(true)
                .truncate(true)
                .open(&part_path)
                .await?
        };

        let mut downloaded = offset;
        let mut last_report = Instant::now();
        let mut stream = resp.bytes_stream();
        while let Some(chunk_res) = stream.next().await {
            let chunk = chunk_res?;
            file.write_all(&chunk).await?;
            downloaded += chunk.len() as u64;
            if last_report.elapsed() >= Duration::from_millis(300) {
                last_report = Instant::now();
                if let Some(rec) = self.records.write().await.get_mut(item_id) {
                    rec.progress = if total > 0 {
                        (downloaded as f32 / total as f32).clamp(0.0, 1.0)
                    } else {
                        0.0
                    };
                    rec.size_bytes = Some(if total > 0 { total } else { downloaded });
                }
                let _ = self
                    .events
                    .send(AppEvent::DownloadsUpdated(self.list_records().await));
            }
        }
        file.flush().await?;
        drop(file);

        tokio::fs::rename(&part_path, &final_path).await?;
        self.mark_completed(item_id, &final_path, downloaded).await;
        Ok(())
    }

    async fn mark_completed(&self, item_id: &str, final_path: &Path, bytes: u64) {
        if let Some(rec) = self.records.write().await.get_mut(item_id) {
            rec.state = DownloadState::Completed;
            rec.progress = 1.0;
            rec.local_path = Some(final_path.to_string_lossy().to_string());
            rec.size_bytes = Some(bytes);
            rec.error_text = None;
        }
        self.save_records().await;
    }

    fn part_file_path(&self, item_id: &str) -> PathBuf {
        let safe: String = item_id
            .chars()
            .map(|c| if c.is_ascii_alphanumeric() { c } else { '_' })
            .collect();
        self.downloads_dir.join(format!("{safe}.part"))
    }

    fn final_file_path(&self, item_id: &str, ext: &str) -> PathBuf {
        let safe: String = item_id
            .chars()
            .map(|c| if c.is_ascii_alphanumeric() { c } else { '_' })
            .collect();
        let clean_ext: String = ext.chars().filter(|c| c.is_ascii_alphanumeric()).collect();
        self.downloads_dir.join(format!(
            "{safe}.{}",
            if clean_ext.is_empty() {
                "bin"
            } else {
                &clean_ext
            }
        ))
    }

    async fn save_records(&self) {
        let list = self.list_records().await;
        if let Ok(json) = serde_json::to_string(&list) {
            let _ = self.db.set_blob(DOWNLOADS_BUCKET, &json);
        }
        let _ = self.events.send(AppEvent::DownloadsUpdated(list));
    }

    async fn save_rules(&self) {
        let list = self.list_rules().await;
        if let Ok(json) = serde_json::to_string(&list) {
            let _ = self.prefs.set_string(keys::SMART_RULES, Some(&json));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn queues_pauses_resumes_and_tracks_offline_progress() {
        let dir = tempfile::tempdir().unwrap();
        let db = Arc::new(SqliteStore::open_in_memory().unwrap());
        let prefs = Arc::new(PrefsStore::new(Arc::clone(&db)));
        let (tx, _) = broadcast::channel(16);
        let mgr = DownloadManager::new(db, prefs, dir.path().to_path_buf(), tx);

        let item = BaseItem {
            id: "mov1".into(),
            name: Some("Arrival".into()),
            item_type: Some("Movie".into()),
            ..Default::default()
        };
        mgr.start(item).await;
        let list = mgr.list_records().await;
        assert_eq!(list.len(), 1);
        assert_eq!(list[0].state, DownloadState::Queued);

        mgr.pause("mov1").await;
        assert_eq!(mgr.list_records().await[0].state, DownloadState::Paused);

        mgr.record_offline_progress("mov1", 123_456_789, true).await;
        let rec = &mgr.list_records().await[0];
        assert!(rec.needs_sync);
        assert!(rec.local_played);
        assert_eq!(rec.position_ticks, Some(123_456_789));
    }
}
