use std::sync::Arc;

use huefin_core::HuefinCore;
use huefin_core::admin::{
    api::{self, PlaybackReportingSummary},
    metadata_editor,
};
use serde_json::Value;
use tauri::State;

use crate::commands::err;

#[tauri::command]
pub async fn admin_is_admin(core: State<'_, Arc<HuefinCore>>) -> Result<bool, String> {
    let Some(c) = core.app_state.client().await else {
        return Ok(false);
    };
    Ok(api::is_admin(&c).await)
}

#[tauri::command]
pub async fn admin_sessions(
    core: State<'_, Arc<HuefinCore>>,
    controllable_only: Option<bool>,
) -> Result<Vec<Value>, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::sessions(&c, controllable_only.unwrap_or(false))
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn admin_remote_playstate(
    core: State<'_, Arc<HuefinCore>>,
    session_id: String,
    command: String,
    seek_ticks: Option<i64>,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::remote_playstate(&c, &session_id, &command, seek_ticks)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn admin_send_message(
    core: State<'_, Arc<HuefinCore>>,
    session_id: String,
    header: String,
    text: String,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::send_session_message(&c, &session_id, &header, &text)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn admin_server_info(core: State<'_, Arc<HuefinCore>>) -> Result<Value, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::system_info(&c).await.map_err(err)
}

#[tauri::command]
pub async fn admin_storage_info(core: State<'_, Arc<HuefinCore>>) -> Result<Value, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::storage_info(&c).await.map_err(err)
}

#[tauri::command]
pub async fn admin_item_counts(core: State<'_, Arc<HuefinCore>>) -> Result<Value, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::item_counts(&c).await.map_err(err)
}

#[tauri::command]
pub async fn admin_libraries(core: State<'_, Arc<HuefinCore>>) -> Result<Vec<Value>, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::libraries(&c).await.map_err(err)
}

#[tauri::command]
pub async fn admin_scan_libraries(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::scan_all_libraries(&c).await.map_err(err)
}

#[tauri::command]
pub async fn admin_refresh_item(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
    replace_all_metadata: Option<bool>,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::refresh_item(&c, &item_id, replace_all_metadata.unwrap_or(false))
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn admin_users(core: State<'_, Arc<HuefinCore>>) -> Result<Vec<Value>, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::users(&c).await.map_err(err)
}

#[tauri::command]
pub async fn admin_update_user_policy(
    core: State<'_, Arc<HuefinCore>>,
    user_id: String,
    policy: Value,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::update_user_policy(&c, &user_id, policy)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn admin_scheduled_tasks(core: State<'_, Arc<HuefinCore>>) -> Result<Vec<Value>, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::scheduled_tasks(&c).await.map_err(err)
}

#[tauri::command]
pub async fn admin_run_task(
    core: State<'_, Arc<HuefinCore>>,
    task_id: String,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::run_task(&c, &task_id).await.map_err(err)
}

#[tauri::command]
pub async fn admin_stop_task(
    core: State<'_, Arc<HuefinCore>>,
    task_id: String,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::stop_task(&c, &task_id).await.map_err(err)
}

#[tauri::command]
pub async fn admin_activity_log(
    core: State<'_, Arc<HuefinCore>>,
    limit: Option<i32>,
) -> Result<Value, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::activity_log(&c, limit.unwrap_or(50))
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn admin_server_logs(core: State<'_, Arc<HuefinCore>>) -> Result<Vec<Value>, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::server_logs(&c).await.map_err(err)
}

#[tauri::command]
pub async fn admin_server_log_text(
    core: State<'_, Arc<HuefinCore>>,
    name: String,
) -> Result<String, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::server_log_text(&c, &name).await.map_err(err)
}

#[tauri::command]
pub async fn admin_devices(core: State<'_, Arc<HuefinCore>>) -> Result<Value, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::devices(&c).await.map_err(err)
}

#[tauri::command]
pub async fn admin_delete_device(
    core: State<'_, Arc<HuefinCore>>,
    id: String,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::delete_device(&c, &id).await.map_err(err)
}

#[tauri::command]
pub async fn admin_plugins(core: State<'_, Arc<HuefinCore>>) -> Result<Vec<Value>, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::plugins(&c).await.map_err(err)
}

#[tauri::command]
pub async fn admin_restart_server(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::restart_server(&c).await.map_err(err)
}

#[tauri::command]
pub async fn admin_shutdown_server(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::shutdown_server(&c).await.map_err(err)
}

#[tauri::command]
pub async fn admin_playback_reporting(
    core: State<'_, Arc<HuefinCore>>,
) -> Result<PlaybackReportingSummary, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    Ok(api::playback_reporting_summary(&c).await)
}

#[tauri::command]
pub async fn admin_quick_connect(
    core: State<'_, Arc<HuefinCore>>,
    code: String,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::quick_connect_authorize(&c, code.trim())
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn admin_create_user(
    core: State<'_, Arc<HuefinCore>>,
    name: String,
    password: String,
) -> Result<Value, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::create_user(&c, name.trim(), &password)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn admin_delete_user(
    core: State<'_, Arc<HuefinCore>>,
    user_id: String,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::delete_user(&c, &user_id).await.map_err(err)
}

#[tauri::command]
pub async fn admin_set_user_password(
    core: State<'_, Arc<HuefinCore>>,
    user_id: String,
    password: String,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::set_user_password(&c, &user_id, &password)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn admin_parental_ratings(
    core: State<'_, Arc<HuefinCore>>,
) -> Result<Vec<Value>, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::parental_ratings(&c).await.map_err(err)
}

#[tauri::command]
pub async fn admin_set_plugin_enabled(
    core: State<'_, Arc<HuefinCore>>,
    plugin_id: String,
    version: String,
    enabled: bool,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::set_plugin_enabled(&c, &plugin_id, &version, enabled)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn admin_feedback(core: State<'_, Arc<HuefinCore>>) -> Result<Vec<Value>, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::feedback(&c).await.map_err(err)
}

#[tauri::command]
pub async fn admin_feedback_done(
    core: State<'_, Arc<HuefinCore>>,
    id: String,
    done: bool,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::feedback_done(&c, &id, done).await.map_err(err)
}

#[tauri::command]
pub async fn admin_activity_page(
    core: State<'_, Arc<HuefinCore>>,
    start: i32,
    limit: i32,
) -> Result<Value, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::activity_page(&c, start, limit).await.map_err(err)
}

#[tauri::command]
pub async fn admin_server_configuration(core: State<'_, Arc<HuefinCore>>) -> Result<Value, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    api::server_configuration(&c).await.map_err(err)
}

/// Opens a web address in the computer's own browser (the full Jellyfin dashboard). Only http(s) addresses.
#[tauri::command]
pub async fn open_in_browser(url: String) -> Result<(), String> {
    if !(url.starts_with("http://") || url.starts_with("https://")) {
        return Err("Only web addresses can be opened.".into());
    }
    #[cfg(windows)]
    let r = {
        use std::os::windows::process::CommandExt;
        // CREATE_NO_WINDOW: no console flashes up.
        std::process::Command::new("rundll32")
            .args(["url.dll,FileProtocolHandler", &url])
            .creation_flags(0x0800_0000)
            .spawn()
    };
    #[cfg(not(windows))]
    let r = std::process::Command::new("xdg-open").arg(&url).spawn();
    r.map(|_| ()).map_err(|e| e.to_string())
}

#[tauri::command]
pub async fn meta_identifiable_types() -> Vec<&'static str> {
    metadata_editor::identifiable_types().to_vec()
}

#[tauri::command]
pub async fn meta_raw_item(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
) -> Result<Value, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    metadata_editor::get_raw_item(&c, &item_id)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn meta_editor_info(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
) -> Result<Value, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    metadata_editor::metadata_editor_info(&c, &item_id)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn meta_save_diff(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
    old_form: Value,
    new_form: Value,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    metadata_editor::save_metadata_diff(&c, &item_id, &old_form, &new_form)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn meta_remote_search(
    core: State<'_, Arc<HuefinCore>>,
    item_type: String,
    query: Value,
) -> Result<Vec<Value>, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    metadata_editor::remote_search(&c, &item_type, query)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn meta_apply_remote_search(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
    search_result: Value,
    replace_all_images: bool,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    metadata_editor::apply_remote_search(&c, &item_id, search_result, replace_all_images)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn meta_list_images(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
) -> Result<Vec<Value>, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    metadata_editor::list_images(&c, &item_id)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn meta_remote_images(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
    image_type: Option<String>,
) -> Result<Value, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    metadata_editor::remote_images(&c, &item_id, image_type.as_deref())
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn meta_download_remote_image(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
    image_type: String,
    image_url: String,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    metadata_editor::download_remote_image(&c, &item_id, &image_type, &image_url)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn meta_delete_image(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
    image_type: String,
    index: i32,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    metadata_editor::delete_image(&c, &item_id, &image_type, index)
        .await
        .map_err(err)
}
