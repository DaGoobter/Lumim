use std::collections::HashMap;
use std::io::Cursor;
use std::sync::Arc;

use image::{DynamicImage, ImageFormat};
use reqwest::StatusCode;
use tokio::sync::RwLock;

use crate::jellyfin::client::JellyfinClient;
use crate::jellyfin::models::TrickplayInfo;

pub struct TrickplaySession {
    pub item_id: String,
    pub source_id: String,
    pub info: TrickplayInfo,
    tiles: RwLock<HashMap<i32, Arc<DynamicImage>>>,
}

impl TrickplaySession {
    pub fn frame_spec(&self, ms: i64) -> Option<(i32, i32, i32, i32)> {
        let interval = self.info.interval.filter(|&v| v > 0)?;
        let tw = self.info.tile_width.filter(|&v| v > 0)?;
        let th = self.info.tile_height.filter(|&v| v > 0)?;
        let per_tile = tw * th;
        let max_frame = self
            .info
            .thumbnail_count
            .map(|c| (c - 1).max(0))
            .unwrap_or(i32::MAX);
        let raw_frame = (ms.max(0) / interval as i64).min(max_frame as i64) as i32;
        let tile_index = raw_frame / per_tile;
        let in_tile = raw_frame % per_tile;
        Some((tile_index, in_tile, tw, th))
    }

    pub async fn thumbnail_jpeg(&self, client: &JellyfinClient, ms: i64) -> Option<Vec<u8>> {
        let width = self.info.width?;
        let (tile_index, in_tile, tw, th) = self.frame_spec(ms)?;
        let tile = self.get_or_fetch_tile(client, width, tile_index).await?;
        crop_frame_jpeg(&tile, in_tile, tw, th)
    }

    async fn get_or_fetch_tile(
        &self,
        client: &JellyfinClient,
        width: i32,
        tile_index: i32,
    ) -> Option<Arc<DynamicImage>> {
        {
            let guard = self.tiles.read().await;
            if let Some(img) = guard.get(&tile_index) {
                return Some(Arc::clone(img));
            }
        }
        let url = client
            .trickplay_tile_url(&self.item_id, width, tile_index, &self.source_id)
            .ok()?;
        let resp = client
            .http
            .get(&url)
            .header("Authorization", client.auth_header())
            .send()
            .await
            .ok()?;
        if resp.status() != StatusCode::OK {
            return None;
        }
        let bytes = resp.bytes().await.ok()?;
        let decoded = tokio::task::spawn_blocking(move || image::load_from_memory(&bytes).ok())
            .await
            .ok()??;
        let arc = Arc::new(decoded);
        self.tiles
            .write()
            .await
            .insert(tile_index, Arc::clone(&arc));
        Some(arc)
    }
}

pub fn crop_frame_jpeg(
    tile: &DynamicImage,
    in_tile: i32,
    tile_width: i32,
    tile_height: i32,
) -> Option<Vec<u8>> {
    if tile_width <= 0 || tile_height <= 0 || in_tile < 0 {
        return None;
    }
    let cw = tile.width() / tile_width as u32;
    let ch = tile.height() / tile_height as u32;
    if cw == 0 || ch == 0 {
        return None;
    }
    let col = (in_tile % tile_width) as u32;
    let row = (in_tile / tile_width) as u32;
    let x = col * cw;
    let y = row * ch;
    if x + cw > tile.width() || y + ch > tile.height() {
        return None;
    }
    let sub = tile.crop_imm(x, y, cw, ch);
    let mut out = Cursor::new(Vec::new());
    sub.write_to(&mut out, ImageFormat::Jpeg).ok()?;
    Some(out.into_inner())
}

#[derive(Default)]
pub struct TrickplayCache {
    sessions: RwLock<HashMap<String, Option<Arc<TrickplaySession>>>>,
}

impl TrickplayCache {
    pub fn new() -> Self {
        Self::default()
    }

    pub async fn get_or_load(
        &self,
        client: &JellyfinClient,
        item_id: &str,
    ) -> Option<Arc<TrickplaySession>> {
        {
            let guard = self.sessions.read().await;
            if let Some(entry) = guard.get(item_id) {
                return entry.clone();
            }
        }
        let extras = client.playback_extras(item_id).await;
        let loaded = extras
            .trickplay
            .and_then(|map| map.into_iter().next())
            .and_then(|(source_id, sizes)| {
                let mut list: Vec<TrickplayInfo> = sizes.into_values().collect();
                list.sort_by_key(|t| t.width.unwrap_or(0));
                let best = list
                    .iter()
                    .find(|t| t.width.unwrap_or(0) >= 320)
                    .or_else(|| list.last())
                    .cloned()?;
                Some(Arc::new(TrickplaySession {
                    item_id: item_id.to_string(),
                    source_id,
                    info: best,
                    tiles: RwLock::new(HashMap::new()),
                }))
            });
        self.sessions
            .write()
            .await
            .insert(item_id.to_string(), loaded.clone());
        loaded
    }

    pub async fn thumbnail_jpeg(
        &self,
        client: &JellyfinClient,
        item_id: &str,
        ms: i64,
    ) -> Option<Vec<u8>> {
        let sess = self.get_or_load(client, item_id).await?;
        sess.thumbnail_jpeg(client, ms).await
    }

    pub async fn clear(&self) {
        self.sessions.write().await.clear();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::RgbaImage;

    #[test]
    fn computes_frame_spec_and_crops_exact_tile_cell() {
        let sess = TrickplaySession {
            item_id: "i1".into(),
            source_id: "s1".into(),
            info: TrickplayInfo {
                width: Some(320),
                height: Some(180),
                tile_width: Some(5),
                tile_height: Some(5),
                thumbnail_count: Some(60),
                interval: Some(10_000),
            },
            tiles: RwLock::new(HashMap::new()),
        };

        // frame 26 -> tile 1, cell 1 (col 1, row 0)
        assert_eq!(sess.frame_spec(265_000), Some((1, 1, 5, 5)));
        // clamp beyond count
        assert_eq!(sess.frame_spec(9_999_000), Some((2, 9, 5, 5)));

        // Paint cell (col=1, row=2) -> index 11 blue on a 5x5 sheet of 4x4 cells
        let mut sheet = RgbaImage::new(20, 20);
        for y in 8..12 {
            for x in 4..8 {
                sheet.put_pixel(x, y, image::Rgba([0, 0, 255, 255]));
            }
        }
        let dyn_sheet = DynamicImage::ImageRgba8(sheet);
        let cropped = crop_frame_jpeg(&dyn_sheet, 11, 5, 5).expect("cropped jpeg");
        let decoded = image::load_from_memory(&cropped).expect("valid jpeg");
        assert_eq!(decoded.width(), 4);
        assert_eq!(decoded.height(), 4);
        let px = decoded.to_rgb8().get_pixel(2, 2).0;
        assert!(px[2] > 200 && px[0] < 40);
    }
}
