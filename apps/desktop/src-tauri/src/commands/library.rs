use std::collections::BTreeMap;
use std::sync::Arc;

use huefin_core::HuefinCore;
use huefin_core::analytics::rewind::{RewindSummary, fetch_rewind};
use huefin_core::analytics::studio_brands::{StudioBrand, load_studio_catalog};
use huefin_core::jellyfin::models::{BaseItem, ItemsResult, ProgramInfo};
use serde::Serialize;
use tauri::State;

use crate::commands::err;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LibraryShelf {
    pub library: BaseItem,
    pub items: Vec<BaseItem>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HomeSectionsPayload {
    pub views: Vec<BaseItem>,
    pub resume: Vec<BaseItem>,
    pub next_up: Vec<BaseItem>,
    pub recently_added: Vec<BaseItem>,
    pub shelves: Vec<LibraryShelf>,
    pub collections: Vec<BaseItem>,
    pub favorites: Vec<BaseItem>,
}

#[tauri::command]
pub async fn get_user_views(core: State<'_, Arc<HuefinCore>>) -> Result<Vec<BaseItem>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client.user_views().await.map_err(err)
}

#[tauri::command]
pub async fn get_home_sections(
    core: State<'_, Arc<HuefinCore>>,
) -> Result<HomeSectionsPayload, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    let (views_res, resume_res, next_res, colls, favs) = tokio::join!(
        client.user_views(),
        client.resume(),
        client.next_up(None),
        client.collections(),
        client.favorites(),
    );
    let views = views_res.map_err(err)?;
    let resume = resume_res.unwrap_or_default();
    let next_up = next_res.unwrap_or_default();

    let mut shelves = Vec::new();
    let mut recently_added = Vec::new();
    for v in views.iter().filter(|v| {
        !matches!(
            v.collection_type.as_deref(),
            Some("livetv" | "playlists" | "boxsets")
        )
    }) {
        if let Ok(latest) = client.latest(&v.id).await
            && !latest.is_empty()
        {
            if matches!(
                v.collection_type.as_deref(),
                Some("movies" | "tvshows") | None
            ) {
                recently_added.extend(latest.iter().take(12).cloned());
            }
            shelves.push(LibraryShelf {
                library: v.clone(),
                items: latest,
            });
        }
    }

    Ok(HomeSectionsPayload {
        views,
        resume,
        next_up,
        recently_added,
        shelves,
        collections: colls,
        favorites: favs,
    })
}

#[allow(clippy::too_many_arguments)]
#[tauri::command]
pub async fn get_items(
    core: State<'_, Arc<HuefinCore>>,
    parent_id: Option<String>,
    types: Option<String>,
    recursive: Option<bool>,
    sort_by: Option<String>,
    sort_order: Option<String>,
    start_index: Option<i32>,
    limit: Option<i32>,
    filters: Option<String>,
    genres: Option<String>,
) -> Result<ItemsResult, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client
        .items(
            parent_id.as_deref(),
            types.as_deref(),
            recursive.unwrap_or(true),
            sort_by.as_deref().unwrap_or("SortName"),
            sort_order.as_deref().unwrap_or("Ascending"),
            start_index.unwrap_or(0),
            limit.unwrap_or(100),
            filters.as_deref(),
            genres.as_deref(),
        )
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn browse_items(
    core: State<'_, Arc<HuefinCore>>,
    params: BTreeMap<String, String>,
) -> Result<ItemsResult, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client.browse(params).await.map_err(err)
}

#[tauri::command]
pub async fn get_genres(
    core: State<'_, Arc<HuefinCore>>,
    parent_id: Option<String>,
) -> Result<Vec<String>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    Ok(client.genres(parent_id.as_deref()).await)
}

#[tauri::command]
pub async fn search_items(
    core: State<'_, Arc<HuefinCore>>,
    term: String,
    record_history: Option<bool>,
) -> Result<Vec<BaseItem>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    let items = client.search(&term).await.map_err(err)?;
    if record_history.unwrap_or(false) && !term.trim().is_empty() {
        let _ = core.prefs.push_recent_search(&term);
    }
    Ok(items)
}

#[tauri::command]
pub async fn recent_searches(core: State<'_, Arc<HuefinCore>>) -> Result<Vec<String>, String> {
    Ok(core.prefs.recent_searches())
}

#[tauri::command]
pub async fn clear_recent_searches(core: State<'_, Arc<HuefinCore>>) -> Result<(), String> {
    core.prefs.clear_recent_searches().map_err(err)
}

#[tauri::command]
pub async fn get_item(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
) -> Result<BaseItem, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client.item(&item_id).await.map_err(err)
}

#[tauri::command]
pub async fn get_seasons(
    core: State<'_, Arc<HuefinCore>>,
    series_id: String,
) -> Result<Vec<BaseItem>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client.seasons(&series_id).await.map_err(err)
}

#[tauri::command]
pub async fn get_episodes(
    core: State<'_, Arc<HuefinCore>>,
    series_id: String,
    season_id: String,
) -> Result<Vec<BaseItem>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client.episodes(&series_id, &season_id).await.map_err(err)
}

#[tauri::command]
pub async fn get_similar(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
) -> Result<Vec<BaseItem>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    Ok(client.similar(&item_id).await)
}

#[tauri::command]
pub async fn get_special_features(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
) -> Result<Vec<BaseItem>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    Ok(client.special_features(&item_id).await)
}

#[tauri::command]
pub async fn get_additional_parts(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
) -> Result<Vec<BaseItem>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    Ok(client.additional_parts(&item_id).await)
}

#[tauri::command]
pub async fn set_favorite(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
    on: bool,
) -> Result<bool, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    Ok(client.set_favorite(&item_id, on).await)
}

#[tauri::command]
pub async fn mark_played(
    core: State<'_, Arc<HuefinCore>>,
    item_id: String,
    played: bool,
) -> Result<(), String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client.mark_played(&item_id, played).await;
    Ok(())
}

#[tauri::command]
pub async fn get_album_tracks(
    core: State<'_, Arc<HuefinCore>>,
    album_id: String,
) -> Result<Vec<BaseItem>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client.album_tracks(&album_id).await.map_err(err)
}

#[tauri::command]
pub async fn get_artist_albums(
    core: State<'_, Arc<HuefinCore>>,
    artist_id: String,
) -> Result<Vec<BaseItem>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client.artist_albums(&artist_id).await.map_err(err)
}

#[tauri::command]
pub async fn get_music_genres(
    core: State<'_, Arc<HuefinCore>>,
    parent_id: Option<String>,
) -> Result<Vec<BaseItem>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client.music_genres(parent_id.as_deref()).await.map_err(err)
}

#[tauri::command]
pub async fn get_songs(
    core: State<'_, Arc<HuefinCore>>,
    parent_id: Option<String>,
    sort_by: Option<String>,
    sort_order: Option<String>,
    filters: Option<String>,
    genre_ids: Option<String>,
    limit: Option<i32>,
) -> Result<Vec<BaseItem>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    Ok(client
        .songs(
            parent_id.as_deref(),
            sort_by.as_deref().unwrap_or("SortName"),
            sort_order.as_deref().unwrap_or("Ascending"),
            filters.as_deref(),
            genre_ids.as_deref(),
            limit.unwrap_or(100),
        )
        .await)
}

#[tauri::command]
pub async fn get_album_artists(
    core: State<'_, Arc<HuefinCore>>,
    parent_id: String,
    start: Option<i32>,
) -> Result<ItemsResult, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client
        .album_artists(&parent_id, start.unwrap_or(0))
        .await
        .map_err(err)
}

#[tauri::command]
pub async fn get_playlist_items(
    core: State<'_, Arc<HuefinCore>>,
    playlist_id: String,
) -> Result<Vec<BaseItem>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client.playlist_items(&playlist_id).await.map_err(err)
}

#[tauri::command]
pub async fn get_live_channels(core: State<'_, Arc<HuefinCore>>) -> Result<Vec<BaseItem>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client.live_channels().await.map_err(err)
}

#[tauri::command]
pub async fn get_live_guide(
    core: State<'_, Arc<HuefinCore>>,
    hours: Option<f64>,
) -> Result<BTreeMap<String, Vec<ProgramInfo>>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    client.live_guide(hours.unwrap_or(6.0)).await.map_err(err)
}

#[tauri::command]
pub async fn get_studio_catalog(
    core: State<'_, Arc<HuefinCore>>,
) -> Result<Vec<StudioBrand>, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    load_studio_catalog(&client).await.map_err(err)
}

#[tauri::command]
pub async fn get_rewind(
    core: State<'_, Arc<HuefinCore>>,
    year: i32,
) -> Result<RewindSummary, String> {
    let client = core.app_state.require_client().await.map_err(err)?;
    fetch_rewind(&client, year).await.map_err(err)
}
