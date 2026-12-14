use std::sync::atomic::{AtomicBool, Ordering};

use huefin_core::player::video_controller::AwakeGuard;
use windows::Win32::System::Power::{
    ES_CONTINUOUS, ES_DISPLAY_REQUIRED, ES_SYSTEM_REQUIRED, SetThreadExecutionState,
};

#[derive(Default)]
pub struct WindowsAwakeGuard {
    active: AtomicBool,
}

impl AwakeGuard for WindowsAwakeGuard {
    fn set_keep_awake(&self, keep_awake: bool) {
        let prev = self.active.swap(keep_awake, Ordering::SeqCst);
        if prev == keep_awake {
            return;
        }
        unsafe {
            if keep_awake {
                let _ = SetThreadExecutionState(
                    ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED,
                );
            } else {
                let _ = SetThreadExecutionState(ES_CONTINUOUS);
            }
        }
    }
}
