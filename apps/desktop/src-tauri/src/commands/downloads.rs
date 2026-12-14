use std::sync::Arc;

use huefin_core::HuefinCore;
use huefin_core::downloads::manager::SmartRule;
use huefin_core::events::DownloadRecord;
use huefin_core::jellyfin::models::BaseItem;
use tauri::State;

#[tauri::command]
pub async fn list_downloads(
    core: State<'_, Arc<HuefinCore>>,
) -> Result<Vec<DownloadRecord>, String> {
    Ok(core.downloads.list_records().await)
}

#[tauri::command]
pub async fn start_download(
    core: State<'_, Arc<HuefinCore>>,
    item: BaseItem,
) -> Result<(), String> {
    core.downloads.start(item).await;
    Ok(())
}

#[tauri::command]
pub async fn retry_download(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
) -> Result<(), String> {
    core.downloads.retry(&item_id).await;
    Ok(())
}

#[tauri::command]
pub async fn pause_download(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
) -> Result<(), String> {
    core.downloads.pause(&item_id).await;
    Ok(())
}

#[tauri::command]
pub async fn resume_download(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
) -> Result<(), String> {
    core.downloads.resume(&item_id).await;
    Ok(())
}

#[tauri::command]
pub async fn remove_download(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
) -> Result<(), String> {
    core.downloads.remove(&item_id).await;
    Ok(())
}

#[tauri::command]
pub async fn list_smart_rules(core: State<'_, Arc<HuefinCore>>) -> Result<Vec<SmartRule>, String> {
    Ok(core.downloads.list_rules().await)
}

#[tauri::command]
pub async fn set_smart_rule(
    core: State<'_, Arc<HuefinCore>>,
    series_id: String,
    name: String,
    count: usize,
) -> Result<(), String> {
    core.downloads.set_smart_rule(series_id, name, count).await;
    Ok(())
}

#[tauri::command]
pub async fn sync_offline_progress(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.downloads.sync_offline_progress().await;
    Ok(())
}
