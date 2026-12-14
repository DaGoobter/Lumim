use std::ffi::c_void;
use std::sync::{Arc, Mutex, Once, OnceLock, mpsc};

use huefin_core::player::video_controller::{VideoSurfaceConfig, VideoSurfaceHost};
use raw_window_handle::{HasWindowHandle, RawWindowHandle};
use tauri::WebviewWindow;
use windows::Win32::Foundation::{HWND, LPARAM, LRESULT, POINT, RECT, WPARAM};
use windows::Win32::Graphics::Direct3D::{D3D_DRIVER_TYPE_HARDWARE, D3D_DRIVER_TYPE_WARP};
use windows::Win32::Graphics::Direct3D11::{
    D3D11_CREATE_DEVICE_BGRA_SUPPORT, D3D11_SDK_VERSION, D3D11CreateDevice, ID3D11Device,
    ID3D11DeviceContext, ID3D11RenderTargetView, ID3D11Texture2D,
};
use windows::Win32::Graphics::DirectComposition::{
    DCompositionCreateDevice, IDCompositionDevice, IDCompositionScaleTransform,
    IDCompositionSurface, IDCompositionTarget, IDCompositionVisual,
};
use windows::Win32::Graphics::Dxgi::Common::{DXGI_ALPHA_MODE_IGNORE, DXGI_FORMAT_B8G8R8A8_UNORM};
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
    _root_visual: IDCompositionVisual,
    _backdrop_visual: IDCompositionVisual,
    video_visual: IDCompositionVisual,
    _d3d_device: Option<ID3D11Device>,
    _backdrop_surface: Option<IDCompositionSurface>,
    _backdrop_scale: Option<IDCompositionScaleTransform>,
}

// DirectComposition interfaces are MTA/free-threaded safe when externally synchronized by Mutex.
unsafe impl Send for DCompSession {}
unsafe impl Sync for DCompSession {}

unsafe fn create_d3d11_device() -> Option<(ID3D11Device, ID3D11DeviceContext, IDXGIDevice)> {
    for driver in [D3D_DRIVER_TYPE_HARDWARE, D3D_DRIVER_TYPE_WARP] {
        let mut dev: Option<ID3D11Device> = None;
        let mut ctx: Option<ID3D11DeviceContext> = None;
        let res = unsafe {
            D3D11CreateDevice(
                None,
                driver,
                Default::default(),
                D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                None,
                D3D11_SDK_VERSION,
                Some(&mut dev),
                None,
                Some(&mut ctx),
            )
        };
        if res.is_ok()
            && let (Some(d), Some(c)) = (dev, ctx)
            && let Ok(dxgi) = d.cast::<IDXGIDevice>()
        {
            return Some((d, c, dxgi));
        }
    }
    None
}

unsafe fn create_black_backdrop(
    device: &IDCompositionDevice,
    d3d_dev: &ID3D11Device,
    d3d_ctx: &ID3D11DeviceContext,
    backdrop_visual: &IDCompositionVisual,
) -> Option<(IDCompositionSurface, IDCompositionScaleTransform)> {
    let surface =
        unsafe { device.CreateSurface(1, 1, DXGI_FORMAT_B8G8R8A8_UNORM, DXGI_ALPHA_MODE_IGNORE) }
            .ok()?;

    let mut offset = POINT::default();
    let tex: ID3D11Texture2D = match unsafe { surface.BeginDraw(None, &mut offset) } {
        Ok(t) => t,
        Err(err) => {
            tracing::warn!("DirectComposition backdrop BeginDraw failed: {err}");
            return None;
        }
    };
    let mut rtv: Option<ID3D11RenderTargetView> = None;
    let rtv_res = unsafe { d3d_dev.CreateRenderTargetView(&tex, None, Some(&mut rtv)) };
    if let (Ok(()), Some(view)) = (rtv_res, rtv.as_ref()) {
        unsafe { d3d_ctx.ClearRenderTargetView(view, &[0.0, 0.0, 0.0, 1.0]) };
    }
    drop(rtv);
    drop(tex);
    if let Err(err) = unsafe { surface.EndDraw() } {
        tracing::warn!("DirectComposition backdrop EndDraw failed: {err}");
        return None;
    }

    let scale = match unsafe { device.CreateScaleTransform() } {
        Ok(s) => s,
        Err(err) => {
            tracing::warn!("DirectComposition CreateScaleTransform failed: {err}");
            return None;
        }
    };
    // Oversize opaque 1x1 black backing surface; DWM clips it cleanly to the HWND even mid-drag before WM_SIZE.
    let _ = unsafe { scale.SetScaleX2(16384.0) };
    let _ = unsafe { scale.SetScaleY2(16384.0) };
    if let Err(err) = unsafe { backdrop_visual.SetContent(&surface) } {
        tracing::warn!("DirectComposition backdrop SetContent failed: {err}");
        return None;
    }
    if let Err(err) = unsafe { backdrop_visual.SetTransform(&scale) } {
        tracing::warn!("DirectComposition backdrop SetTransform failed: {err}");
        return None;
    }
    Some((surface, scale))
}

impl DCompSession {
    unsafe fn new(parent_hwnd: isize) -> Option<Self> {
        if parent_hwnd == 0 {
            return None;
        }
        let hwnd = HWND(parent_hwnd as *mut c_void);
        let d3d_bundle = unsafe { create_d3d11_device() };
        let dxgi_ref = d3d_bundle.as_ref().map(|(_, _, dxgi)| dxgi);

        // Must request IDCompositionDevice (V1); IDCompositionDesktopDevice fails E_NOINTERFACE in DCompositionCreateDevice.
        let device: IDCompositionDevice = match unsafe {
            DCompositionCreateDevice::<Option<&IDXGIDevice>, _>(dxgi_ref)
        } {
            Ok(dev) => dev,
            Err(err) => {
                tracing::warn!(
                    "DCompositionCreateDevice(dxgi) failed ({err}); retrying without DXGI device"
                );
                match unsafe { DCompositionCreateDevice::<Option<&IDXGIDevice>, _>(None) } {
                    Ok(dev) => dev,
                    Err(err2) => {
                        tracing::warn!("DCompositionCreateDevice failed: {err2}");
                        return None;
                    }
                }
            }
        };

        // topmost = false places the DirectComposition visual tree behind WebView2's child HWND.
        let target = match unsafe { device.CreateTargetForHwnd(hwnd, false) } {
            Ok(t) => t,
            Err(err) => {
                tracing::warn!("DirectComposition CreateTargetForHwnd failed: {err}");
                return None;
            }
        };
        let root_visual = match unsafe { device.CreateVisual() } {
            Ok(v) => v,
            Err(err) => {
                tracing::warn!("DirectComposition CreateVisual(root) failed: {err}");
                return None;
            }
        };
        let backdrop_visual = match unsafe { device.CreateVisual() } {
            Ok(v) => v,
            Err(err) => {
                tracing::warn!("DirectComposition CreateVisual(backdrop) failed: {err}");
                return None;
            }
        };
        let video_visual = match unsafe { device.CreateVisual() } {
            Ok(v) => v,
            Err(err) => {
                tracing::warn!("DirectComposition CreateVisual(video) failed: {err}");
                return None;
            }
        };

        let (backdrop_surface, backdrop_scale) = match d3d_bundle.as_ref() {
            Some((d3d_dev, d3d_ctx, _)) => {
                match unsafe { create_black_backdrop(&device, d3d_dev, d3d_ctx, &backdrop_visual) }
                {
                    Some((surf, sc)) => (Some(surf), Some(sc)),
                    None => (None, None),
                }
            }
            None => (None, None),
        };

        if let Err(err) = unsafe { root_visual.AddVisual(&backdrop_visual, false, None) } {
            tracing::warn!("DirectComposition AddVisual(backdrop) failed: {err}");
            return None;
        }
        if let Err(err) =
            unsafe { root_visual.AddVisual(&video_visual, true, Some(&backdrop_visual)) }
        {
            tracing::warn!("DirectComposition AddVisual(video) failed: {err}");
            return None;
        }
        if let Err(err) = unsafe { target.SetRoot(&root_visual) } {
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
            _root_visual: root_visual,
            _backdrop_visual: backdrop_visual,
            video_visual,
            _d3d_device: d3d_bundle.map(|(d, _, _)| d),
            _backdrop_surface: backdrop_surface,
            _backdrop_scale: backdrop_scale,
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
                    if let Err(err) = dcomp.video_visual.SetContent(unk) {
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
                if let Err(err) = dcomp.video_visual.SetContent(None::<&IUnknown>) {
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

pub fn ensure_backdrop(window: &WebviewWindow) {
    let parent_hwnd = parent_hwnd_for(window);
    if parent_hwnd == 0 {
        return;
    }
    let host = WindowsVideoSurfaceHost::shared();
    let mut guard = host.state.lock().unwrap();
    guard.parent_hwnd = parent_hwnd;
    if guard
        .dcomp
        .as_ref()
        .is_none_or(|session| session.parent_hwnd != parent_hwnd)
    {
        guard.dcomp = unsafe { DCompSession::new(parent_hwnd) };
    }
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
                    let _ = dcomp.video_visual.SetContent(None::<&IUnknown>);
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
            ..Default::default()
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
        ..Default::default()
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
