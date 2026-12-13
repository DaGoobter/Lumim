use std::sync::Arc;

use huefin_core::player::dj_voice::SpeechBackend;
use huefin_core::player::video_controller::{AwakeGuard, VideoSurfaceConfig};
use tauri::WebviewWindow;

#[cfg(windows)]
pub mod windows;

#[cfg(not(windows))]
pub mod linux;

pub fn create_awake_guard() -> Arc<dyn AwakeGuard> {
    #[cfg(windows)]
    {
        Arc::new(windows::awake::WindowsAwakeGuard::default())
    }
    #[cfg(not(windows))]
    {
        Arc::new(linux::awake::LinuxAwakeGuard::default())
    }
}

pub fn create_speech_backend() -> Arc<dyn SpeechBackend> {
    #[cfg(windows)]
    {
        Arc::new(windows::speech::WindowsSpeechBackend)
    }
    #[cfg(not(windows))]
    {
        Arc::new(linux::speech::LinuxSpeechBackend)
    }
}

pub fn configure_video_surface(
    window: &WebviewWindow,
    use_child_hwnd_fallback: bool,
) -> VideoSurfaceConfig {
    #[cfg(windows)]
    {
        windows::dcomp::configure_surface(window, use_child_hwnd_fallback)
    }
    #[cfg(not(windows))]
    {
        linux::surface::configure_surface(window, use_child_hwnd_fallback)
    }
}

pub fn update_media_controls(title: &str, artist: &str, is_playing: bool) {
    #[cfg(windows)]
    {
        windows::smtc::update(title, artist, is_playing);
    }
    #[cfg(not(windows))]
    {
        linux::mpris::update(title, artist, is_playing);
    }
}
