use std::sync::atomic::{AtomicI64, Ordering};

use chrono::{DateTime, Utc};
use reqwest::Method;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use tokio::sync::RwLock;

use crate::error::HuefinResult;
use crate::jellyfin::client::JellyfinClient;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SyncPlayStatus {
    pub group: Option<Value>,
    pub clock_offset_ms: i64,
}

pub struct SyncPlayService {
    group: RwLock<Option<Value>>,
    clock_offset_ms: AtomicI64,
}

impl Default for SyncPlayService {
    fn default() -> Self {
        Self::new()
    }
}

impl SyncPlayService {
    pub fn new() -> Self {
        Self {
            group: RwLock::new(None),
            clock_offset_ms: AtomicI64::new(0),
        }
    }

    pub async fn status(&self) -> SyncPlayStatus {
        SyncPlayStatus {
            group: self.group.read().await.clone(),
            clock_offset_ms: self.clock_offset_ms.load(Ordering::Relaxed),
        }
    }

    pub async fn set_group_state(&self, group: Option<Value>) {
        *self.group.write().await = group;
    }

    pub fn offset_ms(&self) -> i64 {
        self.clock_offset_ms.load(Ordering::Relaxed)
    }

    /// Computes server - local clock offset in milliseconds using 3 RTT samples against `GET GetUtcTime`.
    pub async fn sync_clock(&self, client: &JellyfinClient) -> i64 {
        let mut samples = Vec::with_capacity(3);
        for _ in 0..3 {
            let t0 = Utc::now().timestamp_millis();
            if let Ok(v) = client.get::<Value>("GetUtcTime", &[]).await {
                let t1 = Utc::now().timestamp_millis();
                let rec = v
                    .get("RequestReceptionTime")
                    .and_then(|x| x.as_str())
                    .and_then(|s| DateTime::parse_from_rfc3339(s).ok())
                    .map(|d| d.timestamp_millis());
                let tx = v
                    .get("ResponseTransmissionTime")
                    .and_then(|x| x.as_str())
                    .and_then(|s| DateTime::parse_from_rfc3339(s).ok())
                    .map(|d| d.timestamp_millis());
                if let (Some(r), Some(t)) = (rec, tx) {
                    let server_mid = (r + t) / 2;
                    let client_mid = (t0 + t1) / 2;
                    samples.push(server_mid - client_mid);
                }
            }
        }
        if !samples.is_empty() {
            samples.sort_unstable();
            let median = samples[samples.len() / 2];
            self.clock_offset_ms.store(median, Ordering::Relaxed);
        }
        self.offset_ms()
    }

    pub async fn list_groups(&self, client: &JellyfinClient) -> HuefinResult<Vec<Value>> {
        client.get("SyncPlay/List", &[]).await
    }

    pub async fn create_group(
        &self,
        client: &JellyfinClient,
        group_name: &str,
    ) -> HuefinResult<()> {
        self.sync_clock(client).await;
        client
            .send_raw(
                "SyncPlay/New",
                &[],
                Method::POST,
                Some(json!({ "GroupName": group_name })),
                None,
            )
            .await?;
        Ok(())
    }

    pub async fn set_new_queue(
        &self,
        client: &JellyfinClient,
        item_ids: Vec<String>,
        playing_item_position: i32,
        start_position_ticks: i64,
    ) -> HuefinResult<()> {
        client
            .send_raw(
                "SyncPlay/SetNewQueue",
                &[],
                Method::POST,
                Some(json!({
                    "PlayingQueue": item_ids,
                    "PlayingItemPosition": playing_item_position,
                    "StartPositionTicks": start_position_ticks,
                })),
                None,
            )
            .await?;
        Ok(())
    }

    pub async fn join_group(&self, client: &JellyfinClient, group_id: &str) -> HuefinResult<()> {
        self.sync_clock(client).await;
        client
            .send_raw(
                "SyncPlay/Join",
                &[],
                Method::POST,
                Some(json!({ "GroupId": group_id })),
                None,
            )
            .await?;
        Ok(())
    }

    pub async fn leave_group(&self, client: &JellyfinClient) -> HuefinResult<()> {
        *self.group.write().await = None;
        client
            .send_raw("SyncPlay/Leave", &[], Method::POST, None, None)
            .await?;
        Ok(())
    }

    pub async fn pause(&self, client: &JellyfinClient) -> HuefinResult<()> {
        client
            .send_raw("SyncPlay/Pause", &[], Method::POST, None, None)
            .await?;
        Ok(())
    }

    pub async fn unpause(&self, client: &JellyfinClient) -> HuefinResult<()> {
        client
            .send_raw("SyncPlay/Unpause", &[], Method::POST, None, None)
            .await?;
        Ok(())
    }

    pub async fn seek(&self, client: &JellyfinClient, position_ticks: i64) -> HuefinResult<()> {
        client
            .send_raw(
                "SyncPlay/Seek",
                &[],
                Method::POST,
                Some(json!({ "PositionTicks": position_ticks })),
                None,
            )
            .await?;
        Ok(())
    }

    pub async fn ping(&self, client: &JellyfinClient, ping_ms: i64) -> HuefinResult<()> {
        client
            .send_raw(
                "SyncPlay/Ping",
                &[],
                Method::POST,
                Some(json!({ "Ping": ping_ms })),
                None,
            )
            .await?;
        Ok(())
    }

    pub async fn ready(
        &self,
        client: &JellyfinClient,
        when_iso: &str,
        position_ticks: i64,
        is_playing: bool,
        playlist_item_id: &str,
    ) -> HuefinResult<()> {
        client
            .send_raw(
                "SyncPlay/Ready",
                &[],
                Method::POST,
                Some(json!({
                    "When": when_iso,
                    "PositionTicks": position_ticks,
                    "IsPlaying": is_playing,
                    "PlaylistItemId": playlist_item_id,
                })),
                None,
            )
            .await?;
        Ok(())
    }
}
