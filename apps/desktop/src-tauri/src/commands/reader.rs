use std::path::PathBuf;
use std::sync::Arc;

use huefin_core::HuefinCore;
use huefin_core::jellyfin::models::BaseItem;
use huefin_core::reader::{cbz, epub};
use huefin_core::state::prefs::keys;
use serde::Serialize;
use tauri::State;

use crate::commands::err;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct OpenedBook {
    pub item_id: String,
    pub format: String,
    pub title: String,
    pub pages: Vec<String>,
    pub spine: Vec<epub::EpubSpineItem>,
    pub pdf_bytes_base64: Option<String>,
    pub initial_page: i32,
    pub initial_fraction: f32,
}

fn detect_format(item: &BaseItem) -> String {
    let path_lower = item.path.as_deref().unwrap_or("").to_ascii_lowercase();
    let container = item
        .media_sources
        .as_ref()
        .and_then(|s| s.first()?.container.as_deref())
        .unwrap_or("")
        .to_ascii_lowercase();
    for s in [&path_lower, &container] {
        if s.ends_with(".cbz") || s.contains("cbz") {
            return "cbz".into();
        }
        if s.ends_with(".pdf") || s.contains("pdf") {
            return "pdf".into();
        }
    }
    "epub".into()
}

#[tauri::command]
pub async fn reader_open_book(
    core: State<'_, Arc<HuefinCore>>,
    item: BaseItem,
) -> Result<OpenedBook, String> {
    let fmt = detect_format(&item);
    let safe_id: String = item
        .id
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() { c } else { '_' })
        .collect();
    let cache_file = core.paths.book_cache_dir.join(format!("{safe_id}.{fmt}"));

    let file_path = if let Some(done) = core.downloads.completed_path(&item.id).await {
        PathBuf::from(done)
    } else if cache_file.exists() {
        cache_file.clone()
    } else {
        let c = core.app_state.require_client().await.map_err(err)?;
        let url = c.original_download_url(&item.id).map_err(err)?;
        let resp = c
            .http
            .get(&url)
            .header("Authorization", c.auth_header())
            .send()
            .await
            .map_err(err)?;
        if !resp.status().is_success() {
            return Err(format!("Failed to download book (HTTP {})", resp.status()));
        }
        let bytes = resp.bytes().await.map_err(err)?;
        tokio::fs::create_dir_all(&core.paths.book_cache_dir)
            .await
            .map_err(err)?;
        tokio::fs::write(&cache_file, &bytes).await.map_err(err)?;
        cache_file
    };

    let (initial_page, initial_fraction) =
        core.db.get_reading_position(&item.id).unwrap_or((0, 0.0));

    let title = item.display_title().to_string();
    match fmt.as_str() {
        "cbz" => {
            let pages = cbz::list_pages(&file_path).map_err(err)?;
            Ok(OpenedBook {
                item_id: item.id,
                format: "cbz".into(),
                title,
                pages,
                spine: Vec::new(),
                pdf_bytes_base64: None,
                initial_page,
                initial_fraction,
            })
        }
        "pdf" => {
            use base64::Engine;
            let bytes = tokio::fs::read(&file_path).await.map_err(err)?;
            let b64 = base64::engine::general_purpose::STANDARD.encode(&bytes);
            Ok(OpenedBook {
                item_id: item.id,
                format: "pdf".into(),
                title,
                pages: Vec::new(),
                spine: Vec::new(),
                pdf_bytes_base64: Some(b64),
                initial_page,
                initial_fraction,
            })
        }
        _ => {
            let book =
                epub::open_epub(&file_path, &core.paths.book_cache_dir, &item.id).map_err(err)?;
            Ok(OpenedBook {
                item_id: item.id,
                format: "epub".into(),
                title: book.title,
                pages: Vec::new(),
                spine: book.spine,
                pdf_bytes_base64: None,
                initial_page,
                initial_fraction,
            })
        }
    }
}

#[tauri::command]
pub async fn reader_get_position(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
) -> Result<(i32, f32), String> {
    core.db.get_reading_position(&item_id).map_err(err)
}

#[tauri::command]
pub async fn reader_save_position(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
    page_index: i32,
    fraction: f32,
) -> Result<(), String> {
    core.db
        .set_reading_position(&item_id, page_index, fraction)
        .map_err(err)
}

#[tauri::command]
pub async fn reader_font_scale(core: State<'_, Arc<HuefinCore>>) -> Result<f32, String> {
    Ok(core
        .prefs
        .float(keys::READER_FONT_SCALE, 1.0)
        .clamp(0.75, 2.0))
}

#[tauri::command]
pub async fn reader_set_font_scale(
    core: State<'_, Arc<HuefinCore>>,
    scale: f32,
) -> Result<(), String> {
    core.prefs
        .set_float(keys::READER_FONT_SCALE, scale.clamp(0.75, 2.0))
        .map_err(err)
}
