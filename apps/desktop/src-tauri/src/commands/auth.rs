use std::sync::Arc;

use huefin_core::HuefinCore;
use huefin_core::jellyfin::discovery::{DiscoveredServer, scan_lan};
use huefin_core::jellyfin::models::{PublicSystemInfo, QuickConnectState, StoredSession};
use huefin_core::state::app_state::SessionSnapshot;
use huefin_core::state::profile_lock::ProfileLock;
use tauri::State;

use crate::commands::err;

#[tauri::command]
pub async fn discover_servers(wait_ms: Option<u64>) -> Result<Vec<DiscoveredServer>, String> {
    Ok(scan_lan(wait_ms.unwrap_or(1400)).await)
}

#[tauri::command]
pub async fn probe_server(
    core: State<'_, Arc<HuefinCore>>,
    raw_url: String,
) -> Result<(String, PublicSystemInfo), String> {
    core.app_state.probe_server(&raw_url).await.map_err(err)
}

#[tauri::command]
pub async fn login(
    core: State<'_, Arc<HuefinCore>>,
    server_url: String,
    username: String,
    password: String,
) -> Result<StoredSession, String> {
    let sess = core
        .app_state
        .login(&server_url, &username, &password)
        .await
        .map_err(err)?;
    core.on_session_changed().await;
    let _ = core.app_state.refresh_route().await;
    let c_core = Arc::clone(&core);
    tokio::spawn(async move {
        let _ = c_core.app_state.check_speed(false).await;
    });
    Ok(sess)
}

#[tauri::command]
pub async fn quick_connect_enabled(
    core: State<'_, Arc<HuefinCore>>,
    server_url: String,
) -> Result<bool, String> {
    Ok(core.app_state.quick_connect_enabled(&server_url).await)
}

#[tauri::command]
pub async fn quick_connect_start(
    core: State<'_, Arc<HuefinCore>>,
    server_url: String,
) -> Result<QuickConnectState, String> {
    core.app_state
        .quick_connect_start(&server_url)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn quick_connect_poll(
    core: State<'_, Arc<HuefinCore>>,
    server_url: String,
    secret: String,
) -> Result<Option<StoredSession>, String> {
    let res = core
        .app_state
        .quick_connect_poll(&server_url, &secret)
        .await
        .map_err(err)?;
    if res.is_some() {
        core.on_session_changed().await;
    }
    Ok(res)
}

#[tauri::command]
pub async fn quick_connect_authorize(
    core: State<'_, Arc<HuefinCore>>,
    code: String,
) -> Result<(), String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client
        .quick_connect_authorize(code.trim())
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn switch_account(
    core: State<'_, Arc<HuefinCore>>,
    key: String,
) -> Result<StoredSession, String> {
    let sess = core.app_state.switch_to(&key).await.map_err(err)?;
    core.on_session_changed().await;
    let _ = core.app_state.refresh_route().await;
    Ok(sess)
}

#[tauri::command]
pub async fn remove_account(core: State<'_, Arc<HuefinCore>>, key: String) -> Result<(), String> {
    core.app_state.remove_account(&key).await.map_err(err)?;
    core.on_session_changed().await;
    Ok(())
}

#[tauri::command]
pub async fn logout(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.video.stop().await;
    core.audio.stop().await;
    core.app_state.logout().await.map_err(err)?;
    core.on_session_changed().await;
    Ok(())
}

#[tauri::command]
pub async fn session_snapshot(core: State<'_, Arc<HuefinCore>>) -> Result<SessionSnapshot, String> {
    Ok(core.app_state.snapshot().await)
}

#[tauri::command]
pub async fn set_manual_local_url(
    core: State<'_, Arc<HuefinCore>>,
    local_url: Option<String>,
) -> Result<SessionSnapshot, String> {
    core.app_state
        .set_manual_local_url(local_url.as_deref())
        .await
        .map_err(err)?;
    core.on_session_changed().await;
    Ok(core.app_state.snapshot().await)
}

#[tauri::command]
pub async fn refresh_route(core: State<'_, Arc<HuefinCore>>) -> Result<SessionSnapshot, String> {
    let _ = core.app_state.refresh_route().await;
    Ok(core.app_state.snapshot().await)
}

#[tauri::command]
pub async fn check_speed(
    core: State<'_, Arc<HuefinCore>>,
    force: Option<bool>,
) -> Result<Option<i32>, String> {
    Ok(core.app_state.check_speed(force.unwrap_or(true)).await)
}

#[tauri::command]
pub async fn profile_has_pin(
    core: State<'_, Arc<HuefinCore>>,
    key: String,
) -> Result<bool, String> {
    Ok(ProfileLock::has_pin(&core.prefs, &key))
}

#[tauri::command]
pub async fn set_profile_pin(
    core: State<'_, Arc<HuefinCore>>,
    key: String,
    pin: String,
) -> Result<(), String> {
    ProfileLock::set_pin(&core.prefs, &pin, &key).map_err(err)
}

#[tauri::command]
pub async fn verify_profile_pin(
    core: State<'_, Arc<HuefinCore>>,
    key: String,
    pin: String,
) -> Result<bool, String> {
    Ok(ProfileLock::check_pin(&core.prefs, &pin, &key))
}

#[tauri::command]
pub async fn remove_profile_pin(
    core: State<'_, Arc<HuefinCore>>,
    key: String,
) -> Result<(), String> {
    ProfileLock::remove_pin(&core.prefs, &key).map_err(err)
}
