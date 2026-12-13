use huefin_core::error::{HuefinError, HuefinResult};
use huefin_core::player::dj_voice::SpeechBackend;
use huefin_core::player::mpv_ffi::{
    MPV_EVENT_END_FILE, MPV_EVENT_SHUTDOWN, MpvInstance, MpvLibrary,
};
use windows::Media::SpeechSynthesis::SpeechSynthesizer;
use windows::Storage::Streams::{DataReader, InputStreamOptions};
use windows::core::HSTRING;

pub struct WindowsSpeechBackend;

impl SpeechBackend for WindowsSpeechBackend {
    fn speak_blocking(&self, text: &str) -> HuefinResult<()> {
        let synth = SpeechSynthesizer::new()
            .map_err(|e| HuefinError::Engine(format!("WinRT SpeechSynthesizer init: {e}")))?;
        let async_op = synth
            .SynthesizeTextToStreamAsync(&HSTRING::from(text))
            .map_err(|e| HuefinError::Engine(format!("WinRT SynthesizeTextToStreamAsync: {e}")))?;
        let stream = async_op
            .get()
            .map_err(|e| HuefinError::Engine(format!("WinRT speech stream: {e}")))?;

        let size = stream.Size().unwrap_or(0) as u32;
        if size == 0 {
            return Ok(());
        }
        let input = stream
            .GetInputStreamAt(0)
            .map_err(|e| HuefinError::Engine(format!("WinRT GetInputStreamAt: {e}")))?;
        let reader = DataReader::CreateDataReader(&input)
            .map_err(|e| HuefinError::Engine(format!("WinRT CreateDataReader: {e}")))?;
        let _ = reader.SetInputStreamOptions(InputStreamOptions::ReadAhead);
        reader
            .LoadAsync(size)
            .map_err(|e| HuefinError::Engine(format!("WinRT LoadAsync: {e}")))?
            .get()
            .map_err(|e| HuefinError::Engine(format!("WinRT read wait: {e}")))?;

        let mut buf = vec![0u8; size as usize];
        reader
            .ReadBytes(&mut buf)
            .map_err(|e| HuefinError::Engine(format!("WinRT ReadBytes: {e}")))?;

        let temp_wav =
            std::env::temp_dir().join(format!("huefin-tts-{}.wav", uuid::Uuid::new_v4()));
        std::fs::write(&temp_wav, &buf)?;

        if let Ok(lib) = MpvLibrary::try_load() {
            if let Ok(mpv) = MpvInstance::create(lib) {
                let _ = mpv.set_option_string("vo", "null");
                let _ = mpv.set_option_string("vid", "no");
                let _ = mpv.initialize();
                let path = temp_wav.to_string_lossy().to_string();
                let _ = mpv.command(&["loadfile", &path, "replace"]);
                loop {
                    let ev = mpv.wait_event(0.2);
                    if ev.event_id == MPV_EVENT_END_FILE || ev.event_id == MPV_EVENT_SHUTDOWN {
                        break;
                    }
                }
            }
        }
        let _ = std::fs::remove_file(temp_wav);
        Ok(())
    }
}
