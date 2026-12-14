use std::sync::Arc;

use huefin_core::HuefinCore;
use huefin_core::socket::syncplay::SyncPlayStatus;
use serde_json::Value;
use tauri::State;

use crate::commands::err;

#[tauri::command]
pub async fn syncplay_status(core: State<'_, Arc<HuefinCore>>) -> Result<SyncPlayStatus, String> {
    Ok(core.syncplay.status().await)
}

#[tauri::command]
pub async fn syncplay_list_groups(core: State<'_, Arc<HuefinCore>>) -> Result<Vec<Value>, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    core.syncplay.list_groups(&c).await.map_err(err)
}

#[tauri::command]
pub async fn syncplay_create_group(
    core: State<'_, Arc<HuefinCore>>,
    group_name: String,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    core.syncplay
        .create_group(&c, &group_name)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn syncplay_set_queue(
    core: State<'_, Arc<HuefinCore>>,
    item_ids: Vec<String>,
    playing_item_position: i32,
    start_position_ticks: i64,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    core.syncplay
        .set_new_queue(&c, item_ids, playing_item_position, start_position_ticks)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn syncplay_join(
    core: State<'_, Arc<HuefinCore>>,
    group_id: String,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    core.syncplay.join_group(&c, &group_id).await.map_err(err)
}

#[tauri::command]
pub async fn syncplay_leave(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    core.syncplay.leave_group(&c).await.map_err(err)
}

#[tauri::command]
pub async fn syncplay_pause(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    core.syncplay.pause(&c).await.map_err(err)
}

#[tauri::command]
pub async fn syncplay_unpause(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    core.syncplay.unpause(&c).await.map_err(err)
}

#[tauri::command]
pub async fn syncplay_seek(
    core: State<'_, Arc<HuefinCore>>,
    position_ticks: i64,
) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    core.syncplay.seek(&c, position_ticks).await.map_err(err)
}

#[tauri::command]
pub async fn syncplay_sync_clock(core: State<'_, Arc<HuefinCore>>) -> Result<i64, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    Ok(core.syncplay.sync_clock(&c).await)
}
