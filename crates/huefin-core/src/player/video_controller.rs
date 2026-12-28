use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicI32, AtomicUsize, Ordering};
use std::time::{Duration, Instant};

use serde_json::json;
use tokio::sync::{RwLock, broadcast};
use tokio::task::JoinHandle;

use crate::downloads::manager::DownloadManager;
use crate::error::{HuefinError, HuefinResult};
use crate::events::{AppEvent, PlayerSnapshot, TrackOption};
use crate::jellyfin::client::JellyfinClient;
use crate::jellyfin::models::{BaseItem, ChapterMarker, MediaSegment, MediaSource, MediaStream};
use crate::media::diary::{PlaybackDiary, problem_reports_enabled};
use crate::media::subtitle_style::SubtitleStyleSettings;
use crate::media::track_prefs::{self, TrackInfo};
use crate::player::mpv_ffi::{
    MPV_END_FILE_REASON_EOF, MPV_EVENT_END_FILE, MPV_EVENT_FILE_LOADED, MPV_EVENT_NONE,
    MPV_EVENT_PLAYBACK_RESTART, MPV_EVENT_VIDEO_RECONFIG, MpvInstance, MpvLibrary, MpvRenderTarget,
};
use crate::state::prefs::{PrefsStore, keys};

/// "Are you still watching?" only asks after this many episodes started on their own in a row...
pub const STILL_WATCHING_EPISODES: i32 = 3;
/// ...and this long without anyone touching the player (no key, click, mouse or remote).
pub const STILL_WATCHING_IDLE_SECS: u64 = 2 * 3600;
pub const STILL_WATCHING_LIVE_SECS: u64 = 3 * 3600;
pub const STILL_WATCHING_PROMPT_SECS: u64 = 60;
const PREFETCH_DEDUP_SECS: u64 = 60;
const PREFETCH_TTL_SECS: u64 = 120;

pub trait AwakeGuard: Send + Sync {
    fn set_keep_awake(&self, keep_awake: bool);
}

pub struct NoopAwakeGuard;

impl AwakeGuard for NoopAwakeGuard {
    fn set_keep_awake(&self, _keep_awake: bool) {}
}

pub trait VideoSurfaceHost: Send + Sync {
    fn attach_swapchain(&self, swapchain_ptr: usize);
    fn detach_swapchain(&self);
    /// Linux: draw this mpv instance's video inside the app's window, underneath the app's own controls.
    /// Returns what to run before the instance is destroyed. Called after mpv starts and before a file loads.
    fn attach_render(&self, _target: MpvRenderTarget) -> HuefinResult<Box<dyn FnOnce() + Send>> {
        Err(HuefinError::Engine(
            "drawing video in the app's window isn't available here".into(),
        ))
    }
}

pub struct NoopVideoSurfaceHost;

impl VideoSurfaceHost for NoopVideoSurfaceHost {
    fn attach_swapchain(&self, _swapchain_ptr: usize) {}
    fn detach_swapchain(&self) {}
}

#[derive(Debug, Clone, Default)]
pub struct VideoSurfaceConfig {
    pub wid: Option<i64>,
    pub use_child_hwnd_fallback: bool,
    pub width: u32,
    pub height: u32,
    /// Linux on a Wayland desktop: HDR and Dolby Vision videos play in mpv's own full-screen window, drawn
    /// natively on Wayland, so the screen can switch into HDR. (A window embedded in the app goes through
    /// XWayland, which has no HDR.) SDR videos still play inside the app.
    pub hdr_own_window: bool,
    /// Play in mpv's own window: set for every video when the app itself runs natively on Wayland, and
    /// worked out per video from `hdr_own_window` otherwise.
    pub own_window: bool,
    /// Linux: the app draws the video itself (`VideoSurfaceHost::attach_render`), so the app's controls sit on
    /// top of it. An mpv window embedded with `wid` always covers them.
    pub app_draws_video: bool,
}

/// True for HDR10, HDR10+, HLG and Dolby Vision (Jellyfin's VideoRange / VideoRangeType values).
pub fn is_hdr_range(range: Option<&str>) -> bool {
    match range {
        Some(r) => {
            let r = r.trim();
            !r.is_empty() && !r.eq_ignore_ascii_case("SDR") && !r.eq_ignore_ascii_case("Unknown")
        }
        None => false,
    }
}

#[derive(Default)]
struct InnerVideoState {
    active: bool,
    item: Option<BaseItem>,
    media_source_id: Option<String>,
    play_session_id: Option<String>,
    live_stream_id: Option<String>,
    is_live: bool,
    is_playing: bool,
    is_paused: bool,
    is_buffering: bool,
    position_secs: f64,
    duration_secs: f64,
    buffered_secs: f64,
    rate: f64,
    volume: i32,
    muted: bool,
    aspect_mode: String,
    video_zoom: f64,
    deinterlace: bool,
    night_mode: bool,
    passthrough: bool,
    audio_delay_ms: i32,
    sub_delay_ms: i32,
    audio_tracks: Vec<TrackOption>,
    sub_tracks: Vec<TrackOption>,
    selected_audio_id: Option<i32>,
    selected_sub_id: Option<i32>,
    external_sub_urls: Vec<(String, String)>,
    chapters: Vec<ChapterMarker>,
    segments: Vec<MediaSegment>,
    skipped_segments: HashSet<String>,
    segment_entered_at: Option<(String, Instant)>,
    up_next_item: Option<BaseItem>,
    previous_item: Option<BaseItem>,
    sleep_deadline: Option<Instant>,
    /// Episodes that started by themselves (autoplay) since someone last touched the player.
    episodes_since_confirm: i32,
    /// When someone last touched the player (key, click, mouse, remote) or started something themselves.
    session_started_at: Option<Instant>,
    /// The next start is autoplay at the end of an episode, not someone's pick.
    autoplay_next: bool,
    still_watching_since: Option<Instant>,
    is_direct_play: bool,
    playback_method: String,
    hwdec: Option<String>,
    video_codec: Option<String>,
    video_range: Option<String>,
    video_aspect: Option<f64>,
    video_width: Option<i32>,
    video_height: Option<i32>,
    output_gamma: Option<String>,
    output_primaries: Option<String>,
    output_colormatrix: Option<String>,
    sig_peak: Option<f64>,
    estimated_fps: Option<f64>,
    dropped_frames: Option<i64>,
    quality_preset: String,
    deband: bool,
    diary: Option<PlaybackDiary>,
    is_offline: bool,
    /// Quality picked in the player (bits per second) for this time in the player: next episodes keep it,
    /// closing the player forgets it. None = "Maximum (original file)", i.e. whatever Settings says.
    quality_override: Option<i32>,
    error: Option<String>,
}

/// The player's Quality menu, the same on every Huefin app. None = "Maximum (original file)" (the Settings
/// maximum, so the original file plays whenever it can).
pub const QUALITY_CHOICES: [(&str, Option<i32>); 7] = [
    ("Maximum (original file)", None),
    ("40 Mbps", Some(40_000_000)),
    ("20 Mbps", Some(20_000_000)),
    ("10 Mbps", Some(10_000_000)),
    ("8 Mbps", Some(8_000_000)),
    ("4 Mbps", Some(4_000_000)),
    ("2 Mbps", Some(2_000_000)),
];

/// With a Quality picked below the original file's own bitrate (or when that isn't known), play the
/// server's converted stream instead of the original file.
pub fn quality_needs_converted(quality: Option<i32>, source_bitrate: Option<i64>) -> bool {
    match quality {
        None => false,
        Some(q) => source_bitrate.is_none_or(|sb| sb <= 0 || sb > q as i64),
    }
}

pub struct VideoController {
    prefs: Arc<PrefsStore>,
    events: broadcast::Sender<AppEvent>,
    downloads: Arc<DownloadManager>,
    awake: Arc<dyn AwakeGuard>,
    client: RwLock<Option<JellyfinClient>>,
    surface: RwLock<VideoSurfaceConfig>,
    surface_host: std::sync::RwLock<Arc<dyn VideoSurfaceHost>>,
    attached_swapchain: AtomicUsize,
    active_fallback_mode: AtomicBool,
    /// Whether the current mpv instance plays in its own window (see `VideoSurfaceConfig::own_window`).
    active_own_window: AtomicBool,
    mpv_log_path: std::sync::Mutex<Option<PathBuf>>,
    shader_cache_dir: std::sync::Mutex<Option<PathBuf>>,
    mpv: Arc<std::sync::Mutex<Option<MpvInstance>>>,
    state: RwLock<InnerVideoState>,
    ticker: std::sync::Mutex<Option<JoinHandle<()>>>,
    stop_flag: AtomicBool,
    last_bitrate: AtomicI32,
    prefetch_cache: RwLock<HashMap<String, (Instant, Option<BaseItem>)>>,
}

impl VideoController {
    pub fn new(
        prefs: Arc<PrefsStore>,
        events: broadcast::Sender<AppEvent>,
        downloads: Arc<DownloadManager>,
        awake: Arc<dyn AwakeGuard>,
    ) -> Arc<Self> {
        let night = prefs.bool(keys::NIGHT_MODE, false);
        let pass = prefs.bool(keys::PASSTHROUGH, false);
        let fallback = prefs.appearance().use_child_hwnd_fallback;
        let volume = prefs.int(keys::PLAYER_VOLUME, 100).clamp(0, 100);
        let muted = prefs.bool(keys::PLAYER_MUTED, false);
        let quality_preset = prefs
            .string(keys::VIDEO_QUALITY_PRESET)
            .unwrap_or_else(|| "high".into());
        let deband = prefs.bool(keys::VIDEO_DEBAND, false);

        Arc::new(Self {
            prefs,
            events,
            downloads,
            awake,
            client: RwLock::new(None),
            surface: RwLock::new(VideoSurfaceConfig {
                wid: None,
                use_child_hwnd_fallback: fallback,
                width: 0,
                height: 0,
                hdr_own_window: false,
                own_window: false,
                app_draws_video: false,
            }),
            surface_host: std::sync::RwLock::new(Arc::new(NoopVideoSurfaceHost)),
            attached_swapchain: AtomicUsize::new(0),
            active_fallback_mode: AtomicBool::new(fallback),
            active_own_window: AtomicBool::new(false),
            mpv_log_path: std::sync::Mutex::new(None),
            shader_cache_dir: std::sync::Mutex::new(None),
            mpv: Arc::new(std::sync::Mutex::new(None)),
            state: RwLock::new(InnerVideoState {
                rate: 1.0,
                volume,
                muted,
                aspect_mode: "fit".into(),
                night_mode: night,
                passthrough: pass,
                quality_preset,
                deband,
                ..Default::default()
            }),
            ticker: std::sync::Mutex::new(None),
            stop_flag: AtomicBool::new(false),
            last_bitrate: AtomicI32::new(1_000_000_000),
            prefetch_cache: RwLock::new(HashMap::new()),
        })
    }

    pub fn set_surface_host(&self, host: Arc<dyn VideoSurfaceHost>) {
        if let Ok(mut guard) = self.surface_host.write() {
            *guard = host;
        }
    }

    pub fn set_mpv_log_path(&self, path: PathBuf) {
        if let Ok(mut guard) = self.mpv_log_path.lock() {
            *guard = Some(path);
        }
    }

    pub fn set_shader_cache_dir(&self, path: PathBuf) {
        if let Ok(mut guard) = self.shader_cache_dir.lock() {
            *guard = Some(path);
        }
    }

    pub fn resize_surface_sync(&self, width: u32, height: u32) {
        // Only the Windows player needs telling. (On Linux this runs on the thread that draws the video, which must
        // never wait for the player's lock.)
        if !cfg!(windows)
            || width == 0
            || height == 0
            || self.active_fallback_mode.load(Ordering::Relaxed)
        {
            return;
        }
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            mpv.set_property_string("d3d11-composition-size", &format!("{width}x{height}"));
            mpv.wakeup();
        }
    }

    fn detach_active_swapchain(&self) {
        self.attached_swapchain.store(0, Ordering::SeqCst);
        if let Ok(host) = self.surface_host.read() {
            host.detach_swapchain();
        }
    }

    fn read_swapchain_ptr(mpv: &MpvInstance, fallback_mode: bool) -> Option<usize> {
        if cfg!(windows) && !fallback_mode {
            mpv.get_int64("display-swapchain")
                .filter(|&raw| raw != 0)
                .map(|raw| raw as usize)
        } else {
            None
        }
    }

    fn apply_swapchain_ptr(&self, maybe_ptr: Option<usize>) {
        if let Some(ptr) = maybe_ptr {
            let prev = self.attached_swapchain.swap(ptr, Ordering::SeqCst);
            if prev != ptr
                && let Ok(host) = self.surface_host.read()
            {
                host.attach_swapchain(ptr);
            }
        }
    }

    pub async fn set_surface(&self, cfg: VideoSurfaceConfig) {
        *self.surface.write().await = cfg.clone();
        if self.active_own_window.load(Ordering::Relaxed) {
            // mpv is in its own window: never pull it into the app's window mid-video.
            return;
        }
        if let Some(w) = cfg.wid
            && let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            mpv.set_property_string("wid", &w.to_string());
        } else if cfg.width > 0 && cfg.height > 0 {
            self.resize_surface_sync(cfg.width, cfg.height);
        }
    }

    pub async fn snapshot(&self) -> PlayerSnapshot {
        let st = self.state.read().await;
        let surf = self.surface.read().await;
        let pos = st.position_secs;

        let active_segment = st
            .segments
            .iter()
            .find(|s| {
                let start = s.start_secs();
                let end = s.end_secs();
                pos >= start && pos < end && end > start
            })
            .cloned();

        let up_next_countdown_secs = if st.up_next_item.is_some() && st.duration_secs > 30.0 {
            let rem = (st.duration_secs - pos).ceil() as i32;
            if (0..=20).contains(&rem) {
                Some(rem)
            } else {
                None
            }
        } else {
            None
        };

        let sleep_remaining_secs = st.sleep_deadline.map(|dl| {
            dl.saturating_duration_since(Instant::now())
                .as_secs()
                .min(i32::MAX as u64) as i32
        });

        let subtitle = st.item.as_ref().and_then(|it| {
            it.episode_label()
                .or_else(|| it.production_year.map(|y| y.to_string()))
        });

        PlayerSnapshot {
            active: st.active,
            item_id: st.item.as_ref().map(|i| i.id.clone()),
            title: st
                .item
                .as_ref()
                .map(|i| i.display_title().to_string())
                .unwrap_or_default(),
            subtitle,
            is_live: st.is_live,
            is_playing: st.is_playing,
            is_paused: st.is_paused,
            is_buffering: st.is_buffering,
            position_secs: st.position_secs,
            duration_secs: st.duration_secs,
            buffered_secs: st.buffered_secs,
            rate: st.rate,
            volume: st.volume,
            muted: st.muted,
            aspect_mode: st.aspect_mode.clone(),
            video_zoom: st.video_zoom,
            deinterlace: st.deinterlace,
            night_mode: st.night_mode,
            passthrough: st.passthrough,
            audio_delay_ms: st.audio_delay_ms,
            sub_delay_ms: st.sub_delay_ms,
            audio_tracks: st.audio_tracks.clone(),
            sub_tracks: st.sub_tracks.clone(),
            selected_audio_id: st.selected_audio_id,
            selected_sub_id: st.selected_sub_id,
            chapters: st.chapters.clone(),
            segments: st.segments.clone(),
            active_segment,
            up_next_item: st.up_next_item.clone(),
            is_episode: st.item.as_ref().and_then(|i| i.item_type.as_deref()) == Some("Episode"),
            has_previous: st.previous_item.is_some(),
            up_next_countdown_secs,
            sleep_remaining_secs,
            still_watching_prompt: st.still_watching_since.is_some(),
            is_direct_play: st.is_direct_play,
            playback_method: st.playback_method.clone(),
            hwdec: st.hwdec.clone(),
            video_codec: st.video_codec.clone(),
            video_range: st.video_range.clone(),
            colorspace_hint: true,
            use_child_hwnd_fallback: surf.use_child_hwnd_fallback,
            video_aspect: st.video_aspect,
            video_width: st.video_width,
            video_height: st.video_height,
            output_gamma: st.output_gamma.clone(),
            output_primaries: st.output_primaries.clone(),
            output_colormatrix: st.output_colormatrix.clone(),
            sig_peak: st.sig_peak,
            estimated_fps: st.estimated_fps,
            dropped_frames: st.dropped_frames,
            quality_preset: st.quality_preset.clone(),
            deband: st.deband,
            quality_max_bitrate: st.quality_override,
            error: st.error.clone(),
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub async fn play_item(
        self: &Arc<Self>,
        client: Option<JellyfinClient>,
        item: BaseItem,
        start_ticks: Option<i64>,
        max_bitrate: i32,
        media_source_id: Option<String>,
    ) -> HuefinResult<()> {
        if let Some(c) = client.as_ref() {
            *self.client.write().await = Some(c.clone());
        }
        self.last_bitrate.store(max_bitrate, Ordering::Relaxed);
        let quality = self.state.read().await.quality_override;
        let max_bitrate = quality.unwrap_or(max_bitrate);

        let is_live = item.is_live_channel();
        let start_t = start_ticks.unwrap_or_else(|| if is_live { 0 } else { item.resume_ticks() });
        let start_secs = (start_t as f64 / 10_000_000.0).max(0.0);

        let offline_path = self.downloads.completed_path(&item.id).await;
        let (stream_url, source, play_session_id, is_direct, method, ext_subs) =
            if let Some(local_file) = offline_path.as_ref() {
                (
                    local_file.clone(),
                    item.media_sources.as_ref().and_then(|v| v.first().cloned()),
                    None,
                    true,
                    "Offline Direct Play".to_string(),
                    Vec::new(),
                )
            } else {
                let c = client.as_ref().ok_or(HuefinError::Unauthorized)?;
                let pb = c
                    .playback_info(
                        &item.id,
                        max_bitrate,
                        start_t,
                        None,
                        None,
                        media_source_id.as_deref(),
                        true,
                    )
                    .await?;
                let mut src = pb.media_sources.first().cloned().ok_or_else(|| {
                    HuefinError::Message("No playable media source returned.".into())
                })?;
                let mut psid = pb.play_session_id.clone();
                // A lower Quality picked in the player: the server's converted stream, not the original file.
                let want_converted = !is_live && quality_needs_converted(quality, src.bitrate);
                if want_converted
                    && src.transcoding_url.is_none()
                    && let Ok(pb2) = c
                        .playback_info(
                            &item.id,
                            max_bitrate,
                            start_t,
                            None,
                            None,
                            media_source_id.as_deref(),
                            false,
                        )
                        .await
                    && let Some(s2) = pb2.media_sources.first().cloned()
                    && s2.transcoding_url.is_some()
                {
                    if let Some(old) = psid.as_deref() {
                        c.stop_encoding(old).await;
                    }
                    src = s2;
                    psid = pb2.play_session_id.clone();
                }

                let mut ext_subs = Vec::new();
                for st in src.subtitle_streams() {
                    if st.is_external == Some(true)
                        && let Some(idx) = st.index
                    {
                        let codec = st.codec.as_deref().unwrap_or("srt");
                        if let Ok(sub_url) = c.url(
                            &format!(
                                "Videos/{}/{}/Subtitles/{idx}/Stream.{codec}",
                                item.id, src.id
                            ),
                            &[("ApiKey", c.access_token.as_deref())],
                        ) {
                            let label = st
                                .display_title
                                .clone()
                                .or_else(|| st.title.clone())
                                .unwrap_or_else(|| format!("External Subtitle {idx}"));
                            ext_subs.push((sub_url, label));
                        }
                    }
                }

                if is_live {
                    let url = if let Some(tu) = src.transcoding_url.as_deref() {
                        c.absolute_url(tu, true)
                    } else {
                        c.live_hls_url(
                            &item.id,
                            &src.id,
                            src.live_stream_id.as_deref(),
                            psid.as_deref(),
                            max_bitrate,
                            true,
                        )?
                    };
                    (
                        url,
                        Some(src),
                        psid,
                        false,
                        "Live HLS".to_string(),
                        ext_subs,
                    )
                } else if want_converted && let Some(tu) = src.transcoding_url.as_deref() {
                    (
                        c.absolute_url(tu, false),
                        Some(src.clone()),
                        psid,
                        false,
                        "Transcode".to_string(),
                        ext_subs,
                    )
                } else if src.supports_direct_play == Some(true) {
                    let url = c.direct_play_url(&item.id, &src.id, src.container.as_deref())?;
                    (
                        url,
                        Some(src),
                        psid,
                        true,
                        "Direct Play".to_string(),
                        ext_subs,
                    )
                } else if let Some(tu) = src.transcoding_url.as_deref() {
                    (
                        c.absolute_url(tu, false),
                        Some(src),
                        psid,
                        false,
                        "Transcode".to_string(),
                        ext_subs,
                    )
                } else {
                    let url = c.direct_play_url(&item.id, &src.id, src.container.as_deref())?;
                    (
                        url,
                        Some(src),
                        psid,
                        true,
                        "Direct Stream".to_string(),
                        ext_subs,
                    )
                }
            };

        let (audio_tracks, sub_tracks) = build_track_options(source.as_ref());
        let (sel_audio_jf, sel_sub_jf) = pick_initial_tracks(
            &self.prefs,
            &audio_tracks,
            &sub_tracks,
            item.series_id.as_deref(),
        );

        let vstream = source.as_ref().and_then(|s| s.video_stream());
        let video_codec = vstream.and_then(|v| v.codec.clone());
        let video_range =
            vstream.and_then(|v| v.video_range_type.clone().or_else(|| v.video_range.clone()));
        let source_id = source.as_ref().map(|s| s.id.clone());
        let live_id = source.as_ref().and_then(|s| s.live_stream_id.clone());
        let dur_secs = item
            .run_time_ticks
            .or_else(|| source.as_ref().and_then(|s| s.run_time_ticks))
            .map(|t| t as f64 / 10_000_000.0)
            .unwrap_or(0.0);

        let (chapters, segments) = if let Some(c) = client.as_ref()
            && !is_live
            && offline_path.is_none()
        {
            let (ext, segs) = tokio::join!(c.playback_extras(&item.id), c.media_segments(&item.id));
            (ext.chapters.unwrap_or_default(), segs)
        } else {
            (Vec::new(), Vec::new())
        };

        let diary = PlaybackDiary::new("mpv-gpu-next", item.display_title());
        diary.note(&format!("Start playback: {method}"));
        if let Some(q) = quality {
            diary.note(&format!(
                "quality picked in the player: {} Mbps",
                q / 1_000_000
            ));
        }

        {
            let mut st = self.state.write().await;
            // Only episodes that start by themselves count toward "Are you still watching?". Picking one yourself
            // (Next / Previous / an episode from the list) shows you're there, so the count and the clock start over.
            let automatic = std::mem::take(&mut st.autoplay_next);
            let ep_inc = if automatic && st.active && item.item_type.as_deref() == Some("Episode") {
                st.episodes_since_confirm + 1
            } else {
                0
            };
            let started = if automatic {
                st.session_started_at.unwrap_or_else(Instant::now)
            } else {
                Instant::now()
            };

            st.active = true;
            st.item = Some(item.clone());
            st.media_source_id = source_id;
            st.play_session_id = play_session_id.clone();
            st.live_stream_id = live_id;
            st.is_live = is_live;
            st.is_playing = false;
            st.is_paused = false;
            st.is_buffering = true;
            st.position_secs = start_secs;
            st.duration_secs = dur_secs;
            st.buffered_secs = 0.0;
            st.audio_tracks = audio_tracks;
            st.sub_tracks = sub_tracks;
            st.selected_audio_id = sel_audio_jf;
            st.selected_sub_id = sel_sub_jf;
            st.external_sub_urls = ext_subs;
            st.chapters = chapters;
            st.segments = segments;
            st.skipped_segments.clear();
            st.segment_entered_at = None;
            st.up_next_item = None;
            st.previous_item = None;
            st.episodes_since_confirm = ep_inc;
            st.session_started_at = Some(started);
            st.still_watching_since = None;
            st.is_direct_play = is_direct;
            st.playback_method = method;
            st.hwdec = Some(
                if cfg!(windows) {
                    "d3d11va"
                } else {
                    "auto-safe"
                }
                .into(),
            );
            st.video_codec = video_codec;
            st.video_range = video_range;
            st.video_aspect = None;
            st.video_width = None;
            st.video_height = None;
            st.output_gamma = None;
            st.output_primaries = None;
            st.output_colormatrix = None;
            st.sig_peak = None;
            st.estimated_fps = None;
            st.dropped_frames = None;
            st.diary = Some(diary);
            st.is_offline = offline_path.is_some();
            st.error = None;
        }

        self.awake.set_keep_awake(true);
        let init_res = self
            .init_and_load_mpv(&stream_url, start_secs, sel_audio_jf, sel_sub_jf)
            .await;
        if let Err(err) = init_res {
            let mut st = self.state.write().await;
            st.is_buffering = false;
            st.error = Some(err.to_string());
            if let Some(d) = st.diary.as_ref() {
                d.failed(&err.to_string());
            }
            drop(st);
            self.emit_snapshot().await;
            return Err(err);
        }

        if let Some(c) = client.as_ref()
            && offline_path.is_none()
        {
            c.report_playback(
                "Sessions/Playing",
                json!({
                    "ItemId": item.id,
                    "MediaSourceId": self.state.read().await.media_source_id,
                    "PlaySessionId": play_session_id,
                    "PositionTicks": start_t,
                    "IsPaused": false,
                    "PlayMethod": if is_direct { "DirectPlay" } else { "Transcode" },
                    "CanSeek": !is_live,
                }),
            )
            .await;

            // Prefetch next episode if series episode
            if item.item_type.as_deref() == Some("Episode") {
                let this = Arc::clone(self);
                let cli = c.clone();
                let it = item.clone();
                tokio::spawn(async move {
                    let next = this.prefetch_next_episode(&cli, &it).await;
                    this.state.write().await.up_next_item = next;
                    this.emit_snapshot().await;
                    let prev = cli.episode_before(&it).await;
                    this.state.write().await.previous_item = prev;
                    this.emit_snapshot().await;
                });
            }
        }

        self.ensure_ticker();
        self.emit_snapshot().await;
        Ok(())
    }

    async fn prefetch_next_episode(
        &self,
        client: &JellyfinClient,
        ep: &BaseItem,
    ) -> Option<BaseItem> {
        {
            let guard = self.prefetch_cache.read().await;
            if let Some((at, cached)) = guard.get(&ep.id) {
                let age = at.elapsed().as_secs();
                if age < PREFETCH_TTL_SECS {
                    return cached.clone();
                }
                if age < PREFETCH_DEDUP_SECS {
                    return cached.clone();
                }
            }
        }
        let next = client.episode_after(ep).await;
        self.prefetch_cache
            .write()
            .await
            .insert(ep.id.clone(), (Instant::now(), next.clone()));
        next
    }

    async fn init_and_load_mpv(
        &self,
        url: &str,
        start_secs: f64,
        audio_id: Option<i32>,
        sub_id: Option<i32>,
    ) -> HuefinResult<()> {
        let mut surface = self.surface.read().await.clone();
        let (night, pass, vol, muted, rate, deint, quality_preset, deband, hdr) = {
            let st = self.state.read().await;
            (
                st.night_mode,
                st.passthrough,
                st.volume,
                st.muted,
                st.rate,
                st.deinterlace,
                st.quality_preset.clone(),
                st.deband,
                is_hdr_range(st.video_range.as_deref()),
            )
        };
        // `own_window` already set means every video plays in its own window (the app has no X11 window).
        surface.own_window = surface.own_window || (surface.hdr_own_window && hdr);
        if surface.own_window {
            surface.wid = None;
            surface.app_draws_video = false;
        }
        let sub_style = SubtitleStyleSettings::load(&self.prefs);
        let shader_dir = self.shader_cache_dir.lock().ok().and_then(|g| g.clone());
        let build_opts = |surface: &VideoSurfaceConfig| {
            let mut opts = build_video_mpv_options(
                surface,
                night,
                pass,
                &sub_style,
                &quality_preset,
                deband,
                shader_dir.as_deref(),
            );
            if quality_preset != "standard" && running_on_battery() {
                use_battery_scaling(&mut opts);
            }
            opts
        };
        let log_path = self.mpv_log_path.lock().ok().and_then(|g| g.clone());

        let prev_fallback = self.active_fallback_mode.load(Ordering::Relaxed);
        let prev_own_window = self.active_own_window.load(Ordering::Relaxed);
        let mode_changed = prev_fallback != surface.use_child_hwnd_fallback
            || prev_own_window != surface.own_window;
        if mode_changed {
            // Release DComp COM reference before dropping/recreating mpv.
            self.detach_active_swapchain();
        }

        let (load_res, swapchain_ptr) = {
            let mut guard = self.mpv.lock().unwrap();
            if mode_changed {
                *guard = None;
            }
            if guard.is_none() {
                let start = |surface: &VideoSurfaceConfig| -> HuefinResult<MpvInstance> {
                    let inst = MpvInstance::create(MpvLibrary::try_load()?)?;
                    if let Some(lp) = log_path.as_ref() {
                        let _ = inst.set_option_string("log-file", &lp.to_string_lossy());
                        let _ = inst.set_option_string("msg-level", "all=warn,vo=v");
                    }
                    for (k, v) in &build_opts(surface) {
                        let _ = inst.set_option_string(k, v);
                    }
                    if start_secs > 0.5 {
                        let _ = inst.set_option_string("start", &format!("{start_secs:.3}"));
                    }
                    inst.initialize()?;
                    Ok(inst)
                };
                let mut inst = start(&surface)?;
                if surface.app_draws_video {
                    let attached = self
                        .surface_host
                        .read()
                        .map_err(|_| HuefinError::Engine("video surface unavailable".into()))
                        .and_then(|host| host.attach_render(inst.render_target()));
                    match attached {
                        Ok(teardown) => inst.set_render_teardown(teardown),
                        Err(e) => {
                            // Without OpenGL the video plays in mpv's own window, which has its own controls.
                            tracing::warn!("Playing in a separate window: {e}");
                            drop(inst);
                            surface.app_draws_video = false;
                            surface.own_window = true;
                            inst = start(&surface)?;
                        }
                    }
                }
                self.active_fallback_mode
                    .store(surface.use_child_hwnd_fallback, Ordering::Relaxed);
                self.active_own_window
                    .store(surface.own_window, Ordering::Relaxed);
                if surface.own_window {
                    // mpv's own keys work in its window, but q and Esc stop the video instead of closing mpv.
                    for key in ["q", "Q", "ESC"] {
                        let _ = inst.command(&["keybind", key, "stop"]);
                    }
                }
                inst.set_double("volume", vol as f64);
                inst.set_flag("mute", muted);
                inst.set_double("speed", rate);
                inst.set_flag("deinterlace", deint);
                *guard = Some(inst);
            } else if !surface.use_child_hwnd_fallback
                && surface.width > 0
                && surface.height > 0
                && let Some(mpv) = guard.as_ref()
            {
                mpv.set_property_string(
                    "d3d11-composition-size",
                    &format!("{}x{}", surface.width, surface.height),
                );
            }
            let mpv = guard.as_ref().unwrap();
            if start_secs > 0.5 {
                mpv.set_property_string("start", &format!("{start_secs:.3}"));
            } else {
                mpv.set_property_string("start", "none");
            }
            if let Some(a) = audio_id {
                mpv.set_int64("aid", a as i64);
            }
            match sub_id {
                Some(s) => mpv.set_int64("sid", s as i64),
                None => mpv.set_property_string("sid", "no"),
            }
            mpv.set_flag("pause", false);
            let res = mpv.command(&["loadfile", url, "replace"]);
            let ptr = Self::read_swapchain_ptr(mpv, surface.use_child_hwnd_fallback);
            (res, ptr)
        };

        self.apply_swapchain_ptr(swapchain_ptr);
        load_res
    }

    pub async fn set_paused(&self, paused: bool) {
        {
            let mut st = self.state.write().await;
            st.is_paused = paused;
            if !paused {
                st.still_watching_since = None;
            }
        }
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            mpv.set_flag("pause", paused);
        }
        self.emit_snapshot().await;
    }

    pub async fn toggle_pause(&self) {
        let paused = self.state.read().await.is_paused;
        self.set_paused(!paused).await;
    }

    pub async fn seek(&self, secs: f64) {
        let clamped = secs.max(0.0);
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            let _ = mpv.command(&["seek", &format!("{clamped:.3}"), "absolute"]);
        }
        self.state.write().await.position_secs = clamped;
        self.emit_snapshot().await;
    }

    pub async fn skip_relative(&self, delta_secs: f64) {
        let pos = self.state.read().await.position_secs;
        self.seek(pos + delta_secs).await;
    }

    pub async fn set_rate(&self, rate: f64) {
        let r = rate.clamp(0.25, 3.0);
        self.state.write().await.rate = r;
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            mpv.set_double("speed", r);
        }
        self.emit_snapshot().await;
    }

    pub async fn set_volume(&self, vol: i32) {
        let v = vol.clamp(0, 100);
        self.state.write().await.volume = v;
        let _ = self.prefs.set_int(keys::PLAYER_VOLUME, v);
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            mpv.set_double("volume", v as f64);
        }
        self.emit_snapshot().await;
    }

    pub async fn toggle_mute(&self) {
        let next = {
            let mut st = self.state.write().await;
            st.muted = !st.muted;
            st.muted
        };
        let _ = self.prefs.set_bool(keys::PLAYER_MUTED, next);
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            mpv.set_flag("mute", next);
        }
        self.emit_snapshot().await;
    }

    pub async fn set_audio_track(&self, id: i32) {
        let (series_id, label) = {
            let mut st = self.state.write().await;
            st.selected_audio_id = Some(id);
            let lbl = st
                .audio_tracks
                .iter()
                .find(|t| t.id == id)
                .map(|t| t.title.clone());
            let sid = st.item.as_ref().and_then(|i| i.series_id.clone());
            (sid, lbl)
        };
        if let Some(l) = label {
            track_prefs::remember_audio(&self.prefs, series_id.as_deref(), &l);
        }
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            mpv.set_int64("aid", id as i64);
        }
        self.emit_snapshot().await;
    }

    pub async fn set_subtitle_track(&self, id: Option<i32>) {
        let (series_id, label) = {
            let mut st = self.state.write().await;
            st.selected_sub_id = id;
            let lbl = id.and_then(|i| {
                st.sub_tracks
                    .iter()
                    .find(|t| t.id == i)
                    .map(|t| t.title.clone())
            });
            let sid = st.item.as_ref().and_then(|i| i.series_id.clone());
            (sid, lbl)
        };
        track_prefs::remember_subtitle(&self.prefs, series_id.as_deref(), label.as_deref());
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            match id {
                Some(i) => mpv.set_int64("sid", i as i64),
                None => mpv.set_property_string("sid", "no"),
            }
        }
        self.emit_snapshot().await;
    }

    pub async fn set_audio_delay_ms(&self, ms: i32) {
        let c = ms.clamp(-5000, 5000);
        self.state.write().await.audio_delay_ms = c;
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            mpv.set_double("audio-delay", c as f64 / 1000.0);
        }
        self.emit_snapshot().await;
    }

    pub async fn set_sub_delay_ms(&self, ms: i32) {
        let c = ms.clamp(-10_000, 10_000);
        self.state.write().await.sub_delay_ms = c;
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            mpv.set_double("sub-delay", c as f64 / 1000.0);
        }
        self.emit_snapshot().await;
    }

    pub async fn set_aspect_mode(&self, mode: &str) {
        self.state.write().await.aspect_mode = mode.to_string();
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            let (panscan, override_ar) = aspect_mpv_props(mode);
            mpv.set_double("panscan", panscan);
            mpv.set_property_string("video-aspect-override", override_ar);
        }
        self.emit_snapshot().await;
    }

    pub async fn set_video_zoom(&self, zoom: f64) {
        let z = zoom.clamp(-0.3, 0.5);
        self.state.write().await.video_zoom = z;
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            mpv.set_double("video-zoom", z);
        }
        self.emit_snapshot().await;
    }

    pub async fn toggle_deinterlace(&self) {
        let on = {
            let mut st = self.state.write().await;
            st.deinterlace = !st.deinterlace;
            st.deinterlace
        };
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            mpv.set_flag("deinterlace", on);
        }
        self.emit_snapshot().await;
    }

    pub async fn toggle_night_mode(&self) {
        let on = {
            let mut st = self.state.write().await;
            st.night_mode = !st.night_mode;
            st.night_mode
        };
        let _ = self.prefs.set_bool(keys::NIGHT_MODE, on);
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            if on {
                mpv.set_property_string("audio-channels", "stereo");
                mpv.set_property_string(
                    "af",
                    "lavfi=[acompressor=threshold=-26dB:ratio=3:attack=10:release=250:makeup=8],lavfi=[alimiter=limit=0.89]",
                );
            } else {
                mpv.set_property_string("audio-channels", "auto");
                mpv.set_property_string("af", "");
            }
        }
        self.emit_snapshot().await;
    }

    pub async fn toggle_passthrough(&self) {
        let on = {
            let mut st = self.state.write().await;
            st.passthrough = !st.passthrough;
            st.passthrough
        };
        let _ = self.prefs.set_bool(keys::PASSTHROUGH, on);
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            if on {
                mpv.set_property_string("audio-spdif", "ac3,eac3,dts,dts-hd,truehd");
                mpv.set_flag("audio-exclusive", true);
            } else {
                mpv.set_property_string("audio-spdif", "");
                mpv.set_flag("audio-exclusive", false);
            }
        }
        self.emit_snapshot().await;
    }

    pub async fn apply_subtitle_style(&self) {
        let style = SubtitleStyleSettings::load(&self.prefs);
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            for (k, v) in style.mpv_options() {
                mpv.set_property_string(k, v);
            }
        }
    }

    pub async fn apply_video_quality_settings(&self) {
        let preset = self
            .prefs
            .string(keys::VIDEO_QUALITY_PRESET)
            .unwrap_or_else(|| "high".into());
        let deband = self.prefs.bool(keys::VIDEO_DEBAND, false);
        {
            let mut st = self.state.write().await;
            st.quality_preset = preset.clone();
            st.deband = deband;
        }
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            if preset != "standard" {
                mpv.set_property_string("scale", "ewa_lanczossharp");
                mpv.set_property_string("cscale", "spline36");
                mpv.set_property_string("dscale", "mitchell");
                mpv.set_property_string("correct-downscaling", "yes");
                mpv.set_property_string("linear-downscaling", "yes");
                mpv.set_property_string("sigmoid-upscaling", "yes");
            } else {
                mpv.set_property_string("scale", "bilinear");
                mpv.set_property_string("cscale", "bilinear");
                mpv.set_property_string("dscale", "bilinear");
                mpv.set_property_string("correct-downscaling", "no");
                mpv.set_property_string("linear-downscaling", "no");
                mpv.set_property_string("sigmoid-upscaling", "no");
            }
            if preset != "standard" && running_on_battery() {
                for (k, v) in BATTERY_SCALING {
                    mpv.set_property_string(k, v);
                }
            }
            if deband {
                mpv.set_property_string("deband", "yes");
                mpv.set_property_string("deband-iterations", "2");
                mpv.set_property_string("deband-threshold", "48");
                mpv.set_property_string("deband-range", "16");
                mpv.set_property_string("deband-grain", "12");
            } else {
                mpv.set_property_string("deband", "no");
            }
        }
        self.emit_snapshot().await;
    }

    pub async fn current_video_aspect(&self) -> Option<f64> {
        if let Some(ar) = self.state.read().await.video_aspect
            && ar.is_finite()
            && ar > 0.2
            && ar < 5.0
        {
            return Some(ar);
        }
        if let Ok(guard) = self.mpv.lock()
            && let Some(mpv) = guard.as_ref()
        {
            return read_mpv_aspect(mpv);
        }
        None
    }

    pub async fn set_sleep_timer_mins(&self, mins: Option<u32>) {
        self.state.write().await.sleep_deadline = mins
            .filter(|&m| m > 0)
            .map(|m| Instant::now() + Duration::from_secs(m as u64 * 60));
        self.emit_snapshot().await;
    }

    /// Someone touched the player (key, click, mouse move, remote button): they're watching, so the
    /// "Are you still watching?" count and clock start over. Doesn't answer a question already on screen.
    pub async fn note_user_input(&self) {
        let mut st = self.state.write().await;
        if st.still_watching_since.is_some() {
            return;
        }
        st.episodes_since_confirm = 0;
        st.session_started_at = Some(Instant::now());
    }

    pub async fn dismiss_still_watching(&self) {
        {
            let mut st = self.state.write().await;
            st.episodes_since_confirm = 0;
            st.session_started_at = Some(Instant::now());
            st.still_watching_since = None;
        }
        self.set_paused(false).await;
    }

    pub async fn skip_active_segment(&self) {
        let target = {
            let mut st = self.state.write().await;
            let pos = st.position_secs;
            let hit = st
                .segments
                .iter()
                .find(|s| pos >= s.start_secs() && pos < s.end_secs())
                .cloned();
            if let Some(s) = hit {
                let key = segment_key(&s);
                st.skipped_segments.insert(key);
                Some(s.end_secs())
            } else {
                None
            }
        };
        if let Some(end) = target {
            self.seek(end).await;
        }
    }

    /// The player's Quality menu: start this video again where it is, with that most bits per second
    /// (None = "Maximum (original file)"). Kept for next episodes; Settings stay as they are.
    pub async fn set_quality(
        self: &Arc<Self>,
        quality: Option<i32>,
        settings_bitrate: i32,
    ) -> HuefinResult<()> {
        let quality = quality.map(|q| q.clamp(500_000, 200_000_000));
        let (item, pos, is_live, media_source_id, psid, active, unchanged) = {
            let mut st = self.state.write().await;
            let unchanged = st.quality_override == quality;
            st.quality_override = quality;
            (
                st.item.clone(),
                st.position_secs,
                st.is_live,
                st.media_source_id.clone(),
                st.play_session_id.clone(),
                st.active,
                unchanged,
            )
        };
        let Some(item) = item.filter(|_| active && !unchanged) else {
            self.emit_snapshot().await;
            return Ok(());
        };
        let client = self.client.read().await.clone();
        if let Some(c) = client.as_ref()
            && let Some(sid) = psid.as_deref()
        {
            c.stop_encoding(sid).await;
        }
        let ticks = if is_live {
            None
        } else {
            Some((pos.max(0.0) * 10_000_000.0) as i64)
        };
        let ms_id = if is_live { None } else { media_source_id };
        self.play_item(client, item, ticks, settings_bitrate, ms_id)
            .await
    }

    /// "Send a playback report" from the player: what's been noted about this playback, sent to the
    /// person's own server now (playback carries on).
    pub async fn send_playback_report(&self) -> HuefinResult<()> {
        let client = self
            .client
            .read()
            .await
            .clone()
            .ok_or(HuefinError::Unauthorized)?;
        let text = {
            let st = self.state.read().await;
            let Some(d) = st.diary.as_ref() else {
                return Err(HuefinError::Message("Nothing is playing.".into()));
            };
            let quality = st
                .quality_override
                .map(|q| format!("{} Mbps", q / 1_000_000))
                .unwrap_or_else(|| "Maximum".into());
            d.send_now_payload(&format!(
                "report requested at {} s · {} · {}x{} · quality {quality} · dropped frames {}",
                st.position_secs as i64,
                st.playback_method,
                st.video_width.unwrap_or(0),
                st.video_height.unwrap_or(0),
                st.dropped_frames.unwrap_or(0),
            ))
        };
        crate::media::diary::upload_report(&client, text).await
    }

    pub async fn play_next_episode(self: &Arc<Self>) -> HuefinResult<()> {
        let (next_ep, client) = {
            let st = self.state.read().await;
            (st.up_next_item.clone(), self.client.read().await.clone())
        };
        if let Some(next) = next_ep {
            let br = self.last_bitrate.load(Ordering::Relaxed);
            self.play_item(client, next, Some(0), br, None).await?;
        }
        Ok(())
    }

    /// ⏮: back to the start of this episode if it's been playing a while (or it's the first), otherwise the one before.
    pub async fn play_previous_episode(self: &Arc<Self>) -> HuefinResult<()> {
        let (prev, pos, client) = {
            let st = self.state.read().await;
            (
                st.previous_item.clone(),
                st.position_secs,
                self.client.read().await.clone(),
            )
        };
        match prev {
            Some(p) if pos <= 15.0 => {
                let br = self.last_bitrate.load(Ordering::Relaxed);
                self.play_item(client, p, Some(0), br, None).await?;
            }
            _ => self.seek(0.0).await,
        }
        Ok(())
    }

    pub async fn handle_remote_playstate(self: &Arc<Self>, command: &str, seek_ticks: Option<i64>) {
        match command {
            "PlayPause" => self.toggle_pause().await,
            "Pause" => self.set_paused(true).await,
            "Unpause" => self.set_paused(false).await,
            "Stop" => self.stop().await,
            "Seek" => {
                if let Some(t) = seek_ticks {
                    self.seek(t as f64 / 10_000_000.0).await;
                }
            }
            "NextTrack" => {
                let _ = self.play_next_episode().await;
            }
            "PreviousTrack" => {
                let _ = self.play_previous_episode().await;
            }
            _ => {}
        }
    }

    pub async fn stop(&self) {
        self.stop_flag.store(true, Ordering::Relaxed);
        if let Some(h) = self.ticker.lock().unwrap().take() {
            h.abort();
        }
        // Always release the DirectComposition swapchain visual BEFORE destroying mpv / D3D11.
        self.detach_active_swapchain();
        if let Ok(mut guard) = self.mpv.lock() {
            *guard = None;
        }
        self.awake.set_keep_awake(false);

        let (item, psid, lsid, pos_secs, dur_secs, is_live, is_offline, diary, client) = {
            let mut st = self.state.write().await;
            let captured = (
                st.item.take(),
                st.play_session_id.take(),
                st.live_stream_id.take(),
                st.position_secs,
                st.duration_secs,
                st.is_live,
                st.is_offline,
                st.diary.take(),
                self.client.read().await.clone(),
            );
            st.active = false;
            st.is_playing = false;
            st.is_paused = false;
            st.is_buffering = false;
            st.video_aspect = None;
            st.video_width = None;
            st.video_height = None;
            st.output_gamma = None;
            st.output_primaries = None;
            st.output_colormatrix = None;
            st.sig_peak = None;
            st.estimated_fps = None;
            st.dropped_frames = None;
            st.segments.clear();
            st.chapters.clear();
            st.up_next_item = None;
            st.previous_item = None;
            st.sleep_deadline = None;
            st.still_watching_since = None;
            st.quality_override = None;
            captured
        };

        let ticks = (pos_secs * 10_000_000.0) as i64;
        if let Some(it) = item.as_ref() {
            let played = dur_secs > 30.0 && pos_secs / dur_secs >= 0.9;
            if is_offline {
                self.downloads
                    .record_offline_progress(&it.id, ticks, played)
                    .await;
            } else if let Some(c) = client.as_ref() {
                if !is_live {
                    c.report_playback(
                        "Sessions/Playing/Stopped",
                        json!({
                            "ItemId": it.id,
                            "PlaySessionId": psid,
                            "PositionTicks": ticks,
                        }),
                    )
                    .await;
                }
                if let Some(sid) = psid.as_deref() {
                    c.stop_encoding(sid).await;
                }
                if let Some(lid) = lsid.as_deref() {
                    c.close_live_stream(lid).await;
                }
            }
        }
        if let Some(d) = diary {
            d.end(client, problem_reports_enabled(&self.prefs), "stopped");
        }
        self.emit_snapshot().await;
    }

    fn ensure_ticker(self: &Arc<Self>) {
        self.stop_flag.store(false, Ordering::Relaxed);
        let mut guard = self.ticker.lock().unwrap();
        if guard.is_some() {
            return;
        }
        let this = Arc::clone(self);
        *guard = Some(tokio::spawn(async move {
            let mut interval = tokio::time::interval(Duration::from_millis(250));
            let mut ticks = 0u32;
            // mpv runs with keep-open (it holds the last frame instead of going black), so a file that plays to the
            // end never sends END_FILE; it just sets eof-reached. Act on that once per file.
            let mut eof_handled = false;
            loop {
                interval.tick().await;
                if this.stop_flag.load(Ordering::Relaxed) {
                    break;
                }

                let ext_subs = this.state.read().await.external_sub_urls.clone();
                let fallback_mode = this.active_fallback_mode.load(Ordering::Relaxed);
                let (
                    ended,
                    file_loaded,
                    pos,
                    dur,
                    buf,
                    paused,
                    paused_for_cache,
                    swapchain_ptr,
                    telemetry,
                ) = {
                    let mpv_guard = this.mpv.lock().unwrap();
                    let Some(mpv) = mpv_guard.as_ref() else {
                        continue;
                    };
                    let mut ended = false;
                    let mut file_loaded = false;
                    let mut reconfig_seen = false;
                    loop {
                        let ev = mpv.wait_event(0.0);
                        if ev.event_id == MPV_EVENT_NONE {
                            break;
                        }
                        // Only a real end (played to the end) moves on. Loading the next file, stopping or
                        // an error also send END_FILE; treating those as "ended" skipped straight through a show.
                        if ev.event_id == MPV_EVENT_END_FILE
                            && ev.end_reason == MPV_END_FILE_REASON_EOF
                        {
                            ended = true;
                        }
                        if ev.event_id == MPV_EVENT_VIDEO_RECONFIG
                            || ev.event_id == MPV_EVENT_PLAYBACK_RESTART
                        {
                            reconfig_seen = true;
                        }
                        if ev.event_id == MPV_EVENT_FILE_LOADED {
                            file_loaded = true;
                            reconfig_seen = true;
                            for (u, title) in &ext_subs {
                                let _ = mpv.command(&["sub-add", u, "auto", title]);
                            }
                        }
                    }
                    if file_loaded {
                        eof_handled = false;
                    }
                    if !ended && !eof_handled && mpv.get_flag("eof-reached").unwrap_or(false) {
                        ended = true;
                    }
                    if ended {
                        eof_handled = true;
                    }
                    let pos = mpv.get_double("time-pos").unwrap_or(0.0);
                    let dur = mpv.get_double("duration").unwrap_or(0.0);
                    let buf = mpv.get_double("demuxer-cache-duration").unwrap_or(0.0);
                    let paused = mpv.get_flag("pause").unwrap_or(false);
                    let paused_for_cache = mpv.get_flag("paused-for-cache").unwrap_or(false);
                    let swapchain_ptr =
                        if reconfig_seen || this.attached_swapchain.load(Ordering::Relaxed) == 0 {
                            Self::read_swapchain_ptr(mpv, fallback_mode)
                        } else {
                            None
                        };
                    let telemetry = if file_loaded || reconfig_seen || ticks.is_multiple_of(4) {
                        Some(read_mpv_telemetry(mpv))
                    } else {
                        None
                    };
                    (
                        ended,
                        file_loaded,
                        pos,
                        dur,
                        buf,
                        paused,
                        paused_for_cache,
                        swapchain_ptr,
                        telemetry,
                    )
                };
                if !this.stop_flag.load(Ordering::Relaxed) {
                    this.apply_swapchain_ptr(swapchain_ptr);
                }

                let mut sleep_expired = false;
                let mut auto_skip_target: Option<f64> = None;

                {
                    let mut st = this.state.write().await;
                    st.position_secs = pos;
                    if dur > 0.0 {
                        st.duration_secs = dur;
                    }
                    st.buffered_secs = buf;
                    st.is_paused = paused;
                    if file_loaded || pos > 0.1 {
                        st.is_playing = true;
                        if file_loaded && let Some(d) = st.diary.as_ref() {
                            d.playing();
                        }
                    }
                    st.is_buffering = paused_for_cache || (!st.is_playing && st.active);
                    if let Some(tel) = telemetry {
                        if let Some(h) = tel.hwdec.filter(|s| !s.is_empty()) {
                            st.hwdec = Some(h);
                        }
                        if tel.aspect.is_some() {
                            st.video_aspect = tel.aspect;
                        }
                        if tel.width.is_some() {
                            st.video_width = tel.width;
                        }
                        if tel.height.is_some() {
                            st.video_height = tel.height;
                        }
                        if tel.output_gamma.is_some() {
                            st.output_gamma = tel.output_gamma;
                        }
                        if tel.output_primaries.is_some() {
                            st.output_primaries = tel.output_primaries;
                        }
                        if tel.output_colormatrix.is_some() {
                            st.output_colormatrix = tel.output_colormatrix;
                        }
                        if tel.sig_peak.is_some() {
                            st.sig_peak = tel.sig_peak;
                        }
                        if tel.estimated_fps.is_some() {
                            st.estimated_fps = tel.estimated_fps;
                        }
                        if tel.dropped_frames.is_some() {
                            st.dropped_frames = tel.dropped_frames;
                        }
                    }

                    if let Some(dl) = st.sleep_deadline
                        && Instant::now() >= dl
                    {
                        st.sleep_deadline = None;
                        sleep_expired = true;
                    }

                    // Still Watching threshold
                    let idle_secs = st.session_started_at.map_or(0, |s| s.elapsed().as_secs());
                    let triggered = (st.episodes_since_confirm >= STILL_WATCHING_EPISODES
                        && idle_secs >= STILL_WATCHING_IDLE_SECS)
                        || (st.is_live
                            && st.session_started_at.is_some_and(|s| {
                                s.elapsed().as_secs() >= STILL_WATCHING_LIVE_SECS
                            }));
                    if triggered && st.still_watching_since.is_none() {
                        st.still_watching_since = Some(Instant::now());
                    }
                    if let Some(since) = st.still_watching_since
                        && since.elapsed().as_secs() >= STILL_WATCHING_PROMPT_SECS
                        && !st.is_paused
                    {
                        drop(st);
                        this.set_paused(true).await;
                        st = this.state.write().await;
                    }

                    // Auto-skip segments (Intro / Recap / Outro)
                    let active_seg = st
                        .segments
                        .iter()
                        .find(|s| pos >= s.start_secs() && pos < s.end_secs())
                        .cloned();
                    if let Some(seg) = active_seg {
                        let key = segment_key(&seg);
                        if !st.skipped_segments.contains(&key) {
                            let kind = seg.segment_type.as_deref().unwrap_or("");
                            let should_auto = match kind {
                                "Intro" => this.prefs.auto_skip_intro(),
                                "Recap" => this.prefs.auto_skip_recap(),
                                "Outro" => this.prefs.auto_skip_credits(),
                                _ => false,
                            };
                            if should_auto {
                                let delay = this.prefs.auto_skip_delay().max(0) as f64;
                                match &st.segment_entered_at {
                                    Some((k, at)) if k == &key => {
                                        if at.elapsed().as_secs_f64() >= delay {
                                            st.skipped_segments.insert(key);
                                            auto_skip_target = Some(seg.end_secs());
                                        }
                                    }
                                    _ => {
                                        st.segment_entered_at = Some((key, Instant::now()));
                                    }
                                }
                            }
                        }
                    } else {
                        st.segment_entered_at = None;
                    }
                }

                if let Some(target) = auto_skip_target {
                    this.seek(target).await;
                }
                if sleep_expired {
                    this.set_paused(true).await;
                }

                this.emit_snapshot().await;

                ticks += 1;
                if ticks.is_multiple_of(20) {
                    let (item_id, psid, is_live, is_offline, pos_s) = {
                        let st = this.state.read().await;
                        (
                            st.item.as_ref().map(|i| i.id.clone()),
                            st.play_session_id.clone(),
                            st.is_live,
                            st.is_offline,
                            st.position_secs,
                        )
                    };
                    if let Some(id) = item_id {
                        let pos_ticks = (pos_s * 10_000_000.0) as i64;
                        if is_offline {
                            this.downloads
                                .record_offline_progress(&id, pos_ticks, false)
                                .await;
                        } else if !is_live && let Some(c) = this.client.read().await.clone() {
                            c.report_playback(
                                "Sessions/Playing/Progress",
                                json!({
                                    "ItemId": id,
                                    "PlaySessionId": psid,
                                    "PositionTicks": pos_ticks,
                                    "IsPaused": paused,
                                }),
                            )
                            .await;
                        }
                    }
                }

                if ended {
                    let has_next = this.state.read().await.up_next_item.is_some();
                    if has_next {
                        this.state.write().await.autoplay_next = true;
                        let _ = this.play_next_episode().await;
                    } else {
                        this.stop().await;
                        break;
                    }
                }
            }
        }));
    }

    async fn emit_snapshot(&self) {
        let snap = self.snapshot().await;
        let _ = self.events.send(AppEvent::PlayerTick(Box::new(snap)));
    }
}

struct MpvTelemetry {
    hwdec: Option<String>,
    aspect: Option<f64>,
    width: Option<i32>,
    height: Option<i32>,
    output_gamma: Option<String>,
    output_primaries: Option<String>,
    output_colormatrix: Option<String>,
    sig_peak: Option<f64>,
    estimated_fps: Option<f64>,
    dropped_frames: Option<i64>,
}

fn read_mpv_aspect(mpv: &MpvInstance) -> Option<f64> {
    if let Some(ar) = mpv.get_double("video-params/aspect")
        && ar.is_finite()
        && ar > 0.2
        && ar < 5.0
    {
        return Some(ar);
    }
    let dw = mpv.get_int64("video-params/dw").filter(|&v| v > 0);
    let dh = mpv.get_int64("video-params/dh").filter(|&v| v > 0);
    if let (Some(w), Some(h)) = (dw, dh) {
        let ar = w as f64 / h as f64;
        if ar > 0.2 && ar < 5.0 {
            return Some(ar);
        }
    }
    let w = mpv.get_int64("video-params/w").filter(|&v| v > 0)?;
    let h = mpv.get_int64("video-params/h").filter(|&v| v > 0)?;
    let ar = w as f64 / h as f64;
    (ar > 0.2 && ar < 5.0).then_some(ar)
}

fn read_mpv_telemetry(mpv: &MpvInstance) -> MpvTelemetry {
    let width = mpv
        .get_int64("video-params/dw")
        .or_else(|| mpv.get_int64("video-params/w"))
        .and_then(|v| (v > 0).then_some(v as i32));
    let height = mpv
        .get_int64("video-params/dh")
        .or_else(|| mpv.get_int64("video-params/h"))
        .and_then(|v| (v > 0).then_some(v as i32));
    MpvTelemetry {
        hwdec: mpv.get_string("hwdec-current"),
        aspect: read_mpv_aspect(mpv),
        width,
        height,
        output_gamma: mpv
            .get_string("video-out-params/gamma")
            .filter(|s| !s.is_empty()),
        output_primaries: mpv
            .get_string("video-out-params/primaries")
            .filter(|s| !s.is_empty()),
        output_colormatrix: mpv
            .get_string("video-out-params/colormatrix")
            .filter(|s| !s.is_empty()),
        sig_peak: mpv
            .get_double("video-params/sig-peak")
            .filter(|v| v.is_finite() && *v > 0.0),
        estimated_fps: mpv
            .get_double("estimated-vf-fps")
            .filter(|v| v.is_finite() && *v > 0.0),
        dropped_frames: mpv.get_int64("frame-drop-count").filter(|&v| v >= 0),
    }
}

/// Scaling used instead of the "high" preset while a Linux laptop runs on its battery. `ewa_lanczossharp` keeps
/// a built-in graphics chip busy the whole film; spline36 stays sharp for a fraction of the work.
const BATTERY_SCALING: [(&str, &str); 5] = [
    ("scale", "spline36"),
    ("cscale", "bilinear"),
    ("dscale", "mitchell"),
    ("linear-downscaling", "no"),
    ("sigmoid-upscaling", "no"),
];

/// True when this is a Linux laptop that isn't plugged in.
fn running_on_battery() -> bool {
    cfg!(target_os = "linux") && battery_in_use(std::path::Path::new("/sys/class/power_supply"))
}

fn battery_in_use(supplies: &std::path::Path) -> bool {
    let read = |dir: &std::path::Path, name: &str| {
        std::fs::read_to_string(dir.join(name)).unwrap_or_default()
    };
    std::fs::read_dir(supplies).is_ok_and(|dirs| {
        dirs.flatten().map(|d| d.path()).any(|d| {
            // "Device" batteries belong to mice and headphones, not the laptop.
            read(&d, "type").trim() == "Battery"
                && read(&d, "scope").trim() != "Device"
                && read(&d, "status").trim() == "Discharging"
        })
    })
}

fn use_battery_scaling(opts: &mut [(String, String)]) {
    for (k, v) in opts.iter_mut() {
        if let Some((_, light)) = BATTERY_SCALING.iter().find(|(name, _)| name == k) {
            *v = (*light).to_string();
        }
    }
}

pub fn build_video_mpv_options(
    surface: &VideoSurfaceConfig,
    night_mode: bool,
    passthrough: bool,
    sub_style: &SubtitleStyleSettings,
    quality_preset: &str,
    deband: bool,
    shader_cache_dir: Option<&std::path::Path>,
) -> Vec<(String, String)> {
    let mut opts = vec![
        ("keep-open".into(), "yes".into()),
        ("idle".into(), "yes".into()),
        ("force-window".into(), "yes".into()),
        ("terminal".into(), "no".into()),
        ("ytdl".into(), "no".into()),
        ("input-default-bindings".into(), "no".into()),
        ("input-vo-keyboard".into(), "no".into()),
        ("input-cursor".into(), "no".into()),
        ("input-cursor-passthrough".into(), "yes".into()),
        ("cursor-autohide".into(), "no".into()),
        ("osc".into(), "no".into()),
        ("osd-level".into(), "0".into()),
        ("sub-auto".into(), "fuzzy".into()),
        ("sub-ass-override".into(), "no".into()),
        ("sub-scale-with-window".into(), "yes".into()),
        ("sub-use-margins".into(), "yes".into()),
        ("cache".into(), "yes".into()),
        ("demuxer-max-bytes".into(), "500MiB".into()),
        ("demuxer-max-back-bytes".into(), "100MiB".into()),
        ("demuxer-readahead-secs".into(), "60".into()),
        ("network-timeout".into(), "30".into()),
        ("volume-max".into(), "200".into()),
        ("vo".into(), "gpu-next".into()),
        ("target-colorspace-hint".into(), "yes".into()),
        ("tone-mapping".into(), "auto".into()),
        ("hdr-compute-peak".into(), "auto".into()),
        ("gamut-mapping-mode".into(), "auto".into()),
        ("dither-depth".into(), "auto".into()),
        ("hwdec-codecs".into(), "all".into()),
    ];

    if quality_preset != "standard" {
        opts.push(("scale".into(), "ewa_lanczossharp".into()));
        opts.push(("cscale".into(), "spline36".into()));
        opts.push(("dscale".into(), "mitchell".into()));
        opts.push(("correct-downscaling".into(), "yes".into()));
        opts.push(("linear-downscaling".into(), "yes".into()));
        opts.push(("sigmoid-upscaling".into(), "yes".into()));
    } else {
        opts.push(("scale".into(), "bilinear".into()));
        opts.push(("cscale".into(), "bilinear".into()));
        opts.push(("dscale".into(), "bilinear".into()));
    }

    if deband {
        opts.push(("deband".into(), "yes".into()));
        opts.push(("deband-iterations".into(), "2".into()));
        opts.push(("deband-threshold".into(), "48".into()));
        opts.push(("deband-range".into(), "16".into()));
        opts.push(("deband-grain".into(), "12".into()));
    } else {
        opts.push(("deband".into(), "no".into()));
    }

    if let Some(dir) = shader_cache_dir {
        opts.push(("gpu-shader-cache".into(), "yes".into()));
        opts.push((
            "gpu-shader-cache-dir".into(),
            dir.to_string_lossy().into_owned(),
        ));
    }

    if cfg!(windows) {
        opts.push(("user-agent".into(), "Huefin for Windows".into()));
        opts.push(("gpu-api".into(), "d3d11".into()));
        opts.push(("gpu-context".into(), "d3d11".into()));
        opts.push(("hwdec".into(), "d3d11va".into()));
        if !surface.use_child_hwnd_fallback {
            opts.push(("d3d11-output-mode".into(), "composition".into()));
            let w = if surface.width > 0 {
                surface.width
            } else {
                1280
            };
            let h = if surface.height > 0 {
                surface.height
            } else {
                720
            };
            opts.push(("d3d11-composition-size".into(), format!("{w}x{h}")));
        } else {
            opts.push(("d3d11-output-mode".into(), "window".into()));
            if let Some(wid) = surface.wid {
                opts.push(("wid".into(), wid.to_string()));
            }
        }
    } else if surface.own_window {
        // HDR on a Wayland desktop: mpv opens its own full-screen window and draws it with Vulkan straight on
        // Wayland, telling the compositor the video is HDR (target-colorspace-hint) so the screen switches mode.
        // The app's controls can't sit on top of another window, so mpv's own on-screen controls are used.
        opts.push(("hwdec".into(), "auto-safe".into()));
        if surface.hdr_own_window {
            opts.push(("gpu-api".into(), "vulkan".into()));
            opts.push(("gpu-context".into(), "waylandvk".into()));
        }
        opts.push(("force-window".into(), "no".into()));
        opts.push(("fullscreen".into(), "yes".into()));
        opts.push(("title".into(), "Huefin".into()));
        opts.push(("wayland-app-id".into(), "huefin".into()));
        opts.push(("osc".into(), "yes".into()));
        opts.push(("input-default-bindings".into(), "yes".into()));
        opts.push(("input-vo-keyboard".into(), "yes".into()));
        opts.push(("input-cursor".into(), "yes".into()));
        opts.push(("input-cursor-passthrough".into(), "no".into()));
        opts.push(("cursor-autohide".into(), "1000".into()));
    } else if surface.app_draws_video {
        opts.push(("vo".into(), "libmpv".into()));
        opts.push(("hwdec".into(), "auto-safe".into()));
        opts.push(("force-window".into(), "no".into()));
    } else {
        opts.push(("hwdec".into(), "auto-safe".into()));
        if let Some(wid) = surface.wid {
            opts.push(("wid".into(), wid.to_string()));
        }
    }

    if night_mode {
        opts.push(("audio-channels".into(), "stereo".into()));
        opts.push((
            "af".into(),
            "lavfi=[acompressor=threshold=-26dB:ratio=3:attack=10:release=250:makeup=8],lavfi=[alimiter=limit=0.89]".into(),
        ));
    } else {
        opts.push(("audio-channels".into(), "auto".into()));
    }

    if passthrough {
        opts.push(("audio-spdif".into(), "ac3,eac3,dts,dts-hd,truehd".into()));
        opts.push(("audio-exclusive".into(), "yes".into()));
    }

    for (k, v) in sub_style.mpv_options() {
        opts.push((k.into(), v.into()));
    }
    opts
}

pub fn aspect_mpv_props(mode: &str) -> (f64, &'static str) {
    match mode {
        "fill" => (1.0, "-1"),
        "16:9" => (0.0, "16:9"),
        "4:3" => (0.0, "4:3"),
        "2.39:1" => (0.0, "2.39:1"),
        _ => (0.0, "-1"),
    }
}

fn segment_key(s: &MediaSegment) -> String {
    format!(
        "{}:{}:{}",
        s.segment_type.as_deref().unwrap_or(""),
        s.start_ticks.unwrap_or(0),
        s.end_ticks.unwrap_or(0)
    )
}

fn build_track_options(source: Option<&MediaSource>) -> (Vec<TrackOption>, Vec<TrackOption>) {
    let Some(src) = source else {
        return (Vec::new(), Vec::new());
    };
    let map_stream = |s: &MediaStream, mpv_id: i32| -> TrackOption {
        let title = s
            .display_title
            .clone()
            .or_else(|| s.title.clone())
            .or_else(|| s.language.clone())
            .unwrap_or_else(|| format!("Track {mpv_id}"));
        TrackOption {
            id: mpv_id,
            jellyfin_index: s.index,
            title,
            language: s.language.clone(),
            codec: s.codec.clone(),
            channels: s.channels,
            is_default: s.is_default == Some(true),
            is_forced: s.is_forced == Some(true),
            is_external: s.is_external == Some(true),
        }
    };

    let audio: Vec<TrackOption> = src
        .audio_streams()
        .into_iter()
        .enumerate()
        .map(|(i, s)| map_stream(s, (i + 1) as i32))
        .collect();
    let subs: Vec<TrackOption> = src
        .subtitle_streams()
        .into_iter()
        .enumerate()
        .map(|(i, s)| map_stream(s, (i + 1) as i32))
        .collect();
    (audio, subs)
}

fn pick_initial_tracks(
    prefs: &PrefsStore,
    audio: &[TrackOption],
    subs: &[TrackOption],
    series_id: Option<&str>,
) -> (Option<i32>, Option<i32>) {
    let to_info = |v: &[TrackOption], first_default: bool| -> Vec<TrackInfo> {
        v.iter()
            .enumerate()
            .map(|(i, t)| TrackInfo {
                id: t.id.to_string(),
                label: t.title.clone(),
                selected: t.is_default || (first_default && i == 0),
                language: t.language.clone(),
            })
            .collect()
    };
    let a_info = to_info(audio, true);
    let s_info = to_info(subs, false);
    let (a_pick, s_pick) = track_prefs::choose_tracks(prefs, &a_info, &s_info, series_id);
    (
        a_pick.and_then(|s| s.parse::<i32>().ok()),
        s_pick.and_then(|s| s.parse::<i32>().ok()),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn battery_scaling_replaces_the_heavy_filters_only() {
        let surf = VideoSurfaceConfig::default();
        let style = SubtitleStyleSettings::default();
        let before = build_video_mpv_options(&surf, false, false, &style, "high", false, None);
        let mut after = before.clone();
        use_battery_scaling(&mut after);
        assert_eq!(before.len(), after.len());
        for ((k, old), (_, new)) in before.iter().zip(&after) {
            match BATTERY_SCALING.iter().find(|(name, _)| name == k) {
                Some((_, light)) => assert_eq!(new, light),
                None => assert_eq!(old, new),
            }
        }
        assert!(after.contains(&("scale".into(), "spline36".into())));
    }

    #[test]
    fn only_a_discharging_laptop_battery_counts() {
        let root = std::env::temp_dir().join(format!("huefin-power-{}", std::process::id()));
        let add = |name: &str, files: &[(&str, &str)]| {
            let dir = root.join(name);
            std::fs::create_dir_all(&dir).unwrap();
            for (file, text) in files {
                std::fs::write(dir.join(file), text).unwrap();
            }
        };
        assert!(!battery_in_use(&root));
        add("AC0", &[("type", "Mains\n")]);
        add(
            "mouse",
            &[
                ("type", "Battery\n"),
                ("scope", "Device\n"),
                ("status", "Discharging\n"),
            ],
        );
        add("BAT0", &[("type", "Battery\n"), ("status", "Charging\n")]);
        assert!(!battery_in_use(&root));
        add("BAT0", &[("status", "Discharging\n")]);
        assert!(battery_in_use(&root));
        std::fs::remove_dir_all(&root).unwrap();
    }

    #[test]
    fn configures_hdr_and_night_mode_and_passthrough_options() {
        let surf = VideoSurfaceConfig {
            wid: Some(12345),
            use_child_hwnd_fallback: false,
            width: 1920,
            height: 1080,
            ..Default::default()
        };
        let style = SubtitleStyleSettings::default();
        let cache = std::path::PathBuf::from("/tmp/huefin-shaders");
        let opts = build_video_mpv_options(&surf, true, true, &style, "high", true, Some(&cache));
        let find = |k: &str| {
            opts.iter()
                .find(|(key, _)| key == k)
                .map(|(_, v)| v.as_str())
        };

        assert_eq!(find("vo"), Some("gpu-next"));
        assert_eq!(find("force-window"), Some("yes"));
        assert_eq!(find("target-colorspace-hint"), Some("yes"));
        assert_eq!(find("tone-mapping"), Some("auto"));
        assert_eq!(find("dither-depth"), Some("auto"));
        assert_eq!(find("scale"), Some("ewa_lanczossharp"));
        assert_eq!(find("cscale"), Some("spline36"));
        assert_eq!(find("dscale"), Some("mitchell"));
        assert_eq!(find("correct-downscaling"), Some("yes"));
        assert_eq!(find("linear-downscaling"), Some("yes"));
        assert_eq!(find("sigmoid-upscaling"), Some("yes"));
        assert_eq!(find("deband"), Some("yes"));
        assert_eq!(find("gpu-shader-cache"), Some("yes"));
        assert_eq!(find("gpu-shader-cache-dir"), Some("/tmp/huefin-shaders"));
        if cfg!(windows) {
            assert_eq!(find("d3d11-output-mode"), Some("composition"));
            assert_eq!(find("d3d11-composition-size"), Some("1920x1080"));
            assert_eq!(find("wid"), None);
        } else {
            assert_eq!(find("wid"), Some("12345"));
        }
        assert_eq!(find("audio-channels"), Some("stereo"));
        assert!(find("af").unwrap().contains("acompressor"));
        assert_eq!(find("audio-spdif"), Some("ac3,eac3,dts,dts-hd,truehd"));
        assert_eq!(find("audio-exclusive"), Some("yes"));

        let std_opts =
            build_video_mpv_options(&surf, false, false, &style, "standard", false, None);
        let find_std = |k: &str| {
            std_opts
                .iter()
                .find(|(key, _)| key == k)
                .map(|(_, v)| v.as_str())
        };
        assert_eq!(find_std("scale"), Some("bilinear"));
        assert_eq!(find_std("deband"), Some("no"));
        assert_eq!(find_std("gpu-shader-cache"), None);
    }

    #[test]
    fn hdr_ranges_are_recognised() {
        for r in ["HDR10", "HDR10Plus", "HLG", "DOVI", "DOVIWithHDR10", "HDR"] {
            assert!(is_hdr_range(Some(r)), "{r}");
        }
        for r in [None, Some(""), Some("SDR"), Some("sdr"), Some("Unknown")] {
            assert!(!is_hdr_range(r), "{r:?}");
        }
    }

    #[test]
    fn app_draws_video_under_its_controls_on_linux() {
        let surf = VideoSurfaceConfig {
            width: 1920,
            height: 1080,
            app_draws_video: true,
            ..Default::default()
        };
        let style = SubtitleStyleSettings::default();
        let opts = build_video_mpv_options(&surf, false, false, &style, "high", false, None);
        let last = |k: &str| {
            opts.iter()
                .rev()
                .find(|(key, _)| key == k)
                .map(|(_, v)| v.as_str())
        };
        if !cfg!(windows) {
            assert_eq!(last("vo"), Some("libmpv"));
            assert_eq!(last("force-window"), Some("no"));
            assert_eq!(last("wid"), None);
            assert_eq!(last("osc"), Some("no"));
        }
    }

    #[test]
    fn hdr_own_window_plays_natively_on_wayland() {
        let surf = VideoSurfaceConfig {
            wid: None,
            width: 1920,
            height: 1080,
            hdr_own_window: true,
            own_window: true,
            ..Default::default()
        };
        let style = SubtitleStyleSettings::default();
        let opts = build_video_mpv_options(&surf, false, false, &style, "high", false, None);
        // Later entries win (mpv applies them in order), so read the last value for each key.
        let last = |k: &str| {
            opts.iter()
                .rev()
                .find(|(key, _)| key == k)
                .map(|(_, v)| v.as_str())
        };
        if cfg!(windows) {
            assert_eq!(last("gpu-context"), Some("d3d11"));
        } else {
            assert_eq!(last("gpu-context"), Some("waylandvk"));
            assert_eq!(last("vo"), Some("gpu-next"));
            assert_eq!(last("target-colorspace-hint"), Some("yes"));
            assert_eq!(last("fullscreen"), Some("yes"));
            assert_eq!(last("force-window"), Some("no"));
            assert_eq!(last("osc"), Some("yes"));
            assert_eq!(last("wid"), None);
        }
    }

    #[test]
    fn maps_aspect_modes_cleanly() {
        assert_eq!(aspect_mpv_props("fit"), (0.0, "-1"));
        assert_eq!(aspect_mpv_props("fill"), (1.0, "-1"));
        assert_eq!(aspect_mpv_props("2.39:1"), (0.0, "2.39:1"));
    }

    #[test]
    fn quality_below_the_original_plays_the_converted_stream() {
        // Maximum: the normal original-file choice.
        assert!(!quality_needs_converted(None, Some(60_000_000)));
        // Picked below the file's own bitrate: converted.
        assert!(quality_needs_converted(Some(10_000_000), Some(60_000_000)));
        // The file is already lighter than the pick: the original still plays.
        assert!(!quality_needs_converted(Some(40_000_000), Some(8_000_000)));
        // Bitrate unknown: converted, to be safe.
        assert!(quality_needs_converted(Some(4_000_000), None));
        assert_eq!(QUALITY_CHOICES[0], ("Maximum (original file)", None));
        assert_eq!(QUALITY_CHOICES.len(), 7);
    }
}
