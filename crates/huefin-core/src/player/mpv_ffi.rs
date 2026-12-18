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
            }))
        }
    }
}

pub struct MpvInstance {
    lib: Arc<MpvLibrary>,
    handle: *mut c_void,
}

unsafe impl Send for MpvInstance {}
unsafe impl Sync for MpvInstance {}

impl MpvInstance {
    pub fn create(lib: Arc<MpvLibrary>) -> HuefinResult<Self> {
        let handle = unsafe { (lib.create)() };
        if handle.is_null() {
            return Err(HuefinError::Engine("mpv_create returned null".into()));
        }
        Ok(Self { lib, handle })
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
        if !self.handle.is_null() {
            unsafe {
                (self.lib.terminate_destroy)(self.handle);
            }
            self.handle = std::ptr::null_mut();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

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
