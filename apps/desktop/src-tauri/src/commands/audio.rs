use std::sync::Arc;

use huefin_core::HuefinCore;
use huefin_core::events::AudioSnapshot;
use huefin_core::jellyfin::models::BaseItem;
use huefin_core::player::dj_voice::DjVoiceSettings;
use huefin_core::player::stations::{StationInfo, built_in_stations};
use tauri::State;

use crate::commands::err;

#[tauri::command]
pub async fn audio_stations() -> Result<Vec<StationInfo>, String> {
    Ok(built_in_stations())
}

#[tauri::command]
pub async fn audio_play_tracks(
    core: State<'_, Arc<HuefinCore>>,
    items: Vec<BaseItem>,
    start_index: Option<usize>,
) -> Result<AudioSnapshot, String> {
    core.video.stop().await;
    let client = core.app_state.require_client().await.map_err(err)?;
    core.audio
        .play_tracks(client, items, start_index.unwrap_or(0))
        .await
        .map_err(err)?;
    Ok(core.audio.snapshot().await)
}

#[tauri::command]
pub async fn audio_play_station(
    core: State<'_, Arc<HuefinCore>>,
    station_id: String,
    library_id: Option<String>,
) -> Result<AudioSnapshot, String> {
    core.video.stop().await;
    let client = core.app_state.require_client().await.map_err(err)?;
    core.audio
        .play_station(client, &station_id, library_id)
        .await
        .map_err(err)?;
    Ok(core.audio.snapshot().await)
}

#[tauri::command]
pub async fn audio_play_radio(
    core: State<'_, Arc<HuefinCore>>,
    name: String,
    seed_id: String,
) -> Result<AudioSnapshot, String> {
    core.video.stop().await;
    let client = core.app_state.require_client().await.map_err(err)?;
    core.audio
        .play_radio(client, name, seed_id)
        .await
        .map_err(err)?;
    Ok(core.audio.snapshot().await)
}

#[tauri::command]
pub async fn audio_snapshot(core: State<'_, Arc<HuefinCore>>) -> Result<AudioSnapshot, String> {
    Ok(core.audio.snapshot().await)
}

#[tauri::command]
pub async fn audio_next(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.audio.next().await.map_err(err)
}

#[tauri::command]
pub async fn audio_previous(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.audio.previous().await.map_err(err)
}

#[tauri::command]
pub async fn audio_toggle_pause(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.audio.toggle_pause().await;
    Ok(())
}

#[tauri::command]
pub async fn audio_seek(core: State<'_, Arc<HuefinCore>>, secs: f64) -> Result<(), String> {
    core.audio.seek(secs).await;
    Ok(())
}

#[tauri::command]
pub async fn audio_set_volume(core: State<'_, Arc<HuefinCore>>, volume: i32) -> Result<(), String> {
    core.audio.set_volume(volume).await;
    Ok(())
}

#[tauri::command]
pub async fn audio_set_shuffle(core: State<'_, Arc<HuefinCore>>, on: bool) -> Result<(), String> {
    core.audio.set_shuffle(on).await;
    Ok(())
}

#[tauri::command]
pub async fn audio_cycle_repeat(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.audio.cycle_repeat().await;
    Ok(())
}

#[tauri::command]
pub async fn audio_stop(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.audio.stop().await;
    Ok(())
}

#[tauri::command]
pub async fn get_dj_voice_settings(
    core: State<'_, Arc<HuefinCore>>,
) -> Result<DjVoiceSettings, String> {
    Ok(DjVoiceSettings::load(&core.prefs))
}

#[tauri::command]
pub async fn save_dj_voice_settings(
    core: State<'_, Arc<HuefinCore>>,
    settings: DjVoiceSettings,
) -> Result<(), String> {
    settings.save(&core.prefs).map_err(err)
}

#[tauri::command]
pub async fn test_dj_voice(
    core: State<'_, Arc<HuefinCore>>,
    sample: Option<String>,
) -> Result<(), String> {
    let text = sample
        .unwrap_or_else(|| "Hey there. [pause:0.3s] It's your Huefin DJ checking levels.".into());
    let core_c = Arc::clone(&core);
    tokio::spawn(async move {
        let server = core_c.app_state.client().await;
        core_c
            .dj_voice
            .speak_with_ducking(&core_c.prefs, &text, None, server.as_ref())
            .await;
    });
    Ok(())
}

#[tauri::command]
pub async fn audio_play_index(
    core: State<'_, Arc<HuefinCore>>,
    index: usize,
) -> Result<(), String> {
    core.audio.play_index(index).await.map_err(err)
}

#[tauri::command]
pub async fn audio_remove_at(core: State<'_, Arc<HuefinCore>>, index: usize) -> Result<(), String> {
    core.audio.remove_at(index).await;
    Ok(())
}

#[tauri::command]
pub async fn audio_move_item(
    core: State<'_, Arc<HuefinCore>>,
    from: usize,
    to: usize,
) -> Result<(), String> {
    core.audio.move_item(from, to).await;
    Ok(())
}

/// "Play next" (next = true) or "Add to queue": starts playing if nothing is.
#[tauri::command]
pub async fn audio_enqueue(
    core: State<'_, Arc<HuefinCore>>,
    items: Vec<BaseItem>,
    next: bool,
) -> Result<AudioSnapshot, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    if !core.audio.snapshot().await.active {
        core.video.stop().await;
    }
    core.audio.enqueue(client, items, next).await.map_err(err)?;
    Ok(core.audio.snapshot().await)
}

#[tauri::command]
pub async fn audio_clear_upcoming(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.audio.clear_upcoming().await;
    Ok(())
}

/// Music quality, room for saved songs, and whether favorites save automatically at home.
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MusicSettings {
    pub quality: String,
    pub cache_mb: i32,
    pub smart_cache: bool,
    /// Room used right now (read only).
    #[serde(default)]
    pub used_bytes: u64,
}

fn music_settings_now(core: &HuefinCore) -> MusicSettings {
    use huefin_core::player::music_stream::{PREF_CACHE_MB, PREF_QUALITY, PREF_SMART};
    MusicSettings {
        quality: core
            .prefs
            .string(PREF_QUALITY)
            .unwrap_or_else(|| "auto".into()),
        cache_mb: core.prefs.int(PREF_CACHE_MB, 2048),
        smart_cache: core.prefs.bool(PREF_SMART, true),
        used_bytes: core.audio.music_cache().used_bytes(),
    }
}

#[tauri::command]
pub async fn music_settings(core: State<'_, Arc<HuefinCore>>) -> Result<MusicSettings, String> {
    Ok(music_settings_now(&core))
}

#[tauri::command]
pub async fn music_set_settings(
    core: State<'_, Arc<HuefinCore>>,
    settings: MusicSettings,
) -> Result<MusicSettings, String> {
    use huefin_core::player::music_stream::{
        MusicQuality, PREF_CACHE_MB, PREF_QUALITY, PREF_SMART,
    };
    let quality = MusicQuality::from_key(&settings.quality)
        .map(|q| q.key())
        .unwrap_or("auto");
    core.prefs
        .set_string(PREF_QUALITY, Some(quality))
        .map_err(err)?;
    core.prefs
        .set_int(PREF_CACHE_MB, settings.cache_mb.clamp(100, 102_400))
        .map_err(err)?;
    core.prefs
        .set_bool(PREF_SMART, settings.smart_cache)
        .map_err(err)?;
    core.audio.music_cache().trim(settings.cache_mb);
    Ok(music_settings_now(&core))
}

#[tauri::command]
pub async fn music_clear_cache(core: State<'_, Arc<HuefinCore>>) -> Result<MusicSettings, String> {
    core.audio.music_cache().clear();
    Ok(music_settings_now(&core))
}
