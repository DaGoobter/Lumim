use std::sync::atomic::{AtomicBool, Ordering};

use huefin_core::player::video_controller::AwakeGuard;

#[derive(Default)]
pub struct LinuxAwakeGuard {
    active: AtomicBool,
}

impl AwakeGuard for LinuxAwakeGuard {
    fn set_keep_awake(&self, keep_awake: bool) {
        self.active.store(keep_awake, Ordering::Relaxed);
    }
}
