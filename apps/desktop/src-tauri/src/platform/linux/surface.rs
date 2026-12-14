use std::sync::Arc;

use huefin_core::player::video_controller::{
    NoopVideoSurfaceHost, VideoSurfaceConfig, VideoSurfaceHost,
};
use raw_window_handle::{HasWindowHandle, RawWindowHandle};
use tauri::WebviewWindow;

pub fn create_surface_host() -> Arc<dyn VideoSurfaceHost> {
    Arc::new(NoopVideoSurfaceHost)
}

pub fn configure_surface(
    window: &WebviewWindow,
    use_child_hwnd_fallback: bool,
) -> VideoSurfaceConfig {
    let wid = window.window_handle().ok().and_then(|h| match h.as_raw() {
        RawWindowHandle::Xlib(x) => Some(x.window as i64),
        RawWindowHandle::Xcb(x) => Some(x.window.get() as i64),
        _ => None,
    });
    let (width, height) = window
        .inner_size()
        .map(|s| (s.width.max(1), s.height.max(1)))
        .unwrap_or((1280, 720));
    VideoSurfaceConfig {
        wid,
        use_child_hwnd_fallback,
        width,
        height,
    }
}

pub fn resize_surface(_window: &WebviewWindow, _width: u32, _height: u32) {}

pub fn hide_surface(_window: &WebviewWindow) {}
