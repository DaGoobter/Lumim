use std::ffi::{CStr, CString, c_char, c_double, c_int, c_void};
use std::path::PathBuf;
use std::sync::Arc;

use libloading::Library;

use crate::error::{HuefinError, HuefinResult};

pub const MPV_FORMAT_NONE: c_int = 0;
pub const MPV_FORMAT_STRING: c_int = 1;
pub const MPV_FORMAT_FLAG: c_int = 3;
pub const MPV_FORMAT_INT64: c_int = 4;
pub const MPV_FORMAT_DOUBLE: c_int = 5;

pub const MPV_EVENT_NONE: c_int = 0;
pub const MPV_EVENT_SHUTDOWN: c_int = 1;
pub const MPV_EVENT_START_FILE: c_int = 6;
pub const MPV_EVENT_END_FILE: c_int = 7;
pub const MPV_EVENT_FILE_LOADED: c_int = 8;
pub const MPV_EVENT_VIDEO_RECONFIG: c_int = 17;
pub const MPV_EVENT_SEEK: c_int = 20;
pub const MPV_EVENT_PLAYBACK_RESTART: c_int = 21;

#[repr(C)]
pub struct RawMpvEvent {
    pub event_id: c_int,
    pub error: c_int,
    pub reply_userdata: u64,
    pub data: *mut c_void,
}

#[derive(Debug, Clone)]
pub struct MpvEvent {
    pub event_id: i32,
    pub error: i32,
    pub reply_userdata: u64,
    /// For MPV_EVENT_END_FILE: why the file ended (see `MPV_END_FILE_REASON_*`); -1 otherwise.
    pub end_reason: i32,
}

/// The file played to its end (the only end that should start the next episode).
pub const MPV_END_FILE_REASON_EOF: c_int = 0;
/// The file stopped because of an error (for example, the network went away).
pub const MPV_END_FILE_REASON_ERROR: c_int = 4;

type FnCreate = unsafe extern "C" fn() -> *mut c_void;
type FnInitialize = unsafe extern "C" fn(*mut c_void) -> c_int;
type FnTerminateDestroy = unsafe extern "C" fn(*mut c_void);
type FnSetOptionString = unsafe extern "C" fn(*mut c_void, *const c_char, *const c_char) -> c_int;
type FnSetPropertyString = unsafe extern "C" fn(*mut c_void, *const c_char, *const c_char) -> c_int;
type FnSetProperty = unsafe extern "C" fn(*mut c_void, *const c_char, c_int, *mut c_void) -> c_int;
type FnGetProperty = unsafe extern "C" fn(*mut c_void, *const c_char, c_int, *mut c_void) -> c_int;
type FnGetPropertyString = unsafe extern "C" fn(*mut c_void, *const c_char) -> *mut c_char;
type FnFree = unsafe extern "C" fn(*mut c_void);
type FnCommand = unsafe extern "C" fn(*mut c_void, *const *const c_char) -> c_int;
type FnWaitEvent = unsafe extern "C" fn(*mut c_void, c_double) -> *mut RawMpvEvent;
type FnWakeup = unsafe extern "C" fn(*mut c_void);
type FnRenderCreate =
    unsafe extern "C" fn(*mut *mut c_void, *mut c_void, *mut RawRenderParam) -> c_int;
type FnRenderSetUpdateCallback =
    unsafe extern "C" fn(*mut c_void, Option<unsafe extern "C" fn(*mut c_void)>, *mut c_void);
type FnRender = unsafe extern "C" fn(*mut c_void, *mut RawRenderParam) -> c_int;
type FnRenderFree = unsafe extern "C" fn(*mut c_void);

/// Looks up an OpenGL function by name for mpv (the first argument is unused).
pub type GlGetProcAddress = unsafe extern "C" fn(*mut c_void, *const c_char) -> *mut c_void;

#[repr(C)]
struct RawRenderParam {
    kind: c_int,
    data: *mut c_void,
}

#[repr(C)]
struct RawOpenGlInitParams {
    get_proc_address: GlGetProcAddress,
    get_proc_address_ctx: *mut c_void,
    /// Only read by libmpv 1.x; must be null there.
    extra_exts: *const c_char,
}

#[repr(C)]
struct RawOpenGlFbo {
    fbo: c_int,
    w: c_int,
    h: c_int,
    internal_format: c_int,
}

const RENDER_PARAM_API_TYPE: c_int = 1;
const RENDER_PARAM_OPENGL_INIT_PARAMS: c_int = 2;
const RENDER_PARAM_OPENGL_FBO: c_int = 3;
const RENDER_PARAM_FLIP_Y: c_int = 4;
const RENDER_PARAM_X11_DISPLAY: c_int = 8;
const RENDER_PARAM_WL_DISPLAY: c_int = 9;
const RENDER_PARAM_BLOCK_FOR_TARGET_TIME: c_int = 12;

/// mpv's drawing functions, used on Linux to draw the video inside the app's own window. Missing from very
/// old or cut-down libmpv builds, so they are optional.
#[derive(Clone, Copy)]
struct RenderFns {
    create: FnRenderCreate,
    set_update_callback: FnRenderSetUpdateCallback,
    render: FnRender,
    free: FnRenderFree,
}

/// mpv refuses to start (`mpv_create` returns null) unless numbers use the plain "C" format. GTK switches the
/// whole app to the user's language at startup (en_US.UTF-8 and so on), so on Linux it has to be put back.
/// Only number formatting inside C libraries changes; text and dates keep the user's language.
pub fn ensure_c_numeric_locale() {
    #[cfg(target_os = "linux")]
    unsafe {
        const LC_NUMERIC: c_int = 1;
        unsafe extern "C" {
            fn setlocale(category: c_int, locale: *const c_char) -> *mut c_char;
        }
        let current = setlocale(LC_NUMERIC, std::ptr::null());
        if current.is_null() || CStr::from_ptr(current) != c"C" {
            setlocale(LC_NUMERIC, c"C".as_ptr());
        }
    }
}

pub struct MpvLibrary {
    _lib: Library,
    create: FnCreate,
    initialize: FnInitialize,
    terminate_destroy: FnTerminateDestroy,
    set_option_string: FnSetOptionString,
    set_property_string: FnSetPropertyString,
    set_property: FnSetProperty,
    get_property: FnGetProperty,
    get_property_string: FnGetPropertyString,
    free: FnFree,
    command: FnCommand,
    wait_event: FnWaitEvent,
    wakeup: FnWakeup,
    render: Option<RenderFns>,
}

unsafe impl Send for MpvLibrary {}
unsafe impl Sync for MpvLibrary {}

#[cfg(windows)]
unsafe fn load_candidate_library(path: &std::path::Path) -> Result<Library, libloading::Error> {
    use libloading::os::windows::{
        LOAD_LIBRARY_SEARCH_DEFAULT_DIRS, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR, Library as WinLibrary,
    };
    if path.is_absolute()
        && path.parent().is_some_and(|p| !p.as_os_str().is_empty())
        && let Ok(lib) = unsafe {
            WinLibrary::load_with_flags(
                path,
                LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS,
            )
        }
    {
        return Ok(Library::from(lib));
    }
    unsafe { Library::new(path) }
}

#[cfg(not(windows))]
unsafe fn load_candidate_library(path: &std::path::Path) -> Result<Library, libloading::Error> {
    unsafe { Library::new(path) }
}

impl MpvLibrary {
    pub fn try_load() -> HuefinResult<Arc<Self>> {
        let mut candidates: Vec<PathBuf> = Vec::new();
        let names: &[&str] = if cfg!(windows) {
            &["libmpv-2.dll", "mpv-2.dll", "libmpv.dll"]
        } else {
            &["libmpv.so.2", "libmpv.so.1", "libmpv.so"]
        };
        if let Ok(exe) = std::env::current_exe()
            && let Some(dir) = exe.parent()
        {
            for name in names {
                candidates.push(dir.join("resources").join("mpv").join(name));
                candidates.push(dir.join(name));
                candidates.push(dir.join("lib").join(name));
                candidates.push(dir.join("resources").join(name));
            }
        }
        for name in names {
            candidates.push(PathBuf::from(name));
        }

        let mut loaded: Option<Library> = None;
        for cand in candidates {
            if let Ok(lib) = unsafe { load_candidate_library(&cand) } {
                loaded = Some(lib);
                break;
            }
        }

        let lib = loaded.ok_or_else(|| {
            HuefinError::Engine(
                "libmpv shared library was not found. Bundle libmpv-2.dll (Windows) or install libmpv2 (Linux)."
                    .into(),
            )
        })?;

        unsafe {
            let create = *lib
                .get::<FnCreate>(b"mpv_create\0")
                .map_err(|e| HuefinError::Engine(format!("Missing mpv_create: {e}")))?;
            let initialize = *lib
                .get::<FnInitialize>(b"mpv_initialize\0")
                .map_err(|e| HuefinError::Engine(format!("Missing mpv_initialize: {e}")))?;
            let terminate_destroy = *lib
                .get::<FnTerminateDestroy>(b"mpv_terminate_destroy\0")
                .map_err(|e| HuefinError::Engine(format!("Missing mpv_terminate_destroy: {e}")))?;
            let set_option_string = *lib
                .get::<FnSetOptionString>(b"mpv_set_option_string\0")
                .map_err(|e| HuefinError::Engine(format!("Missing mpv_set_option_string: {e}")))?;
            let set_property_string = *lib
                .get::<FnSetPropertyString>(b"mpv_set_property_string\0")
                .map_err(|e| {
                    HuefinError::Engine(format!("Missing mpv_set_property_string: {e}"))
                })?;
            let set_property = *lib
                .get::<FnSetProperty>(b"mpv_set_property\0")
                .map_err(|e| HuefinError::Engine(format!("Missing mpv_set_property: {e}")))?;
            let get_property = *lib
                .get::<FnGetProperty>(b"mpv_get_property\0")
                .map_err(|e| HuefinError::Engine(format!("Missing mpv_get_property: {e}")))?;
            let get_property_string = *lib
                .get::<FnGetPropertyString>(b"mpv_get_property_string\0")
                .map_err(|e| {
                    HuefinError::Engine(format!("Missing mpv_get_property_string: {e}"))
                })?;
            let free = *lib
                .get::<FnFree>(b"mpv_free\0")
                .map_err(|e| HuefinError::Engine(format!("Missing mpv_free: {e}")))?;
            let command = *lib
                .get::<FnCommand>(b"mpv_command\0")
                .map_err(|e| HuefinError::Engine(format!("Missing mpv_command: {e}")))?;
            let wait_event = *lib
                .get::<FnWaitEvent>(b"mpv_wait_event\0")
                .map_err(|e| HuefinError::Engine(format!("Missing mpv_wait_event: {e}")))?;
            let wakeup = *lib
                .get::<FnWakeup>(b"mpv_wakeup\0")
                .map_err(|e| HuefinError::Engine(format!("Missing mpv_wakeup: {e}")))?;

            let render = (|| {
                Some(RenderFns {
                    create: *lib
                        .get::<FnRenderCreate>(b"mpv_render_context_create\0")
                        .ok()?,
                    set_update_callback: *lib
                        .get::<FnRenderSetUpdateCallback>(
                            b"mpv_render_context_set_update_callback\0",
                        )
                        .ok()?,
                    render: *lib.get::<FnRender>(b"mpv_render_context_render\0").ok()?,
                    free: *lib.get::<FnRenderFree>(b"mpv_render_context_free\0").ok()?,
                })
            })();

            Ok(Arc::new(Self {
                _lib: lib,
                create,
                initialize,
                terminate_destroy,
                set_option_string,
                set_property_string,
                set_property,
                get_property,
                get_property_string,
                free,
                command,
                wait_event,
                wakeup,
                render,
            }))
        }
    }
}

pub struct MpvInstance {
    lib: Arc<MpvLibrary>,
    handle: *mut c_void,
    /// Removes the video from the app's window. Has to run before mpv itself is destroyed.
    render_teardown: Option<Box<dyn FnOnce() + Send>>,
}

unsafe impl Send for MpvInstance {}
unsafe impl Sync for MpvInstance {}

impl MpvInstance {
    pub fn create(lib: Arc<MpvLibrary>) -> HuefinResult<Self> {
        ensure_c_numeric_locale();
        let handle = unsafe { (lib.create)() };
        if handle.is_null() {
            return Err(HuefinError::Engine("mpv_create returned null".into()));
        }
        Ok(Self {
            lib,
            handle,
            render_teardown: None,
        })
    }

    /// What a window needs to draw this instance's video itself (see `MpvRenderTarget`).
    pub fn render_target(&self) -> MpvRenderTarget {
        MpvRenderTarget {
            lib: Arc::clone(&self.lib),
            handle: self.handle,
        }
    }

    pub fn set_render_teardown(&mut self, teardown: Box<dyn FnOnce() + Send>) {
        self.render_teardown = Some(teardown);
    }

    pub fn initialize(&self) -> HuefinResult<()> {
        let rc = unsafe { (self.lib.initialize)(self.handle) };
        if rc < 0 {
            return Err(HuefinError::Engine(format!("mpv_initialize failed ({rc})")));
        }
        Ok(())
    }

    pub fn set_option_string(&self, name: &str, value: &str) -> HuefinResult<()> {
        let n = CString::new(name).map_err(|e| HuefinError::Engine(e.to_string()))?;
        let v = CString::new(value).map_err(|e| HuefinError::Engine(e.to_string()))?;
        let rc = unsafe { (self.lib.set_option_string)(self.handle, n.as_ptr(), v.as_ptr()) };
        if rc < 0 {
            return Err(HuefinError::Engine(format!(
                "mpv option '{name}' failed ({rc})"
            )));
        }
        Ok(())
    }

    pub fn set_property_string(&self, name: &str, value: &str) {
        if let (Ok(n), Ok(v)) = (CString::new(name), CString::new(value)) {
            unsafe {
                (self.lib.set_property_string)(self.handle, n.as_ptr(), v.as_ptr());
            }
        }
    }

    pub fn set_flag(&self, name: &str, on: bool) {
        if let Ok(n) = CString::new(name) {
            let mut val: c_int = if on { 1 } else { 0 };
            unsafe {
                (self.lib.set_property)(
                    self.handle,
                    n.as_ptr(),
                    MPV_FORMAT_FLAG,
                    &mut val as *mut c_int as *mut c_void,
                );
            }
        }
    }

    pub fn set_int64(&self, name: &str, value: i64) {
        if let Ok(n) = CString::new(name) {
            let mut val = value;
            unsafe {
                (self.lib.set_property)(
                    self.handle,
                    n.as_ptr(),
                    MPV_FORMAT_INT64,
                    &mut val as *mut i64 as *mut c_void,
                );
            }
        }
    }

    pub fn set_double(&self, name: &str, value: f64) {
        if let Ok(n) = CString::new(name) {
            let mut val = value;
            unsafe {
                (self.lib.set_property)(
                    self.handle,
                    n.as_ptr(),
                    MPV_FORMAT_DOUBLE,
                    &mut val as *mut f64 as *mut c_void,
                );
            }
        }
    }

    pub fn get_flag(&self, name: &str) -> Option<bool> {
        let n = CString::new(name).ok()?;
        let mut val: c_int = 0;
        let rc = unsafe {
            (self.lib.get_property)(
                self.handle,
                n.as_ptr(),
                MPV_FORMAT_FLAG,
                &mut val as *mut c_int as *mut c_void,
            )
        };
        if rc >= 0 { Some(val != 0) } else { None }
    }

    pub fn get_int64(&self, name: &str) -> Option<i64> {
        let n = CString::new(name).ok()?;
        let mut val: i64 = 0;
        let rc = unsafe {
            (self.lib.get_property)(
                self.handle,
                n.as_ptr(),
                MPV_FORMAT_INT64,
                &mut val as *mut i64 as *mut c_void,
            )
        };
        if rc >= 0 { Some(val) } else { None }
    }

    pub fn get_double(&self, name: &str) -> Option<f64> {
        let n = CString::new(name).ok()?;
        let mut val: f64 = 0.0;
        let rc = unsafe {
            (self.lib.get_property)(
                self.handle,
                n.as_ptr(),
                MPV_FORMAT_DOUBLE,
                &mut val as *mut f64 as *mut c_void,
            )
        };
        if rc >= 0 { Some(val) } else { None }
    }

    pub fn get_string(&self, name: &str) -> Option<String> {
        let n = CString::new(name).ok()?;
        let ptr = unsafe { (self.lib.get_property_string)(self.handle, n.as_ptr()) };
        if ptr.is_null() {
            return None;
        }
        let s = unsafe { CStr::from_ptr(ptr).to_string_lossy().into_owned() };
        unsafe { (self.lib.free)(ptr as *mut c_void) };
        Some(s)
    }

    pub fn command(&self, args: &[&str]) -> HuefinResult<()> {
        let cstrs: Vec<CString> = args
            .iter()
            .map(|s| CString::new(*s).map_err(|e| HuefinError::Engine(e.to_string())))
            .collect::<HuefinResult<Vec<_>>>()?;
        let mut ptrs: Vec<*const c_char> = cstrs.iter().map(|c| c.as_ptr()).collect();
        ptrs.push(std::ptr::null());
        let rc = unsafe { (self.lib.command)(self.handle, ptrs.as_ptr()) };
        if rc < 0 {
            return Err(HuefinError::Engine(format!(
                "mpv command {:?} failed ({rc})",
                args.first()
            )));
        }
        Ok(())
    }

    pub fn wait_event(&self, timeout_secs: f64) -> MpvEvent {
        let raw = unsafe { (self.lib.wait_event)(self.handle, timeout_secs) };
        if raw.is_null() {
            return MpvEvent {
                event_id: MPV_EVENT_NONE,
                error: 0,
                reply_userdata: 0,
                end_reason: -1,
            };
        }
        unsafe {
            // mpv_event_end_file starts with `int reason`.
            let end_reason = if (*raw).event_id == MPV_EVENT_END_FILE && !(*raw).data.is_null() {
                *((*raw).data as *const c_int)
            } else {
                -1
            };
            MpvEvent {
                event_id: (*raw).event_id,
                error: (*raw).error,
                reply_userdata: (*raw).reply_userdata,
                end_reason,
            }
        }
    }

    pub fn wakeup(&self) {
        unsafe {
            (self.lib.wakeup)(self.handle);
        }
    }
}

impl Drop for MpvInstance {
    fn drop(&mut self) {
        if let Some(teardown) = self.render_teardown.take() {
            teardown();
        }
        if !self.handle.is_null() {
            unsafe {
                (self.lib.terminate_destroy)(self.handle);
            }
            self.handle = std::ptr::null_mut();
        }
    }
}

/// Handed to the app's window so it can create a renderer for a running mpv instance. The instance waits for the
/// window to answer, so it always outlives this.
pub struct MpvRenderTarget {
    lib: Arc<MpvLibrary>,
    handle: *mut c_void,
}

unsafe impl Send for MpvRenderTarget {}

impl MpvRenderTarget {
    /// Creates an OpenGL renderer.
    ///
    /// # Safety
    /// The OpenGL context that will be drawn into must be current on this thread, and must be current again
    /// whenever the returned value is used or dropped. Display pointers must be valid or null.
    pub unsafe fn create_opengl(
        self,
        get_proc_address: GlGetProcAddress,
        x11_display: *mut c_void,
        wl_display: *mut c_void,
    ) -> HuefinResult<MpvRenderContext> {
        let fns = self
            .lib
            .render
            .ok_or_else(|| HuefinError::Engine("this libmpv can't draw into a window".into()))?;
        let mut init = RawOpenGlInitParams {
            get_proc_address,
            get_proc_address_ctx: std::ptr::null_mut(),
            extra_exts: std::ptr::null(),
        };
        let mut params = vec![
            RawRenderParam {
                kind: RENDER_PARAM_API_TYPE,
                data: c"opengl".as_ptr() as *mut c_void,
            },
            RawRenderParam {
                kind: RENDER_PARAM_OPENGL_INIT_PARAMS,
                data: &mut init as *mut RawOpenGlInitParams as *mut c_void,
            },
        ];
        if !x11_display.is_null() {
            params.push(RawRenderParam {
                kind: RENDER_PARAM_X11_DISPLAY,
                data: x11_display,
            });
        }
        if !wl_display.is_null() {
            params.push(RawRenderParam {
                kind: RENDER_PARAM_WL_DISPLAY,
                data: wl_display,
            });
        }
        params.push(RawRenderParam {
            kind: 0,
            data: std::ptr::null_mut(),
        });
        let mut ctx: *mut c_void = std::ptr::null_mut();
        let rc = unsafe { (fns.create)(&mut ctx, self.handle, params.as_mut_ptr()) };
        if rc < 0 || ctx.is_null() {
            return Err(HuefinError::Engine(format!(
                "mpv_render_context_create failed ({rc})"
            )));
        }
        Ok(MpvRenderContext {
            _lib: self.lib,
            fns,
            ctx,
        })
    }
}

/// Draws one mpv instance's video with OpenGL. Not `Send`: it belongs to the thread that owns the OpenGL context.
pub struct MpvRenderContext {
    _lib: Arc<MpvLibrary>,
    fns: RenderFns,
    ctx: *mut c_void,
}

impl MpvRenderContext {
    /// `callback` runs on one of mpv's threads whenever there is a new frame; it must not call into mpv.
    pub fn set_update_callback(&self, callback: unsafe extern "C" fn(*mut c_void)) {
        unsafe { (self.fns.set_update_callback)(self.ctx, Some(callback), std::ptr::null_mut()) }
    }

    /// Draws the current frame into an OpenGL framebuffer. Returns false if mpv reported an error.
    pub fn render(&self, fbo: i32, width: i32, height: i32) -> bool {
        let mut target = RawOpenGlFbo {
            fbo,
            w: width,
            h: height,
            internal_format: 0,
        };
        let mut flip: c_int = 1;
        // The app's window is drawn on this thread too, so never wait here for a frame's exact time.
        let mut block: c_int = 0;
        let mut params = [
            RawRenderParam {
                kind: RENDER_PARAM_OPENGL_FBO,
                data: &mut target as *mut RawOpenGlFbo as *mut c_void,
            },
            RawRenderParam {
                kind: RENDER_PARAM_FLIP_Y,
                data: &mut flip as *mut c_int as *mut c_void,
            },
            RawRenderParam {
                kind: RENDER_PARAM_BLOCK_FOR_TARGET_TIME,
                data: &mut block as *mut c_int as *mut c_void,
            },
            RawRenderParam {
                kind: 0,
                data: std::ptr::null_mut(),
            },
        ];
        unsafe { (self.fns.render)(self.ctx, params.as_mut_ptr()) >= 0 }
    }
}

impl Drop for MpvRenderContext {
    fn drop(&mut self) {
        unsafe {
            (self.fns.set_update_callback)(self.ctx, None, std::ptr::null_mut());
            (self.fns.free)(self.ctx);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    #[cfg(target_os = "linux")]
    fn number_format_is_reset_for_mpv() {
        unsafe extern "C" {
            fn setlocale(category: c_int, locale: *const c_char) -> *mut c_char;
        }
        // Switch away from "C" like GTK does. C.UTF-8 always exists and is not "C" by name, which is what mpv checks.
        unsafe { setlocale(1, c"C.UTF-8".as_ptr()) };
        ensure_c_numeric_locale();
        let now = unsafe { CStr::from_ptr(setlocale(1, std::ptr::null())) };
        assert_eq!(now, c"C");
    }

    #[test]
    fn handles_missing_or_present_libmpv_without_panicking() {
        // Whether libmpv is installed on the host or absent in CI, try_load must not panic.
        let res = MpvLibrary::try_load();
        match res {
            Ok(lib) => {
                let inst = MpvInstance::create(lib).unwrap();
                inst.set_option_string("vo", "null").unwrap();
                inst.initialize().unwrap();
            }
            Err(e) => {
                assert!(e.to_string().contains("libmpv"));
            }
        }
    }
}
