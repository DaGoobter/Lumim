use huefin_core::jellyfin::client::{app_version, client_name};
use huefin_core::player::mpv_ffi::MpvLibrary;
use serde::Serialize;
use tauri::{AppHandle, Manager};

use crate::commands::err;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AppInfo {
    pub version: &'static str,
    pub client_name: &'static str,
    pub platform: &'static str,
    pub libmpv_available: bool,
}

#[tauri::command]
pub async fn app_info() -> AppInfo {
    AppInfo {
        version: app_version(),
        client_name: client_name(),
        platform: std::env::consts::OS,
        libmpv_available: MpvLibrary::try_load().is_ok(),
    }
}

#[tauri::command]
pub async fn window_set_fullscreen(app: AppHandle, fullscreen: bool) -> Result<(), String> {
    if let Some(win) = app.get_webview_window("main") {
        win.set_fullscreen(fullscreen).map_err(err)?;
    }
    Ok(())
}

#[tauri::command]
pub async fn window_is_fullscreen(app: AppHandle) -> Result<bool, String> {
    if let Some(win) = app.get_webview_window("main") {
        return win.is_fullscreen().map_err(err);
    }
    Ok(false)
}
