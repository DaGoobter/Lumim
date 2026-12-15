use std::sync::{Arc, OnceLock};
use std::time::Duration;

use regex::{Captures, Regex};
use reqwest::Client;
use serde::{Deserialize, Serialize};
use serde_json::json;

use crate::error::{HuefinError, HuefinResult};
use crate::jellyfin::client::JellyfinClient;
use crate::player::mpv_ffi::{MPV_EVENT_END_FILE, MPV_EVENT_SHUTDOWN, MpvInstance, MpvLibrary};
use crate::state::prefs::PrefsStore;

pub const KEY_PROVIDER: &str = "dj.voice.provider";
pub const KEY_ENDPOINT: &str = "dj.voice.endpoint";
pub const KEY_API_KEY: &str = "dj.voice.apiKey";
pub const KEY_VOICE: &str = "dj.voice.voice";

pub trait SpeechBackend: Send + Sync {
    fn speak_blocking(&self, text: &str) -> HuefinResult<()>;
}

pub struct NoopSpeechBackend;

impl SpeechBackend for NoopSpeechBackend {
    fn speak_blocking(&self, _text: &str) -> HuefinResult<()> {
        Ok(())
    }
}

pub trait VolumeDuckTarget: Send + Sync {
    fn set_duck_volume(&self, volume: i32);
    fn current_user_volume(&self) -> i32;
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DjVoiceSettings {
    pub provider: String,
    pub endpoint: String,
    pub api_key: String,
    pub voice: String,
}

impl Default for DjVoiceSettings {
    fn default() -> Self {
        Self {
            provider: "server".into(),
            endpoint: String::new(),
            api_key: String::new(),
            voice: String::new(),
        }
    }
}

impl DjVoiceSettings {
    pub fn load(prefs: &PrefsStore) -> Self {
        Self {
            provider: prefs
                .string(KEY_PROVIDER)
                .filter(|p| !p.trim().is_empty())
                .unwrap_or_else(|| "server".into()),
            endpoint: prefs.string(KEY_ENDPOINT).unwrap_or_default(),
            api_key: prefs.string(KEY_API_KEY).unwrap_or_default(),
            voice: prefs.string(KEY_VOICE).unwrap_or_default(),
        }
    }

    pub fn save(&self, prefs: &PrefsStore) -> HuefinResult<()> {
        prefs.set_string(KEY_PROVIDER, Some(self.provider.trim()))?;
        prefs.set_string(KEY_ENDPOINT, Some(self.endpoint.trim()))?;
        prefs.set_string(KEY_API_KEY, Some(self.api_key.trim()))?;
        prefs.set_string(KEY_VOICE, Some(self.voice.trim()))?;
        Ok(())
    }
}

fn pause_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"\[pause:([0-9.]+)s\]").unwrap())
}

pub fn format_for_elevenlabs(script: &str) -> String {
    pause_regex()
        .replace_all(script, |caps: &Captures<'_>| {
            let secs = &caps[1];
            format!("<break time=\"{secs}s\" />")
        })
        .into_owned()
}

pub fn format_for_prose(script: &str) -> String {
    pause_regex()
        .replace_all(script, |caps: &Captures<'_>| {
            let secs: f64 = caps[1].parse().unwrap_or(0.2);
            if secs >= 0.35 { " ... " } else { " " }
        })
        .into_owned()
}

pub fn strip_pause_tags(script: &str) -> String {
    pause_regex()
        .replace_all(script, " ")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

pub struct DjVoiceService {
    http: Client,
    system_speech: Arc<dyn SpeechBackend>,
}

impl DjVoiceService {
    pub fn new(system_speech: Arc<dyn SpeechBackend>) -> Self {
        Self {
            http: Client::builder()
                .connect_timeout(Duration::from_secs(10))
                .timeout(Duration::from_secs(30))
                .build()
                .unwrap_or_else(|_| Client::new()),
            system_speech,
        }
    }

    /// Speaks a DJ line while the music dips. `server`: the Jellyfin server, for the Huefin DJ plugin's voice
    /// (the default, same as the iPhone and Apple TV apps); the computer's own voice is the fallback.
    pub async fn speak_with_ducking(
        &self,
        prefs: &PrefsStore,
        script: &str,
        duck_target: Option<Arc<dyn VolumeDuckTarget>>,
        server: Option<&JellyfinClient>,
    ) {
        let settings = DjVoiceSettings::load(prefs);
        let original_vol = duck_target
            .as_ref()
            .map(|t| t.current_user_volume().clamp(25, 100))
            .unwrap_or(100);
        let ducked = ((original_vol as f64) * 0.18).round() as i32;
        if let Some(t) = &duck_target {
            t.set_duck_volume(ducked.max(10));
        }

        let res = match settings.provider.as_str() {
            "server" => match server {
                Some(c) => self.synthesize_server(c, &settings, script).await,
                None => Err(HuefinError::Message("No server".into())),
            },
            "kokoro" if !settings.endpoint.trim().is_empty() => {
                self.synthesize_kokoro(&settings, script).await
            }
            "openai" if !settings.api_key.trim().is_empty() => {
                self.synthesize_openai(&settings, script).await
            }
            "elevenlabs" if !settings.api_key.trim().is_empty() => {
                self.synthesize_elevenlabs(&settings, script).await
            }
            _ => Err(HuefinError::Message("Use system speech".into())),
        };

        match res {
            Ok(mp3_bytes) if !mp3_bytes.is_empty() => {
                if play_tts_bytes_blocking(mp3_bytes).await.is_err() {
                    let clean = strip_pause_tags(script);
                    let speech = Arc::clone(&self.system_speech);
                    let _ =
                        tokio::task::spawn_blocking(move || speech.speak_blocking(&clean)).await;
                }
            }
            _ => {
                let clean = strip_pause_tags(script);
                let speech = Arc::clone(&self.system_speech);
                let _ = tokio::task::spawn_blocking(move || speech.speak_blocking(&clean)).await;
            }
        }

        if let Some(t) = &duck_target {
            let target_vol = t.current_user_volume();
            for i in 1..=10 {
                let step = ducked + ((target_vol - ducked) * i) / 10;
                t.set_duck_volume(step);
                tokio::time::sleep(Duration::from_millis(60)).await;
            }
        }
    }

    /// The Huefin DJ plugin on the Jellyfin server (Kokoro running on the server), the same voice the other apps use.
    async fn synthesize_server(
        &self,
        client: &JellyfinClient,
        settings: &DjVoiceSettings,
        script: &str,
    ) -> HuefinResult<Vec<u8>> {
        let url = client.url("HuefinDJ/v1/audio/speech", &[])?;
        let mut body = json!({ "input": format_for_prose(script), "response_format": "mp3" });
        if !settings.voice.trim().is_empty() {
            body["voice"] = json!(settings.voice.trim());
        }
        let res = self
            .http
            .post(&url)
            .header("Authorization", client.auth_header())
            .json(&body)
            .send()
            .await
            .map_err(|e| HuefinError::Message(e.to_string()))?;
        if !res.status().is_success() {
            return Err(HuefinError::Message(format!(
                "Huefin DJ plugin answered {}",
                res.status()
            )));
        }
        Ok(res
            .bytes()
            .await
            .map_err(|e| HuefinError::Message(e.to_string()))?
            .to_vec())
    }

    async fn synthesize_kokoro(
        &self,
        settings: &DjVoiceSettings,
        script: &str,
    ) -> HuefinResult<Vec<u8>> {
        let endpoint = format!(
            "{}/v1/audio/speech",
            settings.endpoint.trim().trim_end_matches('/')
        );
        let voice = if settings.voice.is_empty() {
            "af_heart"
        } else {
            &settings.voice
        };
        let mut req = self.http.post(&endpoint).json(&json!({
            "model": "kokoro",
            "input": format_for_prose(script),
            "voice": voice,
            "response_format": "mp3",
        }));
        if !settings.api_key.trim().is_empty() {
            req = req.bearer_auth(settings.api_key.trim());
        }
        let resp = req.send().await?;
        if !resp.status().is_success() {
            return Err(HuefinError::from_status(resp.status().as_u16()));
        }
        Ok(resp.bytes().await?.to_vec())
    }

    async fn synthesize_openai(
        &self,
        settings: &DjVoiceSettings,
        script: &str,
    ) -> HuefinResult<Vec<u8>> {
        let voice = if settings.voice.is_empty() {
            "alloy"
        } else {
            &settings.voice
        };
        let resp = self
            .http
            .post("https://api.openai.com/v1/audio/speech")
            .bearer_auth(settings.api_key.trim())
            .json(&json!({
                "model": "gpt-4o-mini-tts",
                "input": format_for_prose(script),
                "voice": voice,
                "response_format": "mp3",
            }))
            .send()
            .await?;
        if !resp.status().is_success() {
            return Err(HuefinError::from_status(resp.status().as_u16()));
        }
        Ok(resp.bytes().await?.to_vec())
    }

    async fn synthesize_elevenlabs(
        &self,
        settings: &DjVoiceSettings,
        script: &str,
    ) -> HuefinResult<Vec<u8>> {
        let voice = if settings.voice.is_empty() {
            "21m00Tcm4TlvDq8ikWAM"
        } else {
            &settings.voice
        };
        let url = format!(
            "https://api.elevenlabs.io/v1/text-to-speech/{voice}?output_format=mp3_44100_128"
        );
        let resp = self
            .http
            .post(&url)
            .header("xi-api-key", settings.api_key.trim())
            .json(&json!({
                "text": format_for_elevenlabs(script),
                "model_id": "eleven_flash_v2_5",
            }))
            .send()
            .await?;
        if !resp.status().is_success() {
            return Err(HuefinError::from_status(resp.status().as_u16()));
        }
        Ok(resp.bytes().await?.to_vec())
    }
}

async fn play_tts_bytes_blocking(bytes: Vec<u8>) -> HuefinResult<()> {
    tokio::task::spawn_blocking(move || {
        let lib = MpvLibrary::try_load()?;
        let dir = std::env::temp_dir();
        let file_path = dir.join(format!("huefin-dj-{}.mp3", uuid::Uuid::new_v4()));
        std::fs::write(&file_path, &bytes)?;

        let mpv = MpvInstance::create(lib)?;
        let _ = mpv.set_option_string("vo", "null");
        let _ = mpv.set_option_string("vid", "no");
        let _ = mpv.set_option_string("audio-display", "no");
        mpv.initialize()?;
        let path_str = file_path.to_string_lossy().to_string();
        mpv.command(&["loadfile", &path_str, "replace"])?;

        loop {
            let ev = mpv.wait_event(0.2);
            if ev.event_id == MPV_EVENT_END_FILE || ev.event_id == MPV_EVENT_SHUTDOWN {
                break;
            }
        }
        let _ = std::fs::remove_file(&file_path);
        Ok(())
    })
    .await
    .map_err(|e| HuefinError::Engine(e.to_string()))?
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn converts_pause_tags_per_tts_provider() {
        let script = "Hey there. [pause:0.2s] It's your Huefin DJ. [pause:0.4s] Let's roll.";
        assert_eq!(
            format_for_elevenlabs(script),
            "Hey there. <break time=\"0.2s\" /> It's your Huefin DJ. <break time=\"0.4s\" /> Let's roll."
        );
        assert_eq!(
            format_for_prose(script),
            "Hey there.   It's your Huefin DJ.  ...  Let's roll."
        );
        assert_eq!(
            strip_pause_tags(script),
            "Hey there. It's your Huefin DJ. Let's roll."
        );
    }
}
