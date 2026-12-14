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
    let native_wayland = super::display::app_is_native_wayland();
    VideoSurfaceConfig {
        wid: if native_wayland { None } else { wid },
        use_child_hwnd_fallback,
        width,
        height,
        hdr_own_window: super::display::wayland_session(),
        own_window: native_wayland,
    }
}

pub fn resize_surface(_window: &WebviewWindow, _width: u32, _height: u32) {}

pub fn hide_surface(_window: &WebviewWindow) {}
