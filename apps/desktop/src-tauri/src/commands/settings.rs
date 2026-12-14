use std::sync::Arc;

use huefin_core::HuefinCore;
use huefin_core::jellyfin::server_defaults::{self, ServerDefaultValues};
use huefin_core::media::track_sync;
use huefin_core::state::app_state::SessionSnapshot;
use huefin_core::state::prefs::{UiAppearanceSettings, keys};
use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Manager, State};

use crate::commands::err;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FullSettingsSnapshot {
    pub appearance: UiAppearanceSettings,
    pub max_bitrate: i32,
    pub auto_quality: bool,
    pub prefer_local: bool,
    pub ask_who: bool,
    pub auto_skip_intro: bool,
    pub auto_skip_recap: bool,
    pub auto_skip_credits: bool,
    pub auto_skip_delay: i32,
    pub skip_back_secs: i32,
    pub skip_forward_secs: i32,
    pub night_mode: bool,
    pub passthrough: bool,
    pub problem_reports: bool,
    pub track_audio_lang: String,
    pub track_sub_lang: String,
    pub track_sub_mode: String,
    pub live_layout: String,
    pub library_mode: String,
    pub video_quality_preset: String,
    pub video_deband: bool,
    pub image_cache_bytes: u64,
}

#[tauri::command]
pub async fn get_all_settings(
    core: State<'_, Arc<HuefinCore>>,
) -> Result<FullSettingsSnapshot, String> {
    Ok(FullSettingsSnapshot {
        appearance: core.prefs.appearance(),
        max_bitrate: core.prefs.int(keys::MAX_BITRATE, 1_000_000_000),
        auto_quality: core.prefs.bool(keys::AUTO_QUALITY, true),
        prefer_local: core.prefs.bool(keys::PREFER_LOCAL, true),
        ask_who: core.prefs.bool(keys::ASK_WHO, false),
        auto_skip_intro: core.prefs.auto_skip_intro(),
        auto_skip_recap: core.prefs.auto_skip_recap(),
        auto_skip_credits: core.prefs.auto_skip_credits(),
        auto_skip_delay: core.prefs.auto_skip_delay(),
        skip_back_secs: core.prefs.skip_back_secs(),
        skip_forward_secs: core.prefs.skip_forward_secs(),
        night_mode: core.prefs.bool(keys::NIGHT_MODE, false),
        passthrough: core.prefs.bool(keys::PASSTHROUGH, false),
        problem_reports: core.prefs.string(keys::PROBLEM_REPORTS).as_deref() != Some("off"),
        track_audio_lang: core
            .prefs
            .string(keys::TRACK_AUDIO_LANG)
            .unwrap_or_default(),
        track_sub_lang: core
            .prefs
            .string(keys::TRACK_SUB_LANG)
            .unwrap_or_else(|| "eng".into()),
        track_sub_mode: core
            .prefs
            .string(keys::TRACK_SUB_MODE)
            .unwrap_or_else(|| "forced".into()),
        live_layout: core
            .prefs
            .string(keys::LIVE_LAYOUT)
            .unwrap_or_else(|| "guide".into()),
        library_mode: core
            .prefs
            .string(keys::LIBRARY_MODE)
            .unwrap_or_else(|| "libraries".into()),
        video_quality_preset: core
            .prefs
            .string(keys::VIDEO_QUALITY_PRESET)
            .unwrap_or_else(|| "high".into()),
        video_deband: core.prefs.bool(keys::VIDEO_DEBAND, false),
        image_cache_bytes: core.image_cache.total_bytes().await,
    })
}

#[tauri::command]
pub async fn set_appearance(
    core: State<'_, Arc<HuefinCore>>,
    appearance: UiAppearanceSettings,
) -> Result<UiAppearanceSettings, String> {
    core.prefs.set_appearance(&appearance).map_err(err)?;
    Ok(core.prefs.appearance())
}

#[tauri::command]
pub async fn set_stream_prefs(
    core: State<'_, Arc<HuefinCore>>,
    max_bitrate: Option<i32>,
    auto_quality: Option<bool>,
    prefer_local: Option<bool>,
    ask_who: Option<bool>,
) -> Result<SessionSnapshot, String> {
    if let Some(br) = max_bitrate {
        core.app_state.set_max_bitrate(br).await.map_err(err)?;
    }
    if let Some(aq) = auto_quality {
        core.app_state.set_auto_quality(aq).await.map_err(err)?;
    }
    if let Some(pl) = prefer_local {
        core.app_state.set_prefer_local(pl).await.map_err(err)?;
    }
    if let Some(aw) = ask_who {
        core.app_state.set_ask_who(aw).await.map_err(err)?;
    }
    Ok(core.app_state.snapshot().await)
}

#[allow(clippy::too_many_arguments)]
#[tauri::command]
pub async fn set_playback_prefs(
    core: State<'_, Arc<HuefinCore>>,
    auto_skip_intro: Option<bool>,
    auto_skip_recap: Option<bool>,
    auto_skip_credits: Option<bool>,
    auto_skip_delay: Option<i32>,
    skip_back_secs: Option<i32>,
    skip_forward_secs: Option<i32>,
    problem_reports: Option<bool>,
    live_layout: Option<String>,
    library_mode: Option<String>,
    video_quality_preset: Option<String>,
    video_deband: Option<bool>,
) -> Result<(), String> {
    if let Some(v) = auto_skip_intro {
        core.prefs.set_bool(keys::AUTO_INTRO, v).map_err(err)?;
    }
    if let Some(v) = auto_skip_recap {
        core.prefs.set_bool(keys::AUTO_RECAP, v).map_err(err)?;
    }
    if let Some(v) = auto_skip_credits {
        core.prefs.set_bool(keys::AUTO_CREDITS, v).map_err(err)?;
    }
    if let Some(v) = auto_skip_delay {
        core.prefs.set_int(keys::DELAY, v).map_err(err)?;
    }
    if let Some(v) = skip_back_secs {
        core.prefs.set_int(keys::BACK, v).map_err(err)?;
    }
    if let Some(v) = skip_forward_secs {
        core.prefs.set_int(keys::FORWARD, v).map_err(err)?;
    }
    if let Some(v) = problem_reports {
        core.prefs
            .set_string(keys::PROBLEM_REPORTS, Some(if v { "on" } else { "off" }))
            .map_err(err)?;
    }
    if let Some(v) = live_layout {
        core.prefs
            .set_string(keys::LIVE_LAYOUT, Some(&v))
            .map_err(err)?;
    }
    if let Some(v) = library_mode {
        core.prefs
            .set_string(keys::LIBRARY_MODE, Some(&v))
            .map_err(err)?;
    }
    let mut quality_changed = false;
    if let Some(v) = video_quality_preset {
        let norm = if v == "standard" { "standard" } else { "high" };
        core.prefs
            .set_string(keys::VIDEO_QUALITY_PRESET, Some(norm))
            .map_err(err)?;
        quality_changed = true;
    }
    if let Some(v) = video_deband {
        core.prefs.set_bool(keys::VIDEO_DEBAND, v).map_err(err)?;
        quality_changed = true;
    }
    if quality_changed {
        core.video.apply_video_quality_settings().await;
    }
    Ok(())
}

#[tauri::command]
pub async fn set_track_prefs(
    core: State<'_, Arc<HuefinCore>>,
    audio_lang: String,
    sub_lang: String,
    sub_mode: String,
    sync_to_server: Option<bool>,
) -> Result<(), String> {
    core.prefs
        .set_string(keys::TRACK_AUDIO_LANG, Some(&audio_lang))
        .map_err(err)?;
    core.prefs
        .set_string(keys::TRACK_SUB_LANG, Some(&sub_lang))
        .map_err(err)?;
    core.prefs
        .set_string(keys::TRACK_SUB_MODE, Some(&sub_mode))
        .map_err(err)?;
    if sync_to_server.unwrap_or(true)
        && let Some(c) = core.app_state.client().await
    {
        track_sync::push(&c, &core.prefs).await;
    }
    Ok(())
}

#[tauri::command]
pub async fn pull_track_prefs(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    track_sync::pull(&c, &core.prefs).await;
    Ok(())
}

#[tauri::command]
pub async fn read_server_defaults(
    core: State<'_, Arc<HuefinCore>>,
) -> Result<ServerDefaultValues, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    let uid = c.user_id.as_deref().ok_or("Missing user ID")?;
    let (vals, _) = server_defaults::read(&c, uid).await;
    Ok(vals)
}

#[tauri::command]
pub async fn write_server_defaults(
    core: State<'_, Arc<HuefinCore>>,
    values: ServerDefaultValues,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    let uid = c.user_id.as_deref().ok_or("Missing user ID")?;
    server_defaults::write(&c, uid, &values).await.map_err(err)
}

#[tauri::command]
pub async fn clear_image_cache(core: State<'_, Arc<HuefinCore>>) -> Result<u64, String> {
    core.image_cache.clear().await.map_err(err)?;
    core.trickplay.clear().await;
    Ok(0)
}

#[tauri::command]
pub async fn get_licenses_components(app: AppHandle) -> Result<String, String> {
    if let Ok(res_dir) = app.path().resource_dir() {
        for p in [
            res_dir
                .join("resources")
                .join("licenses")
                .join("components.json"),
            res_dir.join("licenses").join("components.json"),
        ] {
            if let Ok(text) = std::fs::read_to_string(&p) {
                return Ok(text);
            }
        }
    }
    let dev_p = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("resources")
        .join("licenses")
        .join("components.json");
    std::fs::read_to_string(&dev_p).map_err(err)
}
