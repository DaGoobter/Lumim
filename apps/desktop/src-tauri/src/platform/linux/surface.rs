//! Draws video inside the app's window on Linux, underneath the app's own controls.
//!
//! The window holds a web view (the whole interface, see-through while a video plays). `install` slides an OpenGL
//! area in behind it, and mpv draws into that area. Giving mpv the window's id instead (`--wid`) makes it open a
//! window on top of the web view, which hides every control.

use std::cell::RefCell;
use std::ffi::{CStr, c_char, c_void};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock, mpsc};
use std::time::Duration;

use gtk::glib;
use gtk::prelude::*;
use huefin_core::error::{HuefinError, HuefinResult};
use huefin_core::player::mpv_ffi::{MpvRenderContext, MpvRenderTarget};
use huefin_core::player::video_controller::{VideoSurfaceConfig, VideoSurfaceHost};
use raw_window_handle::{HasDisplayHandle, RawDisplayHandle};
use tauri::WebviewWindow;

struct Stage {
    area: gtk::GLArea,
    renderer: Option<MpvRenderContext>,
    x11_display: *mut c_void,
    wl_display: *mut c_void,
}

thread_local! {
    /// Only ever set on the main (GTK) thread.
    static STAGE: RefCell<Option<Stage>> = const { RefCell::new(None) };
}

/// True while a "draw the next frame" request is already on its way to the main thread.
static FRAME_QUEUED: AtomicBool = AtomicBool::new(false);

fn engine_error(msg: impl Into<String>) -> HuefinError {
    HuefinError::Engine(msg.into())
}

/// Puts the video area behind the web view. Call once, on the main thread, when the window has been created.
pub fn install(window: &WebviewWindow) {
    if let Err(e) = try_install(window) {
        tracing::warn!("Video can't be drawn inside the app's window: {e}");
    }
}

fn try_install(window: &WebviewWindow) -> HuefinResult<()> {
    let vbox = window
        .default_vbox()
        .map_err(|e| engine_error(e.to_string()))?;
    let web_view = vbox
        .children()
        .into_iter()
        .find(|w| w.type_().name().contains("WebView"))
        .ok_or_else(|| engine_error("the window has no web view"))?;

    let area = gtk::GLArea::new();
    // Redraw the video only when mpv has a new frame, not each time a button lights up.
    area.set_auto_render(false);
    area.set_no_show_all(true);
    area.connect_resize(|area, _, _| area.queue_render());
    area.connect_render(|area, _| {
        draw(area);
        glib::Propagation::Stop
    });
    area.connect_unrealize(|_| detach());

    let overlay = gtk::Overlay::new();
    // Solid black at the very back. The page turns see-through as soon as the player opens, and without this the
    // desktop shows through until the first frame is drawn.
    overlay.connect_draw(|_, cr| {
        cr.set_source_rgb(0.0, 0.0, 0.0);
        let _ = cr.paint();
        glib::Propagation::Proceed
    });
    vbox.remove(&web_view);
    overlay.add(&area);
    overlay.add_overlay(&web_view);
    vbox.pack_start(&overlay, true, true, 0);
    overlay.show();
    web_view.show();
    web_view.grab_focus();

    let (mut x11_display, mut wl_display) = (std::ptr::null_mut(), std::ptr::null_mut());
    match window.display_handle().map(|h| h.as_raw()) {
        Ok(RawDisplayHandle::Xlib(d)) => {
            x11_display = d.display.map_or(std::ptr::null_mut(), |p| p.as_ptr())
        }
        Ok(RawDisplayHandle::Wayland(d)) => wl_display = d.display.as_ptr(),
        _ => {}
    }
    STAGE.with(|s| {
        *s.borrow_mut() = Some(Stage {
            area,
            renderer: None,
            x11_display,
            wl_display,
        })
    });
    Ok(())
}

fn draw(area: &gtk::GLArea) {
    const GL_DRAW_FRAMEBUFFER_BINDING: u32 = 0x8CA6;
    type GetIntegerv = unsafe extern "C" fn(u32, *mut i32);
    STAGE.with(|s| {
        let Ok(stage) = s.try_borrow() else { return };
        let Some(renderer) = stage.as_ref().and_then(|s| s.renderer.as_ref()) else {
            return;
        };
        let get_integerv = gl_function(c"glGetIntegerv");
        if get_integerv.is_null() {
            return;
        }
        let mut fbo = 0;
        unsafe {
            std::mem::transmute::<*mut c_void, GetIntegerv>(get_integerv)(
                GL_DRAW_FRAMEBUFFER_BINDING,
                &mut fbo,
            );
        }
        let scale = area.scale_factor();
        renderer.render(
            fbo,
            area.allocated_width() * scale,
            area.allocated_height() * scale,
        );
    });
}

/// Main thread: creates mpv's renderer and shows the video area.
fn attach(target: MpvRenderTarget) -> HuefinResult<()> {
    detach();
    let (area, x11_display, wl_display) = STAGE
        .with(|s| {
            s.borrow()
                .as_ref()
                .map(|s| (s.area.clone(), s.x11_display, s.wl_display))
        })
        .ok_or_else(|| engine_error("the video area is missing"))?;
    area.show();
    area.realize();
    area.make_current();
    let created = if let Some(e) = area.error() {
        Err(engine_error(format!("OpenGL isn't available: {e}")))
    } else {
        // SAFETY: the area's OpenGL context was just made current, and the display belongs to the open window.
        unsafe { target.create_opengl(gl_proc_address, x11_display, wl_display) }
    };
    match created {
        Ok(renderer) => {
            renderer.set_update_callback(on_new_frame);
            STAGE.with(|s| {
                if let Some(stage) = s.borrow_mut().as_mut() {
                    stage.renderer = Some(renderer);
                }
            });
            area.queue_render();
            Ok(())
        }
        Err(e) => {
            area.hide();
            Err(e)
        }
    }
}

/// Main thread: removes mpv's renderer and hides the video area.
fn detach() {
    let taken = STAGE.with(|s| {
        s.borrow_mut()
            .as_mut()
            .and_then(|s| s.renderer.take().map(|r| (s.area.clone(), r)))
    });
    if let Some((area, renderer)) = taken {
        area.make_current();
        drop(renderer);
        area.hide();
    }
}

/// Called by mpv on its own thread when a frame is ready.
unsafe extern "C" fn on_new_frame(_: *mut c_void) {
    if FRAME_QUEUED.swap(true, Ordering::AcqRel) {
        return;
    }
    // Same priority as clicks and the web view's own updates, so a slow graphics card can't hold up the controls.
    glib::idle_add_full(glib::Priority::DEFAULT, || {
        FRAME_QUEUED.store(false, Ordering::Release);
        STAGE.with(|s| {
            if let Ok(stage) = s.try_borrow()
                && let Some(stage) = stage.as_ref()
            {
                stage.area.queue_render();
            }
        });
        glib::ControlFlow::Break
    });
}

/// libepoxy, which GTK already uses, finds OpenGL functions the right way for both X11 and Wayland.
fn gl_function(name: &CStr) -> *mut c_void {
    static EPOXY: OnceLock<Option<libloading::Library>> = OnceLock::new();
    let lib = EPOXY.get_or_init(|| unsafe {
        libloading::Library::new("libepoxy.so.0")
            .or_else(|_| libloading::Library::new("libepoxy.so"))
            .ok()
    });
    let Some(lib) = lib else {
        return std::ptr::null_mut();
    };
    let mut symbol = b"epoxy_".to_vec();
    symbol.extend_from_slice(name.to_bytes_with_nul());
    // Each epoxy symbol is a variable holding the function's address.
    unsafe {
        lib.get::<*const *mut c_void>(symbol.as_slice())
            .map_or(std::ptr::null_mut(), |var| **var)
    }
}

unsafe extern "C" fn gl_proc_address(_: *mut c_void, name: *const c_char) -> *mut c_void {
    let name = unsafe { CStr::from_ptr(name) };
    if name == c"glTexImage2D" && !gl_function(name).is_null() {
        return tex_image_2d as TexImage2D as *mut c_void;
    }
    gl_function(name)
}

type TexImage2D = unsafe extern "C" fn(u32, i32, i32, i32, i32, i32, u32, u32, *const c_void);

const GL_FLOAT: u32 = 0x1406;
const GL_RGBA: u32 = 0x1908;

/// Stands in for glTexImage2D to work around an mpv bug that randomly turned the whole picture black.
///
/// mpv uploads its scaling weights as a table and doesn't clear the unused slots, so they hold whatever was in
/// memory. The graphics card blends neighbouring slots (with a weight of 0 for the unused ones), and 0 times
/// "not a number" or infinity is still "not a number", which then spreads to every pixel.
unsafe extern "C" fn tex_image_2d(
    target: u32,
    level: i32,
    internal_format: i32,
    width: i32,
    height: i32,
    border: i32,
    format: u32,
    kind: u32,
    pixels: *const c_void,
) {
    let real = gl_function(c"glTexImage2D");
    if real.is_null() {
        return;
    }
    let real = unsafe { std::mem::transmute::<*mut c_void, TexImage2D>(real) };
    let mut cleaned = Vec::new();
    let mut data = pixels;
    // Only mpv's small float tables come through here with data; video frames use other formats and calls.
    if !pixels.is_null() && kind == GL_FLOAT && format == GL_RGBA && width > 0 && height > 0 {
        let len = width as usize * height as usize * 4;
        cleaned.extend_from_slice(unsafe { std::slice::from_raw_parts(pixels.cast::<f32>(), len) });
        clear_junk(&mut cleaned);
        data = cleaned.as_ptr().cast();
    }
    unsafe {
        real(
            target,
            level,
            internal_format,
            width,
            height,
            border,
            format,
            kind,
            data,
        )
    }
}

/// Zeroes values that aren't numbers or don't fit the table's 16-bit floats (those would become infinity).
fn clear_junk(values: &mut [f32]) {
    const LARGEST_HALF_FLOAT: f32 = 65504.0;
    for v in values {
        if !v.is_finite() || v.abs() > LARGEST_HALF_FLOAT {
            *v = 0.0;
        }
    }
}

/// Runs `job` on the main thread and waits for its answer. If the main thread doesn't get to it in time the job is
/// cancelled and will never run.
fn on_main_thread<T: Send + 'static>(job: impl FnOnce() -> T + Send + 'static) -> Option<T> {
    let (tx, rx) = mpsc::channel();
    let cancelled = Arc::new(Mutex::new(false));
    let flag = Arc::clone(&cancelled);
    glib::MainContext::default().invoke_with_priority(glib::Priority::HIGH, move || {
        let cancelled = flag.lock().unwrap_or_else(|e| e.into_inner());
        if !*cancelled {
            let _ = tx.send(job());
        }
    });
    if let Ok(answer) = rx.recv_timeout(Duration::from_secs(10)) {
        return Some(answer);
    }
    // Waits here if the job is running right now, so what it uses can't be freed under it.
    *cancelled.lock().unwrap_or_else(|e| e.into_inner()) = true;
    rx.try_recv().ok()
}

struct LinuxVideoSurfaceHost;

impl VideoSurfaceHost for LinuxVideoSurfaceHost {
    fn attach_swapchain(&self, _swapchain_ptr: usize) {}
    fn detach_swapchain(&self) {}

    fn attach_render(&self, target: MpvRenderTarget) -> HuefinResult<Box<dyn FnOnce() + Send>> {
        on_main_thread(move || attach(target))
            .unwrap_or_else(|| Err(engine_error("the app's window didn't respond")))?;
        Ok(Box::new(|| {
            on_main_thread(detach);
        }))
    }
}

pub fn create_surface_host() -> Arc<dyn VideoSurfaceHost> {
    Arc::new(LinuxVideoSurfaceHost)
}

pub fn configure_surface(
    window: &WebviewWindow,
    use_child_hwnd_fallback: bool,
) -> VideoSurfaceConfig {
    let (width, height) = window
        .inner_size()
        .map(|s| (s.width.max(1), s.height.max(1)))
        .unwrap_or((1280, 720));
    VideoSurfaceConfig {
        wid: None,
        use_child_hwnd_fallback,
        width,
        height,
        // XWayland and OpenGL drawing have no HDR, so on Wayland HDR videos still get mpv's own window.
        hdr_own_window: super::display::wayland_session(),
        own_window: super::display::app_is_native_wayland(),
        app_draws_video: true,
    }
}

pub fn resize_surface(_window: &WebviewWindow, _width: u32, _height: u32) {}

pub fn hide_surface(_window: &WebviewWindow) {}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn junk_in_scaling_tables_is_cleared_and_real_weights_are_kept() {
        let mut v = [
            1.0,
            -0.125,
            f32::NAN,
            f32::INFINITY,
            f32::NEG_INFINITY,
            1e30,
            0.0,
        ];
        clear_junk(&mut v);
        assert_eq!(v, [1.0, -0.125, 0.0, 0.0, 0.0, 0.0, 0.0]);
    }
}
