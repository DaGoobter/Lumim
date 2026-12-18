pub mod admin;
pub mod analytics;
pub mod cache;
pub mod downloads;
pub mod error;
pub mod events;
pub mod jellyfin;
pub mod media;
pub mod player;
pub mod reader;
pub mod seerr;
pub mod socket;
pub mod state;
pub mod storage;

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

use tokio::sync::broadcast;

use crate::cache::image_cache::ImageCache;
use crate::downloads::manager::DownloadManager;
use crate::error::HuefinResult;
use crate::events::AppEvent;
use crate::media::trickplay::TrickplayCache;
use crate::player::audio_player::AudioPlayer;
use crate::player::dj_voice::{DjVoiceService, SpeechBackend};
use crate::player::video_controller::{AwakeGuard, VideoController};
use crate::seerr::client::SeerrService;
use crate::socket::session_socket::SessionSocketManager;
use crate::socket::syncplay::SyncPlayService;
use crate::state::app_state::AppState;
use crate::state::prefs::PrefsStore;
use crate::state::profile_lock::ProfileLock;
use crate::storage::paths::AppPaths;
use crate::storage::registry_migrate;
use crate::storage::sqlite::SqliteStore;

pub struct HuefinCore {
    pub paths: AppPaths,
    pub db: Arc<SqliteStore>,
    pub prefs: Arc<PrefsStore>,
    pub profile_lock: ProfileLock,
    pub app_state: Arc<AppState>,
    pub image_cache: Arc<ImageCache>,
    pub trickplay: Arc<TrickplayCache>,
    pub downloads: Arc<DownloadManager>,
    pub seerr: Arc<SeerrService>,
    pub syncplay: Arc<SyncPlayService>,
    pub socket: Arc<SessionSocketManager>,
    pub dj_voice: Arc<DjVoiceService>,
    pub audio: Arc<AudioPlayer>,
    pub video: Arc<VideoController>,
    pub events: broadcast::Sender<AppEvent>,
    listeners_started: AtomicBool,
}

impl HuefinCore {
    pub fn init(
        paths: AppPaths,
        screen_scale: f64,
        speech_backend: Arc<dyn SpeechBackend>,
        awake_guard: Arc<dyn AwakeGuard>,
    ) -> HuefinResult<Arc<Self>> {
        paths.ensure_dirs()?;
        let db = Arc::new(SqliteStore::open(&paths.db_path)?);
        let _ = registry_migrate::run_one_time_migration(&db, &paths)?;

        let prefs = Arc::new(PrefsStore::new(Arc::clone(&db)));
        let profile_lock = ProfileLock;
        let app_state = Arc::new(AppState::new(Arc::clone(&prefs), screen_scale));
        let image_cache = Arc::new(ImageCache::new(paths.image_cache_dir.clone()));
        let trickplay = Arc::new(TrickplayCache::new());
        let (events, _) = broadcast::channel(256);

        let downloads = DownloadManager::new(
            Arc::clone(&db),
            Arc::clone(&prefs),
            paths.downloads_dir.clone(),
            events.clone(),
        );
        let seerr = Arc::new(SeerrService::new());
        let syncplay = Arc::new(SyncPlayService::new());
        let socket = Arc::new(SessionSocketManager::new(
            events.clone(),
            Arc::clone(&syncplay),
        ));
        let dj_voice = Arc::new(DjVoiceService::new(speech_backend));
        let audio = AudioPlayer::new(
            Arc::clone(&prefs),
            events.clone(),
            Arc::clone(&dj_voice),
            paths.root_dir.join("music-cache"),
        );
        let video = VideoController::new(
            Arc::clone(&prefs),
            events.clone(),
            Arc::clone(&downloads),
            awake_guard,
        );
        video.set_mpv_log_path(paths.root_dir.join("mpv.log"));
        video.set_shader_cache_dir(paths.shader_cache_dir.clone());

        let core = Arc::new(Self {
            paths,
            db,
            prefs,
            profile_lock,
            app_state,
            image_cache,
            trickplay,
            downloads,
            seerr,
            syncplay,
            socket,
            dj_voice,
            audio,
            video,
            events,
            listeners_started: AtomicBool::new(false),
        });

        if tokio::runtime::Handle::try_current().is_ok() {
            core.start_background_listeners();
        }
        Ok(core)
    }

    pub async fn on_session_changed(&self) {
        let client = self.app_state.client().await;
        self.downloads.attach(client.clone()).await;
        if let Some(c) = client {
            self.socket.start(c.clone()).await;
            let seerr = Arc::clone(&self.seerr);
            tokio::spawn(async move {
                let _ = seerr.restore_from_jellyfin(&c).await;
            });
        } else {
            self.socket.stop().await;
            self.seerr.clear().await;
        }
        let snap = self.app_state.snapshot().await;
        let _ = self.events.send(AppEvent::SessionChanged(snap));
    }

    pub fn start_background_listeners(self: &Arc<Self>) {
        if self.listeners_started.swap(true, Ordering::SeqCst) {
            return;
        }
        let mut rx = self.events.subscribe();
        let weak = Arc::downgrade(self);
        tokio::spawn(async move {
            while let Ok(ev) = rx.recv().await {
                let Some(this) = weak.upgrade() else {
                    break;
                };
                if let AppEvent::RemotePlaystate {
                    command,
                    seek_ticks,
                } = ev
                {
                    let video = Arc::clone(&this.video);
                    tokio::spawn(async move {
                        video.handle_remote_playstate(&command, seek_ticks).await;
                    });
                }
            }
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::player::dj_voice::NoopSpeechBackend;
    use crate::player::video_controller::NoopAwakeGuard;

    #[test]
    fn init_succeeds_without_tokio_runtime() {
        let dir = tempfile::tempdir().unwrap();
        let core = HuefinCore::init(
            AppPaths::from_root(dir.path().to_path_buf()),
            1.0,
            Arc::new(NoopSpeechBackend),
            Arc::new(NoopAwakeGuard),
        )
        .expect("HuefinCore::init should succeed cleanly without an active Tokio runtime");
        assert!(!core.listeners_started.load(Ordering::SeqCst));
    }
}
