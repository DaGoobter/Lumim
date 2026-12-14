use std::sync::Arc;

use huefin_core::HuefinCore;
use huefin_core::seerr::client::{SeerrRequestItem, SeerrResult, SeerrSessionState};
use serde_json::Value;
use tauri::State;

use crate::commands::err;

#[tauri::command]
pub async fn seerr_snapshot(core: State<'_, Arc<HuefinCore>>) -> Result<SeerrSessionState, String> {
    Ok(core.seerr.snapshot().await)
}

#[tauri::command]
pub async fn seerr_discover(core: State<'_, Arc<HuefinCore>>) -> Result<Option<String>, String> {
    let Some(c) = core.app_state.client().await else {
        return Ok(None);
    };
    Ok(core.seerr.discover(&c.base_url).await)
}

#[tauri::command]
pub async fn seerr_restore(core: State<'_, Arc<HuefinCore>>) -> Result<SeerrSessionState, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    core.seerr.restore_from_jellyfin(&c).await.map_err(err)
}

#[tauri::command]
pub async fn seerr_sign_in(
    core: State<'_, Arc<HuefinCore>>,
    seerr_address: String,
    username: String,
    password: String,
) -> Result<SeerrSessionState, String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    core.seerr
        .sign_in_with_jellyfin(&c, &seerr_address, &username, &password)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn seerr_sign_out(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    let c = core.app_state.require_client().await.map_err(err)?;
    core.seerr.sign_out(&c).await.map_err(err)
}

#[tauri::command]
pub async fn seerr_search(
    core: State<'_, Arc<HuefinCore>>,
    query: String,
) -> Result<Vec<SeerrResult>, String> {
    core.seerr.search(&query).await.map_err(err)
}

#[tauri::command]
pub async fn seerr_trending(core: State<'_, Arc<HuefinCore>>) -> Result<Vec<SeerrResult>, String> {
    core.seerr.trending().await.map_err(err)
}

#[tauri::command]
pub async fn seerr_request(
    core: State<'_, Arc<HuefinCore>>,
    media_type: String,
    media_id: i64,
) -> Result<Value, String> {
    core.seerr
        .request_media(&media_type, media_id)
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn seerr_requests(
    core: State<'_, Arc<HuefinCore>>,
) -> Result<Vec<SeerrRequestItem>, String> {
    core.seerr.requests().await.map_err(err)
}

#[tauri::command]
pub async fn seerr_details(
    core: State<'_, Arc<HuefinCore>>,
    media_type: String,
    tmdb_id: i64,
) -> Result<SeerrResult, String> {
    core.seerr.details(&media_type, tmdb_id).await.map_err(err)
}

#[tauri::command]
pub async fn seerr_approve(
    core: State<'_, Arc<HuefinCore>>,
    request_id: i64,
) -> Result<Value, String> {
    core.seerr.approve(request_id).await.map_err(err)
}

#[tauri::command]
pub async fn seerr_decline(
    core: State<'_, Arc<HuefinCore>>,
    request_id: i64,
) -> Result<Value, String> {
    core.seerr.decline(request_id).await.map_err(err)
}
