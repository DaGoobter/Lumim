use std::ffi::c_void;
use std::mem::size_of;
use std::sync::atomic::{AtomicU64, Ordering};

use raw_window_handle::{HasWindowHandle, RawWindowHandle};
use tauri::WebviewWindow;
use windows::Win32::Foundation::{HWND, LPARAM, LRESULT, RECT, WPARAM};
use windows::Win32::Graphics::Dwm::{
    DWM_WINDOW_CORNER_PREFERENCE, DWMWA_USE_IMMERSIVE_DARK_MODE, DWMWA_WINDOW_CORNER_PREFERENCE,
    DWMWCP_ROUND, DwmSetWindowAttribute,
};
use windows::Win32::System::Threading::GetCurrentThreadId;
use windows::Win32::UI::Shell::{DefSubclassProc, SetWindowSubclass};
use windows::Win32::UI::WindowsAndMessaging::{
    GetClientRect, GetWindowRect, GetWindowThreadProcessId, IsZoomed, WM_SIZING, WMSZ_BOTTOM,
    WMSZ_BOTTOMLEFT, WMSZ_BOTTOMRIGHT, WMSZ_LEFT, WMSZ_RIGHT, WMSZ_TOP, WMSZ_TOPLEFT,
    WMSZ_TOPRIGHT,
};

const HUEFIN_SUBCLASS_ID: usize = 0x4846_0001;
static LOCKED_ASPECT_BITS: AtomicU64 = AtomicU64::new(0);

fn hwnd_for(window: &WebviewWindow) -> isize {
    window
        .window_handle()
        .ok()
        .and_then(|h| match h.as_raw() {
            RawWindowHandle::Win32(win32) => Some(win32.hwnd.get()),
            _ => None,
        })
        .unwrap_or(0)
}

unsafe extern "system" fn huefin_window_subclass(
    hwnd: HWND,
    msg: u32,
    wparam: WPARAM,
    lparam: LPARAM,
    _uid: usize,
    _ref_data: usize,
) -> LRESULT {
    if msg == WM_SIZING && lparam.0 != 0 {
        let bits = LOCKED_ASPECT_BITS.load(Ordering::Relaxed);
        if bits != 0 && !unsafe { IsZoomed(hwnd) }.as_bool() {
            let ar = f64::from_bits(bits);
            if ar.is_finite() && ar > 0.2 && ar < 5.0 {
                let mut win_rect = RECT::default();
                let mut client_rect = RECT::default();
                if unsafe { GetWindowRect(hwnd, &mut win_rect) }.is_ok()
                    && unsafe { GetClientRect(hwnd, &mut client_rect) }.is_ok()
                {
                    let frame_w =
                        (win_rect.right - win_rect.left) - (client_rect.right - client_rect.left);
                    let frame_h =
                        (win_rect.bottom - win_rect.top) - (client_rect.bottom - client_rect.top);
                    let rect = unsafe { &mut *(lparam.0 as *mut RECT) };
                    let min_client_w = 480i32;
                    let min_client_h = 270i32;
                    let cur_client_w = ((rect.right - rect.left) - frame_w).max(min_client_w);
                    let cur_client_h = ((rect.bottom - rect.top) - frame_h).max(min_client_h);

                    match wparam.0 as u32 {
                        WMSZ_LEFT | WMSZ_RIGHT => {
                            let target_h = (cur_client_w as f64 / ar).round() as i32;
                            rect.bottom = rect.top + frame_h + target_h.max(min_client_h);
                        }
                        WMSZ_TOP | WMSZ_BOTTOM => {
                            let target_w = (cur_client_h as f64 * ar).round() as i32;
                            rect.right = rect.left + frame_w + target_w.max(min_client_w);
                        }
                        WMSZ_TOPLEFT | WMSZ_TOPRIGHT => {
                            let target_h = (cur_client_w as f64 / ar).round() as i32;
                            rect.top = rect.bottom - frame_h - target_h.max(min_client_h);
                        }
                        WMSZ_BOTTOMLEFT | WMSZ_BOTTOMRIGHT => {
                            let target_h = (cur_client_w as f64 / ar).round() as i32;
                            rect.bottom = rect.top + frame_h + target_h.max(min_client_h);
                        }
                        _ => {}
                    }
                    return LRESULT(1);
                }
            }
        }
    }
    unsafe { DefSubclassProc(hwnd, msg, wparam, lparam) }
}

pub fn init_window(window: &WebviewWindow) {
    let parent_hwnd = hwnd_for(window);
    if parent_hwnd == 0 {
        return;
    }

    let install = move || unsafe {
        let hwnd = HWND(parent_hwnd as *mut c_void);
        let dark: i32 = 1;
        let _ = DwmSetWindowAttribute(
            hwnd,
            DWMWA_USE_IMMERSIVE_DARK_MODE,
            &dark as *const i32 as *const c_void,
            size_of::<i32>() as u32,
        );
        let corner = DWMWCP_ROUND;
        let _ = DwmSetWindowAttribute(
            hwnd,
            DWMWA_WINDOW_CORNER_PREFERENCE,
            &corner as *const DWM_WINDOW_CORNER_PREFERENCE as *const c_void,
            size_of::<DWM_WINDOW_CORNER_PREFERENCE>() as u32,
        );
        let _ = SetWindowSubclass(hwnd, Some(huefin_window_subclass), HUEFIN_SUBCLASS_ID, 0);
    };

    let on_owner = unsafe {
        GetCurrentThreadId() == GetWindowThreadProcessId(HWND(parent_hwnd as *mut c_void), None)
    };
    if on_owner {
        install();
    } else {
        let _ = window.run_on_main_thread(install);
    }
}

pub fn set_aspect_lock(aspect: Option<f64>) {
    let bits = aspect
        .filter(|a| a.is_finite() && *a > 0.2 && *a < 5.0)
        .map(f64::to_bits)
        .unwrap_or(0);
    LOCKED_ASPECT_BITS.store(bits, Ordering::Relaxed);
}
