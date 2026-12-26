use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::jellyfin::models::{BaseItem, ChapterMarker, LyricLine, MediaSegment};
use crate::state::app_state::SessionSnapshot;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TrackOption {
    pub id: i32,
    pub jellyfin_index: Option<i32>,
    pub title: String,
    pub language: Option<String>,
    pub codec: Option<String>,
    pub channels: Option<i32>,
    pub is_default: bool,
    pub is_forced: bool,
    pub is_external: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct PlayerSnapshot {
    pub active: bool,
    pub item_id: Option<String>,
    pub title: String,
    pub subtitle: Option<String>,
    pub is_live: bool,
    pub is_playing: bool,
    pub is_paused: bool,
    pub is_buffering: bool,
    pub position_secs: f64,
    pub duration_secs: f64,
    pub buffered_secs: f64,
    pub rate: f64,
    pub volume: i32,
    pub muted: bool,
    pub aspect_mode: String,
    pub video_zoom: f64,
    pub deinterlace: bool,
    pub night_mode: bool,
    pub passthrough: bool,
    pub audio_delay_ms: i32,
    pub sub_delay_ms: i32,
    pub audio_tracks: Vec<TrackOption>,
    pub sub_tracks: Vec<TrackOption>,
    pub selected_audio_id: Option<i32>,
    pub selected_sub_id: Option<i32>,
    pub chapters: Vec<ChapterMarker>,
    pub segments: Vec<MediaSegment>,
    pub active_segment: Option<MediaSegment>,
    pub up_next_item: Option<BaseItem>,
    /// An episode is playing: the player shows ⏮ previous / ⏭ next episode buttons.
    #[serde(default)]
    pub is_episode: bool,
    /// There's an episode before this one (⏮ otherwise just restarts this one).
    #[serde(default)]
    pub has_previous: bool,
    pub up_next_countdown_secs: Option<i32>,
    pub sleep_remaining_secs: Option<i32>,
    pub still_watching_prompt: bool,
    pub is_direct_play: bool,
    pub playback_method: String,
    pub hwdec: Option<String>,
    pub video_codec: Option<String>,
    pub video_range: Option<String>,
    pub colorspace_hint: bool,
    pub use_child_hwnd_fallback: bool,
    #[serde(default)]
    pub video_aspect: Option<f64>,
    #[serde(default)]
    pub video_width: Option<i32>,
    #[serde(default)]
    pub video_height: Option<i32>,
    #[serde(default)]
    pub output_gamma: Option<String>,
    #[serde(default)]
    pub output_primaries: Option<String>,
    #[serde(default)]
    pub output_colormatrix: Option<String>,
    #[serde(default)]
    pub sig_peak: Option<f64>,
    #[serde(default)]
    pub estimated_fps: Option<f64>,
    #[serde(default)]
    pub dropped_frames: Option<i64>,
    #[serde(default)]
    pub quality_preset: String,
    #[serde(default)]
    pub deband: bool,
    /// The Quality picked in the player, in bits per second; None = "Maximum (original file)".
    #[serde(default)]
    pub quality_max_bitrate: Option<i32>,
    pub error: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct AudioSnapshot {
    pub active: bool,
    pub queue: Vec<BaseItem>,
    pub current_index: usize,
    pub current_item: Option<BaseItem>,
    pub station_id: Option<String>,
    pub station_name: Option<String>,
    pub shuffle: bool,
    pub repeat_mode: String,
    pub is_playing: bool,
    pub is_paused: bool,
    pub position_secs: f64,
    pub duration_secs: f64,
    pub volume: i32,
    pub dj_speaking: bool,
    pub lyrics: Vec<LyricLine>,
    pub error: Option<String>,
    /// e.g. "128 kbps" when the song isn't the untouched original.
    pub playing_quality: Option<String>,
    /// The song plays from a copy saved on this computer.
    pub playing_saved: bool,
    /// A short note when the connection struggles ("Reconnecting…").
    pub connection_note: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum DownloadState {
    Queued,
    Downloading,
    Paused,
    Completed,
    Failed,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DownloadRecord {
    pub item_id: String,
    pub item: BaseItem,
    pub state: DownloadState,
    pub progress: f32,
    pub local_path: Option<String>,
    pub size_bytes: Option<u64>,
    pub error_text: Option<String>,
    pub queued_at: i64,
    pub position_ticks: Option<i64>,
    pub local_played: bool,
    pub needs_sync: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", content = "payload", rename_all = "camelCase")]
pub enum AppEvent {
    SessionChanged(SessionSnapshot),
    RouteChanged {
        is_local: bool,
        active_url: String,
    },
    Notice {
        title: String,
        message: String,
    },
    PlayerTick(Box<PlayerSnapshot>),
    AudioTick(Box<AudioSnapshot>),
    DownloadsUpdated(Vec<DownloadRecord>),
    SyncPlayEvent {
        kind: String,
        data: Value,
    },
    RemotePlaystate {
        command: String,
        seek_ticks: Option<i64>,
    },
}
