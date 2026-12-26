use std::sync::Arc;

use huefin_core::HuefinCore;
use huefin_core::events::PlayerSnapshot;
use huefin_core::jellyfin::models::{BaseItem, RemoteSubtitleInfo};
use huefin_core::media::subtitle_style::SubtitleStyleSettings;
use tauri::{AppHandle, Manager, State};

use crate::commands::err;
use crate::platform;

#[tauri::command]
pub async fn play_video(
    app: AppHandle,
    core: State<'_, Arc<HuefinCore>>,
    item: BaseItem,
    start_ticks: Option<i64>,
    media_source_id: Option<String>,
) -> Result<PlayerSnapshot, String> {
    core.audio.stop().await;
    let fallback = core.prefs.appearance().use_child_hwnd_fallback;
    if let Some(win) = app.get_webview_window("main") {
        let surf = platform::configure_video_surface(&win, fallback);
        core.video.set_surface(surf).await;
    }

    let client = core.app_state.client().await;
    let bitrate = core.app_state.playback_bitrate().await;
    core.video
        .play_item(client, item, start_ticks, bitrate, media_source_id)
        .await
        .map_err(err)?;
    Ok(core.video.snapshot().await)
}

#[tauri::command]
pub async fn apply_player_surface(
    app: AppHandle,
    core: State<'_, Arc<HuefinCore>>,
    use_child_hwnd_fallback: bool,
) -> Result<(), String> {
    let mut appearance = core.prefs.appearance();
    appearance.use_child_hwnd_fallback = use_child_hwnd_fallback;
    core.prefs.set_appearance(&appearance).map_err(err)?;
    if let Some(win) = app.get_webview_window("main") {
        let surf = platform::configure_video_surface(&win, use_child_hwnd_fallback);
        core.video.set_surface(surf).await;
    }
    Ok(())
}

#[tauri::command]
pub async fn player_snapshot(core: State<'_, Arc<HuefinCore>>) -> Result<PlayerSnapshot, String> {
    Ok(core.video.snapshot().await)
}

#[tauri::command]
pub async fn player_toggle_pause(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.video.toggle_pause().await;
    Ok(())
}

#[tauri::command]
pub async fn player_set_paused(
    core: State<'_, Arc<HuefinCore>>,
    paused: bool,
) -> Result<(), String> {
    core.video.set_paused(paused).await;
    Ok(())
}

#[tauri::command]
pub async fn player_seek(core: State<'_, Arc<HuefinCore>>, secs: f64) -> Result<(), String> {
    core.video.seek(secs).await;
    Ok(())
}

#[tauri::command]
pub async fn player_skip_relative(
    core: State<'_, Arc<HuefinCore>>,
    delta_secs: f64,
) -> Result<(), String> {
    core.video.skip_relative(delta_secs).await;
    Ok(())
}

#[tauri::command]
pub async fn player_set_rate(core: State<'_, Arc<HuefinCore>>, rate: f64) -> Result<(), String> {
    core.video.set_rate(rate).await;
    Ok(())
}

#[tauri::command]
pub async fn player_set_volume(
    core: State<'_, Arc<HuefinCore>>,
    volume: i32,
) -> Result<(), String> {
    core.video.set_volume(volume).await;
    Ok(())
}

#[tauri::command]
pub async fn player_toggle_mute(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.video.toggle_mute().await;
    Ok(())
}

#[tauri::command]
pub async fn player_set_audio_track(
    core: State<'_, Arc<HuefinCore>>,
    id: i32,
) -> Result<(), String> {
    core.video.set_audio_track(id).await;
    Ok(())
}

#[tauri::command]
pub async fn player_set_subtitle_track(
    core: State<'_, Arc<HuefinCore>>,
    id: Option<i32>,
) -> Result<(), String> {
    core.video.set_subtitle_track(id).await;
    Ok(())
}

#[tauri::command]
pub async fn player_set_audio_delay(
    core: State<'_, Arc<HuefinCore>>,
    ms: i32,
) -> Result<(), String> {
    core.video.set_audio_delay_ms(ms).await;
    Ok(())
}

#[tauri::command]
pub async fn player_set_sub_delay(core: State<'_, Arc<HuefinCore>>, ms: i32) -> Result<(), String> {
    core.video.set_sub_delay_ms(ms).await;
    Ok(())
}

#[tauri::command]
pub async fn player_set_aspect(
    core: State<'_, Arc<HuefinCore>>,
    mode: String,
) -> Result<(), String> {
    core.video.set_aspect_mode(&mode).await;
    Ok(())
}

#[tauri::command]
pub async fn player_set_zoom(core: State<'_, Arc<HuefinCore>>, zoom: f64) -> Result<(), String> {
    core.video.set_video_zoom(zoom).await;
    Ok(())
}

#[tauri::command]
pub async fn player_toggle_deinterlace(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.video.toggle_deinterlace().await;
    Ok(())
}

#[tauri::command]
pub async fn player_toggle_night_mode(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.video.toggle_night_mode().await;
    Ok(())
}

#[tauri::command]
pub async fn player_toggle_passthrough(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.video.toggle_passthrough().await;
    Ok(())
}

#[tauri::command]
pub async fn player_set_sleep_timer(
    core: State<'_, Arc<HuefinCore>>,
    mins: Option<u32>,
) -> Result<(), String> {
    core.video.set_sleep_timer_mins(mins).await;
    Ok(())
}

/// Someone moved the mouse, clicked or pressed a key in the player: resets "Are you still watching?".
#[tauri::command]
pub async fn player_user_activity(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.video.note_user_input().await;
    Ok(())
}

#[tauri::command]
pub async fn player_dismiss_still_watching(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.video.dismiss_still_watching().await;
    Ok(())
}

#[tauri::command]
pub async fn player_skip_segment(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.video.skip_active_segment().await;
    Ok(())
}

/// The player's Quality menu: `bitrate` None = "Maximum (original file)". Restarts the video where it is;
/// Settings stay as they are.
#[tauri::command]
pub async fn player_set_quality(
    core: State<'_, Arc<HuefinCore>>,
    bitrate: Option<i32>,
) -> Result<(), String> {
    let settings_bitrate = core.app_state.playback_bitrate().await;
    core.video
        .set_quality(bitrate, settings_bitrate)
        .await
        .map_err(err)
}

/// "Send a playback report": what's been noted about this playback, to the person's own server now.
#[tauri::command]
pub async fn player_send_report(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.video.send_playback_report().await.map_err(err)
}

#[tauri::command]
pub async fn player_play_previous_episode(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.video.play_previous_episode().await.map_err(err)
}

#[tauri::command]
pub async fn player_play_next_episode(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.video.play_next_episode().await.map_err(err)
}

#[tauri::command]
pub async fn player_stop(app: AppHandle, core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.video.stop().await;
    platform::set_window_aspect_lock(None);
    platform::clear_media_controls();
    if let Some(win) = app.get_webview_window("main") {
        platform::hide_video_surface(&win);
    }
    Ok(())
}

#[tauri::command]
pub async fn search_remote_subtitles(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
    language: String,
) -> Result<Vec<RemoteSubtitleInfo>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client
        .search_subtitles(&item_id, &language)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn download_remote_subtitle(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
    subtitle_id: String,
) -> Result<(), String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client
        .download_subtitle(&item_id, &subtitle_id)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn get_subtitle_style(
    core: State<'_, Arc<HuefinCore>>,
) -> Result<SubtitleStyleSettings, String> {
    Ok(SubtitleStyleSettings::load(&core.prefs))
}

#[tauri::command]
pub async fn save_subtitle_style(
    core: State<'_, Arc<HuefinCore>>,
    style: SubtitleStyleSettings,
) -> Result<(), String> {
    style.save(&core.prefs);
    core.video.apply_subtitle_style().await;
    Ok(())
}
