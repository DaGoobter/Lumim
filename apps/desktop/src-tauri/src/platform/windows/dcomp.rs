use std::ffi::c_void;

use huefin_core::player::video_controller::VideoSurfaceConfig;
use raw_window_handle::{HasWindowHandle, RawWindowHandle};
use tauri::WebviewWindow;
use windows::Win32::Foundation::HWND;
use windows::Win32::Graphics::DirectComposition::{
    DCompositionCreateDevice, IDCompositionDesktopDevice,
};
use windows::Win32::Graphics::Dxgi::IDXGIDevice;

/// Prepares DirectComposition surface target behind WebView2 (topmost = false) for 4K HDR10/DV
/// pass-through presentation, while allowing child-HWND WID fallback if toggled in Settings.
pub fn configure_surface(
    window: &WebviewWindow,
    use_child_hwnd_fallback: bool,
) -> VideoSurfaceConfig {
    let hwnd_val = window.window_handle().ok().and_then(|h| match h.as_raw() {
        RawWindowHandle::Win32(win32) => Some(win32.hwnd.get()),
        _ => None,
    });

    if !use_child_hwnd_fallback && let Some(raw_hwnd) = hwnd_val {
        unsafe {
            let hwnd = HWND(raw_hwnd as *mut c_void);
            if let Ok(device) =
                DCompositionCreateDevice::<Option<&IDXGIDevice>, IDCompositionDesktopDevice>(None)
            {
                // Bind target with topmost = false so DComp composition visual sits beneath WebView2's visual tree.
                if let Ok(target) = device.CreateTargetForHwnd(hwnd, false)
                    && let Ok(visual) = device.CreateVisual()
                {
                    let _ = target.SetRoot(&visual);
                    let _ = device.Commit();
                }
            }
        }
    }

    VideoSurfaceConfig {
        wid: hwnd_val.map(|v| v as i64),
        use_child_hwnd_fallback,
    }
}
