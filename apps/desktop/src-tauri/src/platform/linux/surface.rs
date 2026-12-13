use huefin_core::player::video_controller::VideoSurfaceConfig;
use raw_window_handle::{HasWindowHandle, RawWindowHandle};
use tauri::WebviewWindow;

pub fn configure_surface(
    window: &WebviewWindow,
    use_child_hwnd_fallback: bool,
) -> VideoSurfaceConfig {
    let wid = window.window_handle().ok().and_then(|h| match h.as_raw() {
        RawWindowHandle::Xlib(x) => Some(x.window as i64),
        RawWindowHandle::Xcb(x) => Some(x.window.get() as i64),
        _ => None,
    });
    VideoSurfaceConfig {
        wid,
        use_child_hwnd_fallback,
    }
}
