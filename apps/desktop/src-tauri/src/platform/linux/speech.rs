use std::process::Command;

use huefin_core::error::HuefinResult;
use huefin_core::player::dj_voice::SpeechBackend;

pub struct LinuxSpeechBackend;

impl SpeechBackend for LinuxSpeechBackend {
    fn speak_blocking(&self, text: &str) -> HuefinResult<()> {
        let status = Command::new("spd-say").arg("--wait").arg(text).status();
        if status.is_err() {
            let _ = Command::new("espeak-ng").arg(text).status();
        }
        Ok(())
    }
}
