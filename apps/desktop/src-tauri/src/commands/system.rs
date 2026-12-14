use std::sync::Arc;

use huefin_core::HuefinCore;
use huefin_core::jellyfin::client::{app_version, client_name};
use huefin_core::player::mpv_ffi::MpvLibrary;
use serde::Serialize;
use tauri::{AppHandle, Manager, PhysicalSize, Size, State};

use crate::commands::err;
use crate::platform;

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

#[tauri::command]
pub async fn window_minimize(app: AppHandle) -> Result<(), String> {
    if let Some(win) = app.get_webview_window("main") {
        win.minimize().map_err(err)?;
    }
    Ok(())
}

#[tauri::command]
pub async fn window_toggle_maximize(app: AppHandle) -> Result<bool, String> {
    if let Some(win) = app.get_webview_window("main") {
        let was_max = win.is_maximized().map_err(err)?;
        if was_max {
            win.unmaximize().map_err(err)?;
        } else {
            win.maximize().map_err(err)?;
        }
        return Ok(!was_max);
    }
    Ok(false)
}

#[tauri::command]
pub async fn window_is_maximized(app: AppHandle) -> Result<bool, String> {
    if let Some(win) = app.get_webview_window("main") {
        return win.is_maximized().map_err(err);
    }
    Ok(false)
}

#[tauri::command]
pub async fn window_close(app: AppHandle) -> Result<(), String> {
    if let Some(win) = app.get_webview_window("main") {
        win.close().map_err(err)?;
    }
    Ok(())
}

/// Where the window is on screen (physical pixels), for moving it by hand while a video plays.
#[tauri::command]
pub async fn window_outer_position(app: AppHandle) -> Result<(i32, i32), String> {
    let win = app.get_webview_window("main").ok_or("no window")?;
    let p = win.outer_position().map_err(err)?;
    Ok((p.x, p.y))
}

/// Puts the window at (x, y) on screen (physical pixels).
#[tauri::command]
pub async fn window_set_position(app: AppHandle, x: i32, y: i32) -> Result<(), String> {
    if let Some(win) = app.get_webview_window("main") {
        win.set_position(tauri::PhysicalPosition::new(x, y))
            .map_err(err)?;
    }
    Ok(())
}

#[tauri::command]
pub async fn window_start_dragging(app: AppHandle) -> Result<(), String> {
    if let Some(win) = app.get_webview_window("main") {
        win.start_dragging().map_err(err)?;
    }
    Ok(())
}

#[tauri::command]
pub async fn window_set_aspect_lock(
    app: AppHandle,
    core: State<'_, Arc<HuefinCore>>,
    locked: bool,
) -> Result<bool, String> {
    if !locked {
        platform::set_window_aspect_lock(None);
        return Ok(false);
    }
    let ar = core
        .video
        .current_video_aspect()
        .await
        .unwrap_or(16.0 / 9.0);
    platform::set_window_aspect_lock(Some(ar));

    if let Some(win) = app.get_webview_window("main") {
        let is_fs = win.is_fullscreen().unwrap_or(false);
        let is_max = win.is_maximized().unwrap_or(false);
        if !is_fs
            && !is_max
            && let Ok(size) = win.inner_size()
        {
            let max_h = win
                .current_monitor()
                .ok()
                .flatten()
                .map(|m| (m.size().height as f64 * 0.92).round())
                .unwrap_or(2160.0);
            let mut target_w = (size.width.max(800)) as f64;
            let mut target_h = (target_w / ar).round();
            if target_h > max_h {
                target_h = max_h.max(450.0);
                target_w = (target_h * ar).round().max(800.0);
            } else if target_h < 450.0 {
                target_h = 450.0;
                target_w = (target_h * ar).round().max(800.0);
            }
            let _ = win.set_size(Size::Physical(PhysicalSize::new(
                target_w.round() as u32,
                target_h.round() as u32,
            )));
        }
    }
    Ok(true)
}
