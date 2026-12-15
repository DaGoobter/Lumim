use std::collections::HashSet;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicI32, Ordering};
use std::time::Duration;

use rand::seq::SliceRandom;
use serde_json::json;
use tokio::sync::{Mutex, RwLock, broadcast};
use tokio::task::JoinHandle;

use crate::error::HuefinResult;
use crate::events::{AppEvent, AudioSnapshot};
use crate::jellyfin::client::JellyfinClient;
use crate::jellyfin::models::{BaseItem, LyricLine};
use crate::player::dj_voice::{DjVoiceService, VolumeDuckTarget};
use crate::player::mpv_ffi::{
    MPV_END_FILE_REASON_EOF, MPV_EVENT_END_FILE, MPV_EVENT_NONE, MpvInstance, MpvLibrary,
};
use crate::player::stations::{ActiveStation, QueueEntry};
use crate::state::prefs::PrefsStore;

struct InnerAudioState {
    active: bool,
    entries: Vec<QueueEntry>,
    original_order: Vec<QueueEntry>,
    current_index: usize,
    station: Option<Arc<ActiveStation>>,
    shuffle: bool,
    repeat_mode: String,
    is_playing: bool,
    is_paused: bool,
    position_secs: f64,
    duration_secs: f64,
    dj_speaking: bool,
    lyrics: Vec<LyricLine>,
    error: Option<String>,
    played_ids: HashSet<String>,
}

impl Default for InnerAudioState {
    fn default() -> Self {
        Self {
            active: false,
            entries: Vec::new(),
            original_order: Vec::new(),
            current_index: 0,
            station: None,
            shuffle: false,
            repeat_mode: "off".into(),
            is_playing: false,
            is_paused: false,
            position_secs: 0.0,
            duration_secs: 0.0,
            dj_speaking: false,
            lyrics: Vec::new(),
            error: None,
            played_ids: HashSet::new(),
        }
    }
}

pub struct AudioPlayer {
    prefs: Arc<PrefsStore>,
    events: broadcast::Sender<AppEvent>,
    dj_voice: Arc<DjVoiceService>,
    user_volume: AtomicI32,
    stop_ticker: AtomicBool,
    client: RwLock<Option<JellyfinClient>>,
    mpv: Arc<std::sync::Mutex<Option<MpvInstance>>>,
    state: RwLock<InnerAudioState>,
    loop_handle: Mutex<Option<JoinHandle<()>>>,
}

impl VolumeDuckTarget for AudioPlayer {
    fn set_duck_volume(&self, volume: i32) {
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            mpv.set_double("volume", volume.clamp(0, 100) as f64);
        }
    }

    fn current_user_volume(&self) -> i32 {
        self.user_volume.load(Ordering::Relaxed)
    }
}

impl AudioPlayer {
    pub fn new(
        prefs: Arc<PrefsStore>,
        events: broadcast::Sender<AppEvent>,
        dj_voice: Arc<DjVoiceService>,
    ) -> Arc<Self> {
        Arc::new(Self {
            prefs,
            events,
            dj_voice,
            user_volume: AtomicI32::new(100),
            stop_ticker: AtomicBool::new(false),
            client: RwLock::new(None),
            mpv: Arc::new(std::sync::Mutex::new(None)),
            state: RwLock::new(InnerAudioState::default()),
            loop_handle: Mutex::new(None),
        })
    }

    pub async fn snapshot(&self) -> AudioSnapshot {
        let st = self.state.read().await;
        let current_item = st.entries.get(st.current_index).map(|e| e.item.clone());
        AudioSnapshot {
            active: st.active,
            queue: st.entries.iter().map(|e| e.item.clone()).collect(),
            current_index: st.current_index,
            current_item,
            station_id: st.station.as_ref().map(|s| s.id.clone()),
            station_name: st.station.as_ref().map(|s| s.name.clone()),
            shuffle: st.shuffle,
            repeat_mode: st.repeat_mode.clone(),
            is_playing: st.is_playing,
            is_paused: st.is_paused,
            position_secs: st.position_secs,
            duration_secs: st.duration_secs,
            volume: self.user_volume.load(Ordering::Relaxed),
            dj_speaking: st.dj_speaking,
            lyrics: st.lyrics.clone(),
            error: st.error.clone(),
        }
    }

    pub async fn play_tracks(
        self: &Arc<Self>,
        client: JellyfinClient,
        items: Vec<BaseItem>,
        start_index: usize,
    ) -> HuefinResult<()> {
        *self.client.write().await = Some(client.clone());
        let entries: Vec<QueueEntry> = items
            .into_iter()
            .map(|item| QueueEntry { item, intro: None })
            .collect();
        self.start_queue(client, entries, start_index, None).await
    }

    pub async fn play_station(
        self: &Arc<Self>,
        client: JellyfinClient,
        station_id: &str,
        library_id: Option<String>,
    ) -> HuefinResult<()> {
        let Some(station) = ActiveStation::from_id(station_id, library_id) else {
            return Err(crate::error::HuefinError::NotFound);
        };
        self.start_station_inner(client, Arc::new(station)).await
    }

    pub async fn play_radio(
        self: &Arc<Self>,
        client: JellyfinClient,
        name: String,
        seed_id: String,
    ) -> HuefinResult<()> {
        let station = Arc::new(ActiveStation::radio(name, seed_id));
        self.start_station_inner(client, station).await
    }

    async fn start_station_inner(
        self: &Arc<Self>,
        client: JellyfinClient,
        station: Arc<ActiveStation>,
    ) -> HuefinResult<()> {
        *self.client.write().await = Some(client.clone());
        let batch = station.refill(&client, &HashSet::new()).await;
        if batch.is_empty() {
            return Err(crate::error::HuefinError::Message(
                "No matching tracks found for this station.".into(),
            ));
        }
        self.start_queue(client, batch, 0, Some(station)).await
    }

    async fn start_queue(
        self: &Arc<Self>,
        client: JellyfinClient,
        entries: Vec<QueueEntry>,
        start_index: usize,
        station: Option<Arc<ActiveStation>>,
    ) -> HuefinResult<()> {
        if entries.is_empty() {
            return Ok(());
        }
        let idx = start_index.min(entries.len() - 1);
        {
            let mut st = self.state.write().await;
            st.active = true;
            st.entries = entries.clone();
            st.original_order = entries;
            st.current_index = idx;
            st.station = station;
            st.shuffle = false;
            st.played_ids.clear();
            st.error = None;
        }
        self.ensure_ticker().await;
        self.load_current_track(&client).await
    }

    async fn load_current_track(self: &Arc<Self>, client: &JellyfinClient) -> HuefinResult<()> {
        let entry = {
            let mut st = self.state.write().await;
            let Some(e) = st.entries.get(st.current_index).cloned() else {
                return Ok(());
            };
            st.played_ids.insert(e.item.id.clone());
            st.position_secs = 0.0;
            st.duration_secs = e
                .item
                .run_time_ticks
                .map(|t| t as f64 / 10_000_000.0)
                .unwrap_or(0.0);
            st.lyrics.clear();
            st.error = None;
            e
        };

        let audio_url = client.audio_url(&entry.item.id)?;
        let load_res = self.ensure_and_load_mpv(&audio_url);
        if let Err(err) = load_res {
            let mut st = self.state.write().await;
            st.error = Some(err.to_string());
            st.is_playing = false;
            drop(st);
            self.emit_snapshot().await;
            return Err(err);
        }

        {
            let mut st = self.state.write().await;
            st.is_playing = true;
            st.is_paused = false;
        }
        self.emit_snapshot().await;

        // Fetch lyrics & report playback start asynchronously
        let cli = client.clone();
        let this = Arc::clone(self);
        let item_id = entry.item.id.clone();
        tokio::spawn(async move {
            cli.report_playback(
                "Sessions/Playing",
                json!({
                    "ItemId": item_id,
                    "IsPaused": false,
                    "PositionTicks": 0,
                    "PlayMethod": "DirectStream",
                }),
            )
            .await;
            if let Some(lyrics) = cli.lyrics(&item_id).await {
                this.state.write().await.lyrics = lyrics;
                this.emit_snapshot().await;
            }
        });

        if let Some(intro) = entry.intro {
            let this = Arc::clone(self);
            tokio::spawn(async move {
                this.state.write().await.dj_speaking = true;
                this.emit_snapshot().await;
                let duck: Arc<dyn VolumeDuckTarget> = this.clone();
                let server = this.client.read().await.clone();
                this.dj_voice
                    .speak_with_ducking(&this.prefs, &intro, Some(duck), server.as_ref())
                    .await;
                this.state.write().await.dj_speaking = false;
                this.emit_snapshot().await;
            });
        }

        self.maybe_refill_station(client).await;
        Ok(())
    }

    fn ensure_and_load_mpv(&self, url: &str) -> HuefinResult<()> {
        let mut guard = self.mpv.lock().unwrap();
        if guard.is_none() {
            let lib = MpvLibrary::try_load()?;
            let inst = MpvInstance::create(lib)?;
            let _ = inst.set_option_string("vo", "null");
            let _ = inst.set_option_string("vid", "no");
            let _ = inst.set_option_string("audio-display", "no");
            let _ = inst.set_option_string("gapless-audio", "yes");
            inst.initialize()?;
            inst.set_double("volume", self.user_volume.load(Ordering::Relaxed) as f64);
            *guard = Some(inst);
        }
        let mpv = guard.as_ref().unwrap();
        mpv.set_flag("pause", false);
        mpv.command(&["loadfile", url, "replace"])
    }

    async fn maybe_refill_station(&self, client: &JellyfinClient) {
        let (station, remaining, exclude) = {
            let st = self.state.read().await;
            let rem = st.entries.len().saturating_sub(st.current_index + 1);
            (st.station.clone(), rem, st.played_ids.clone())
        };
        if let Some(st_ref) = station
            && remaining <= 4
        {
            let more = st_ref.refill(client, &exclude).await;
            if !more.is_empty() {
                let mut st = self.state.write().await;
                st.entries.extend(more);
            }
        }
    }

    pub async fn next(self: &Arc<Self>) -> HuefinResult<()> {
        let Some(client) = self.client.read().await.clone() else {
            return Ok(());
        };
        let should_stop = {
            let mut st = self.state.write().await;
            if st.entries.is_empty() {
                true
            } else if st.repeat_mode == "one" {
                false
            } else if st.current_index + 1 < st.entries.len() {
                st.current_index += 1;
                false
            } else if st.repeat_mode == "all" {
                st.current_index = 0;
                false
            } else {
                true
            }
        };
        if should_stop {
            self.stop().await;
            return Ok(());
        }
        self.load_current_track(&client).await
    }

    pub async fn previous(self: &Arc<Self>) -> HuefinResult<()> {
        let Some(client) = self.client.read().await.clone() else {
            return Ok(());
        };
        let pos = { self.state.read().await.position_secs };
        if pos > 3.0 {
            self.seek(0.0).await;
            return Ok(());
        }
        {
            let mut st = self.state.write().await;
            if st.current_index > 0 {
                st.current_index -= 1;
            }
        }
        self.load_current_track(&client).await
    }

    // ---- Queue management (the Queue panel: jump, remove, reorder, play next, add, clear) ----

    /// Keeps the unshuffled order in step after an edit: without shuffle it simply is the queue.
    fn sync_original(st: &mut InnerAudioState) {
        if !st.shuffle {
            st.original_order = st.entries.clone();
        }
    }

    /// Jumps to a song in the queue and plays it.
    pub async fn play_index(self: &Arc<Self>, index: usize) -> HuefinResult<()> {
        let Some(client) = self.client.read().await.clone() else {
            return Ok(());
        };
        {
            let mut st = self.state.write().await;
            if index >= st.entries.len() {
                return Ok(());
            }
            st.current_index = index;
        }
        self.load_current_track(&client).await
    }

    /// Takes a song out of the queue. The song that's playing can't be removed (skip it instead).
    pub async fn remove_at(&self, index: usize) {
        {
            let mut st = self.state.write().await;
            if index >= st.entries.len() || index == st.current_index {
                return;
            }
            let removed = st.entries.remove(index);
            if index < st.current_index {
                st.current_index -= 1;
            }
            if st.shuffle {
                if let Some(pos) = st
                    .original_order
                    .iter()
                    .position(|e| e.item.id == removed.item.id)
                {
                    st.original_order.remove(pos);
                }
            } else {
                Self::sync_original(&mut st);
            }
        }
        self.emit_snapshot().await;
    }

    /// Moves a song to another place in the queue (the playing song keeps playing wherever it lands).
    pub async fn move_item(&self, from: usize, to: usize) {
        {
            let mut st = self.state.write().await;
            let len = st.entries.len();
            if from >= len || to >= len || from == to {
                return;
            }
            let cur = st.current_index;
            let entry = st.entries.remove(from);
            st.entries.insert(to, entry);
            st.current_index = moved_current_index(cur, from, to);
            Self::sync_original(&mut st);
        }
        self.emit_snapshot().await;
    }

    /// Puts songs right after the one playing ("Play next"), or at the end of the queue ("Add to queue").
    /// With nothing playing, they simply start.
    pub async fn enqueue(
        self: &Arc<Self>,
        client: JellyfinClient,
        items: Vec<BaseItem>,
        next: bool,
    ) -> HuefinResult<()> {
        if items.is_empty() {
            return Ok(());
        }
        let active = self.state.read().await.active;
        if !active {
            return self.play_tracks(client, items, 0).await;
        }
        {
            let mut st = self.state.write().await;
            let added: Vec<QueueEntry> = items
                .into_iter()
                .map(|item| QueueEntry { item, intro: None })
                .collect();
            if next {
                let at = (st.current_index + 1).min(st.entries.len());
                for (k, e) in added.iter().cloned().enumerate() {
                    st.entries.insert(at + k, e);
                }
            } else {
                st.entries.extend(added.iter().cloned());
            }
            if st.shuffle {
                st.original_order.extend(added);
            } else {
                Self::sync_original(&mut st);
            }
        }
        self.emit_snapshot().await;
        Ok(())
    }

    /// Clears everything after the song that's playing. A station stops adding songs too.
    pub async fn clear_upcoming(&self) {
        {
            let mut st = self.state.write().await;
            let keep = (st.current_index + 1).min(st.entries.len());
            st.entries.truncate(keep);
            st.station = None;
            if st.shuffle {
                let ids: HashSet<String> = st.entries.iter().map(|e| e.item.id.clone()).collect();
                st.original_order.retain(|e| ids.contains(&e.item.id));
            } else {
                Self::sync_original(&mut st);
            }
        }
        self.emit_snapshot().await;
    }

    pub async fn toggle_pause(&self) {
        let paused = {
            let mut st = self.state.write().await;
            st.is_paused = !st.is_paused;
            st.is_paused
        };
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            mpv.set_flag("pause", paused);
        }
        self.emit_snapshot().await;
    }

    pub async fn seek(&self, secs: f64) {
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            let s = secs.max(0.0).to_string();
            let _ = mpv.command(&["seek", &s, "absolute"]);
        }
        self.state.write().await.position_secs = secs.max(0.0);
        self.emit_snapshot().await;
    }

    pub async fn set_volume(&self, volume: i32) {
        let v = volume.clamp(0, 100);
        self.user_volume.store(v, Ordering::Relaxed);
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            mpv.set_double("volume", v as f64);
        }
        self.emit_snapshot().await;
    }

    pub async fn set_shuffle(&self, on: bool) {
        {
            let mut st = self.state.write().await;
            if st.shuffle == on || st.entries.is_empty() {
                st.shuffle = on;
                return;
            }
            st.shuffle = on;
            let cur_id = st.entries.get(st.current_index).map(|e| e.item.id.clone());
            if on {
                let cur_idx = st.current_index;
                let cur = st.entries.remove(cur_idx);
                st.entries.shuffle(&mut rand::rng());
                st.entries.insert(0, cur);
                st.current_index = 0;
            } else {
                st.entries = st.original_order.clone();
                if let Some(id) = cur_id
                    && let Some(pos) = st.entries.iter().position(|e| e.item.id == id)
                {
                    st.current_index = pos;
                }
            }
        }
        self.emit_snapshot().await;
    }

    pub async fn cycle_repeat(&self) {
        {
            let mut st = self.state.write().await;
            st.repeat_mode = match st.repeat_mode.as_str() {
                "off" => "all".into(),
                "all" => "one".into(),
                _ => "off".into(),
            };
        }
        self.emit_snapshot().await;
    }

    pub async fn stop(&self) {
        self.stop_ticker.store(true, Ordering::Relaxed);
        if let Some(h) = self.loop_handle.lock().await.take() {
            h.abort();
        }
        if let Ok(mut guard) = self.mpv.lock() {
            *guard = None;
        }
        let (item_id, pos_ticks, client) = {
            let mut st = self.state.write().await;
            let id = st.entries.get(st.current_index).map(|e| e.item.id.clone());
            let ticks = (st.position_secs * 10_000_000.0) as i64;
            *st = InnerAudioState::default();
            (id, ticks, self.client.read().await.clone())
        };
        if let (Some(c), Some(id)) = (client, item_id) {
            c.report_playback(
                "Sessions/Playing/Stopped",
                json!({ "ItemId": id, "PositionTicks": pos_ticks }),
            )
            .await;
        }
        self.emit_snapshot().await;
    }

    async fn ensure_ticker(self: &Arc<Self>) {
        self.stop_ticker.store(false, Ordering::Relaxed);
        let mut handle_guard = self.loop_handle.lock().await;
        if handle_guard.is_some() {
            return;
        }
        let this = Arc::clone(self);
        *handle_guard = Some(tokio::spawn(async move {
            let mut interval = tokio::time::interval(Duration::from_millis(250));
            let mut report_ticks = 0u32;
            loop {
                interval.tick().await;
                if this.stop_ticker.load(Ordering::Relaxed) {
                    break;
                }
                let (ended, pos, dur, paused) = {
                    let guard = this.mpv.lock().unwrap();
                    let Some(mpv) = guard.as_ref() else {
                        continue;
                    };
                    let mut ended = false;
                    loop {
                        let ev = mpv.wait_event(0.0);
                        if ev.event_id == MPV_EVENT_NONE {
                            break;
                        }
                        // Only a song that played to its end moves on (loading the next one also sends END_FILE).
                        if ev.event_id == MPV_EVENT_END_FILE
                            && ev.end_reason == MPV_END_FILE_REASON_EOF
                        {
                            ended = true;
                        }
                    }
                    let pos = mpv.get_double("time-pos").unwrap_or(0.0);
                    let dur = mpv.get_double("duration").unwrap_or(0.0);
                    let paused = mpv.get_flag("pause").unwrap_or(false);
                    (ended, pos, dur, paused)
                };

                {
                    let mut st = this.state.write().await;
                    st.position_secs = pos;
                    if dur > 0.0 {
                        st.duration_secs = dur;
                    }
                    st.is_paused = paused;
                }
                this.emit_snapshot().await;

                report_ticks += 1;
                if report_ticks.is_multiple_of(20)
                    && let Some(c) = this.client.read().await.clone()
                    && let Some(id) = this
                        .state
                        .read()
                        .await
                        .entries
                        .get(this.state.read().await.current_index)
                        .map(|e| e.item.id.clone())
                {
                    c.report_playback(
                        "Sessions/Playing/Progress",
                        json!({
                            "ItemId": id,
                            "PositionTicks": (pos * 10_000_000.0) as i64,
                            "IsPaused": paused,
                        }),
                    )
                    .await;
                }

                if ended {
                    let _ = this.next().await;
                }
            }
        }));
    }

    async fn emit_snapshot(&self) {
        let snap = self.snapshot().await;
        let _ = self.events.send(AppEvent::AudioTick(Box::new(snap)));
    }
}

/// Where the playing song ends up after the song at `from` moves to `to`.
fn moved_current_index(cur: usize, from: usize, to: usize) -> usize {
    if from == cur {
        to
    } else if from < cur && to >= cur {
        cur - 1
    } else if from > cur && to <= cur {
        cur + 1
    } else {
        cur
    }
}

#[cfg(test)]
mod queue_tests {
    use super::moved_current_index;

    /// Moves a list the same way the queue does and checks the playing song is still tracked.
    fn check(len: usize, cur: usize, from: usize, to: usize) {
        let mut v: Vec<usize> = (0..len).collect();
        let x = v.remove(from);
        v.insert(to, x);
        let new_cur = moved_current_index(cur, from, to);
        assert_eq!(v[new_cur], cur, "len {len} cur {cur} from {from} to {to}");
    }

    #[test]
    fn playing_song_is_followed_through_every_move() {
        for len in 1..7 {
            for cur in 0..len {
                for from in 0..len {
                    for to in 0..len {
                        check(len, cur, from, to);
                    }
                }
            }
        }
    }
}
