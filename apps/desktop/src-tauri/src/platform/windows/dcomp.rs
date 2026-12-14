use std::ffi::c_void;
use std::sync::{Arc, Mutex, Once, OnceLock, mpsc};

use huefin_core::player::video_controller::{VideoSurfaceConfig, VideoSurfaceHost};
use raw_window_handle::{HasWindowHandle, RawWindowHandle};
use tauri::WebviewWindow;
use windows::Win32::Foundation::{HWND, LPARAM, LRESULT, RECT, WPARAM};
use windows::Win32::Graphics::DirectComposition::{
    DCompositionCreateDevice, IDCompositionDevice, IDCompositionTarget, IDCompositionVisual,
};
use windows::Win32::Graphics::Dxgi::IDXGIDevice;
use windows::Win32::Graphics::Gdi::{BLACK_BRUSH, GetStockObject, HBRUSH};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Threading::GetCurrentThreadId;
use windows::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, GetClientRect, GetWindowThreadProcessId, HWND_BOTTOM,
    RegisterClassExW, SW_HIDE, SWP_NOACTIVATE, SWP_SHOWWINDOW, SetWindowPos, ShowWindow,
    WINDOW_EX_STYLE, WNDCLASSEXW, WS_CHILD, WS_CLIPSIBLINGS, WS_DISABLED,
};
use windows::core::{IUnknown, Interface, PCWSTR};

struct DCompSession {
    parent_hwnd: isize,
    device: IDCompositionDevice,
    _target: IDCompositionTarget,
    visual: IDCompositionVisual,
}

// DirectComposition interfaces are MTA/free-threaded safe when externally synchronized by Mutex.
unsafe impl Send for DCompSession {}
unsafe impl Sync for DCompSession {}

impl DCompSession {
    unsafe fn new(parent_hwnd: isize) -> Option<Self> {
        if parent_hwnd == 0 {
            return None;
        }
        let hwnd = HWND(parent_hwnd as *mut c_void);
        let device: IDCompositionDevice =
            match unsafe { DCompositionCreateDevice::<Option<&IDXGIDevice>, _>(None) } {
                Ok(dev) => dev,
                Err(err) => {
                    tracing::warn!("DCompositionCreateDevice failed: {err}");
                    return None;
                }
            };
        // topmost = false places the DirectComposition visual behind WebView2's child HWND.
        let target = match unsafe { device.CreateTargetForHwnd(hwnd, false) } {
            Ok(t) => t,
            Err(err) => {
                tracing::warn!("DirectComposition CreateTargetForHwnd failed: {err}");
                return None;
            }
        };
        let visual = match unsafe { device.CreateVisual() } {
            Ok(v) => v,
            Err(err) => {
                tracing::warn!("DirectComposition CreateVisual failed: {err}");
                return None;
            }
        };
        if let Err(err) = unsafe { target.SetRoot(&visual) } {
            tracing::warn!("DirectComposition SetRoot failed: {err}");
            return None;
        }
        if let Err(err) = unsafe { device.Commit() } {
            tracing::warn!("DirectComposition initial Commit failed: {err}");
            return None;
        }
        Some(Self {
            parent_hwnd,
            device,
            _target: target,
            visual,
        })
    }
}

#[derive(Default)]
struct SurfaceState {
    parent_hwnd: isize,
    dcomp: Option<DCompSession>,
    fallback_child: isize,
}

#[derive(Default)]
pub struct WindowsVideoSurfaceHost {
    state: Mutex<SurfaceState>,
}

impl WindowsVideoSurfaceHost {
    pub fn shared() -> Arc<Self> {
        static HOST: OnceLock<Arc<WindowsVideoSurfaceHost>> = OnceLock::new();
        Arc::clone(HOST.get_or_init(|| Arc::new(Self::default())))
    }
}

impl VideoSurfaceHost for WindowsVideoSurfaceHost {
    fn attach_swapchain(&self, swapchain_ptr: usize) {
        if swapchain_ptr == 0 {
            return;
        }
        let mut guard = self.state.lock().unwrap();
        let parent = guard.parent_hwnd;
        if parent == 0 {
            return;
        }
        if guard
            .dcomp
            .as_ref()
            .is_none_or(|session| session.parent_hwnd != parent)
        {
            guard.dcomp = unsafe { DCompSession::new(parent) };
        }
        if let Some(dcomp) = guard.dcomp.as_ref() {
            unsafe {
                let raw = swapchain_ptr as *mut c_void;
                if let Some(unk) = <IUnknown as Interface>::from_raw_borrowed(&raw) {
                    if let Err(err) = dcomp.visual.SetContent(unk) {
                        tracing::warn!("DirectComposition SetContent failed: {err}");
                    } else if let Err(err) = dcomp.device.Commit() {
                        tracing::warn!("DirectComposition Commit failed after SetContent: {err}");
                    }
                }
            }
        }
    }

    fn detach_swapchain(&self) {
        let guard = self.state.lock().unwrap();
        if let Some(dcomp) = guard.dcomp.as_ref() {
            unsafe {
                if let Err(err) = dcomp.visual.SetContent(None::<&IUnknown>) {
                    tracing::warn!("DirectComposition SetContent(None) failed: {err}");
                } else if let Err(err) = dcomp.device.Commit() {
                    tracing::warn!("DirectComposition Commit failed on detach: {err}");
                }
            }
        }
    }
}

pub fn create_surface_host() -> Arc<dyn VideoSurfaceHost> {
    WindowsVideoSurfaceHost::shared()
}

fn parent_hwnd_for(window: &WebviewWindow) -> isize {
    window
        .window_handle()
        .ok()
        .and_then(|h| match h.as_raw() {
            RawWindowHandle::Win32(win32) => Some(win32.hwnd.get()),
            _ => None,
        })
        .unwrap_or(0)
}

fn client_size(window: &WebviewWindow, parent_hwnd: isize) -> (u32, u32) {
    if parent_hwnd != 0 {
        let mut rect = RECT::default();
        if unsafe { GetClientRect(HWND(parent_hwnd as *mut c_void), &mut rect) }.is_ok() {
            let w = (rect.right - rect.left).max(1) as u32;
            let h = (rect.bottom - rect.top).max(1) as u32;
            return (w, h);
        }
    }
    window
        .inner_size()
        .map(|s| (s.width.max(1), s.height.max(1)))
        .unwrap_or((1280, 720))
}

fn run_on_owner_thread<R, F>(window: &WebviewWindow, parent_hwnd: isize, f: F) -> Option<R>
where
    R: Send + 'static,
    F: FnOnce() -> R + Send + 'static,
{
    let on_owner_thread = if parent_hwnd != 0 {
        unsafe {
            GetCurrentThreadId() == GetWindowThreadProcessId(HWND(parent_hwnd as *mut c_void), None)
        }
    } else {
        false
    };
    if on_owner_thread {
        return Some(f());
    }
    let (tx, rx) = mpsc::channel();
    if window
        .run_on_main_thread(move || {
            let _ = tx.send(f());
        })
        .is_err()
    {
        return None;
    }
    rx.recv().ok()
}

unsafe extern "system" fn surface_wnd_proc(
    hwnd: HWND,
    msg: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    unsafe { DefWindowProcW(hwnd, msg, wparam, lparam) }
}

unsafe fn ensure_child_surface_hwnd(
    parent_hwnd: isize,
    existing_child: isize,
    width: u32,
    height: u32,
) -> isize {
    if parent_hwnd == 0 {
        return 0;
    }
    let parent = HWND(parent_hwnd as *mut c_void);
    let child = if existing_child != 0 {
        HWND(existing_child as *mut c_void)
    } else {
        static REGISTER_CLASS: Once = Once::new();
        let class_utf16: Vec<u16> = "HuefinMpvSurface\0".encode_utf16().collect();
        let hmodule = unsafe { GetModuleHandleW(None) }.unwrap_or_default();
        let hinstance = hmodule.into();
        REGISTER_CLASS.call_once(|| {
            let bg = unsafe { GetStockObject(BLACK_BRUSH) };
            let wc = WNDCLASSEXW {
                cbSize: std::mem::size_of::<WNDCLASSEXW>() as u32,
                lpfnWndProc: Some(surface_wnd_proc),
                hInstance: hinstance,
                hbrBackground: HBRUSH(bg.0),
                lpszClassName: PCWSTR(class_utf16.as_ptr()),
                ..Default::default()
            };
            unsafe {
                RegisterClassExW(&wc);
            }
        });
        match unsafe {
            CreateWindowExW(
                WINDOW_EX_STYLE::default(),
                PCWSTR(class_utf16.as_ptr()),
                PCWSTR::null(),
                WS_CHILD | WS_CLIPSIBLINGS | WS_DISABLED,
                0,
                0,
                width as i32,
                height as i32,
                Some(parent),
                None,
                Some(hinstance),
                None,
            )
        } {
            Ok(created) => created,
            Err(_) => return 0,
        }
    };

    unsafe {
        let _ = SetWindowPos(
            child,
            Some(HWND_BOTTOM),
            0,
            0,
            width as i32,
            height as i32,
            SWP_NOACTIVATE | SWP_SHOWWINDOW,
        );
    }
    child.0 as isize
}

/// Configures DirectComposition surface behind WebView2 (`topmost = false`) for 4K HDR10/DV
/// pass-through presentation, or shows a dedicated WS_DISABLED child HWND at `HWND_BOTTOM` fallback.
pub fn configure_surface(
    window: &WebviewWindow,
    use_child_hwnd_fallback: bool,
) -> VideoSurfaceConfig {
    let host = WindowsVideoSurfaceHost::shared();
    let parent_hwnd = parent_hwnd_for(window);
    let (width, height) = client_size(window, parent_hwnd);

    let (existing_child, should_hide_child) = {
        let mut guard = host.state.lock().unwrap();
        guard.parent_hwnd = parent_hwnd;
        if !use_child_hwnd_fallback {
            if parent_hwnd != 0
                && guard
                    .dcomp
                    .as_ref()
                    .is_none_or(|session| session.parent_hwnd != parent_hwnd)
            {
                guard.dcomp = unsafe { DCompSession::new(parent_hwnd) };
            }
            (guard.fallback_child, guard.fallback_child != 0)
        } else {
            if let Some(dcomp) = guard.dcomp.as_ref() {
                unsafe {
                    let _ = dcomp.visual.SetContent(None::<&IUnknown>);
                    let _ = dcomp.device.Commit();
                }
            }
            (guard.fallback_child, false)
        }
    };

    if !use_child_hwnd_fallback {
        if should_hide_child && existing_child != 0 {
            run_on_owner_thread(window, parent_hwnd, move || unsafe {
                let _ = ShowWindow(HWND(existing_child as *mut c_void), SW_HIDE);
            });
        }
        return VideoSurfaceConfig {
            wid: None,
            use_child_hwnd_fallback: false,
            width,
            height,
        };
    }

    let child_hwnd = run_on_owner_thread(window, parent_hwnd, move || unsafe {
        ensure_child_surface_hwnd(parent_hwnd, existing_child, width, height)
    })
    .unwrap_or(0);

    if child_hwnd != 0 {
        let mut guard = host.state.lock().unwrap();
        guard.fallback_child = child_hwnd;
    }

    VideoSurfaceConfig {
        wid: (child_hwnd != 0).then_some(child_hwnd as i64),
        use_child_hwnd_fallback: true,
        width,
        height,
    }
}

pub fn resize_surface(window: &WebviewWindow, width: u32, height: u32) {
    if width == 0 || height == 0 {
        return;
    }
    let host = WindowsVideoSurfaceHost::shared();
    let (parent_hwnd, child_hwnd) = {
        let guard = host.state.lock().unwrap();
        (guard.parent_hwnd, guard.fallback_child)
    };
    if child_hwnd != 0 {
        run_on_owner_thread(window, parent_hwnd, move || unsafe {
            let _ = SetWindowPos(
                HWND(child_hwnd as *mut c_void),
                Some(HWND_BOTTOM),
                0,
                0,
                width as i32,
                height as i32,
                SWP_NOACTIVATE,
            );
        });
    }
}

pub fn hide_surface(window: &WebviewWindow) {
    let host = WindowsVideoSurfaceHost::shared();
    host.detach_swapchain();
    let (parent_hwnd, child_hwnd) = {
        let guard = host.state.lock().unwrap();
        (guard.parent_hwnd, guard.fallback_child)
    };
    if child_hwnd != 0 {
        run_on_owner_thread(window, parent_hwnd, move || unsafe {
            let _ = ShowWindow(HWND(child_hwnd as *mut c_void), SW_HIDE);
        });
    }
}
