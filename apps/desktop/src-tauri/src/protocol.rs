use std::sync::Arc;

use huefin_core::HuefinCore;
use huefin_core::reader::{cbz, epub};
use tauri::UriSchemeResponder;
use tauri::http::{Request, Response, StatusCode, header::CONTENT_TYPE};
use url::Url;

pub fn handle_request(core: Arc<HuefinCore>, req: Request<Vec<u8>>, responder: UriSchemeResponder) {
    tauri::async_runtime::spawn(async move {
        let resp = dispatch(&core, req.uri().to_string()).await;
        responder.respond(resp);
    });
}

async fn dispatch(core: &HuefinCore, raw_uri: String) -> Response<Vec<u8>> {
    let Ok(parsed) = Url::parse(&raw_uri) else {
        return not_found();
    };
    let path = parsed.path().trim_start_matches('/');

    if path == "img" {
        let Some(target) = parsed
            .query_pairs()
            .find(|(k, _)| k == "u")
            .map(|(_, v)| v.into_owned())
        else {
            return not_found();
        };
        let (auth, allowed_host) = if let Some(c) = core.app_state.client().await {
            (Some(c.auth_header()), Some(c.base_url))
        } else {
            (None, None)
        };
        return match core
            .image_cache
            .get_or_fetch(&target, auth.as_deref(), allowed_host.as_deref())
            .await
        {
            Ok((bytes, mime)) => ok_bytes(bytes, mime, "public, max-age=604800"),
            Err(_) => not_found(),
        };
    }

    let segs: Vec<&str> = path.split('/').collect();
    match segs.as_slice() {
        ["trickplay", item_id, ms_str] => {
            let Ok(ms) = ms_str.parse::<i64>() else {
                return not_found();
            };
            let Some(client) = core.app_state.client().await else {
                return not_found();
            };
            match core.trickplay.thumbnail_jpeg(&client, item_id, ms).await {
                Some(bytes) => ok_bytes(bytes, "image/jpeg", "public, max-age=3600"),
                None => not_found(),
            }
        }
        ["cbz", item_id, entry_enc] => {
            let entry = url::form_urlencoded::parse(format!("p={entry_enc}").as_bytes())
                .find(|(k, _)| k == "p")
                .map(|(_, v)| v.into_owned())
                .unwrap_or_else(|| (*entry_enc).to_string());
            let book_path = match core.downloads.completed_path(item_id).await {
                Some(p) => std::path::PathBuf::from(p),
                None => core.paths.book_cache_dir.join(format!("{item_id}.cbz")),
            };
            match cbz::read_page(&book_path, &entry) {
                Ok((bytes, mime)) => ok_bytes(bytes, mime, "private, max-age=3600"),
                Err(_) => not_found(),
            }
        }
        ["epub", item_id, rest @ ..] if !rest.is_empty() => {
            let rel = rest.join("/");
            match epub::read_asset(&core.paths.book_cache_dir, item_id, &rel) {
                Ok((bytes, mime)) => ok_bytes(bytes, mime, "private, max-age=3600"),
                Err(_) => not_found(),
            }
        }
        _ => not_found(),
    }
}

fn ok_bytes(bytes: Vec<u8>, mime: &str, cache: &str) -> Response<Vec<u8>> {
    Response::builder()
        .status(StatusCode::OK)
        .header(CONTENT_TYPE, mime)
        .header("Cache-Control", cache)
        .header("Access-Control-Allow-Origin", "*")
        .body(bytes)
        .unwrap_or_else(|_| not_found())
}

fn not_found() -> Response<Vec<u8>> {
    Response::builder()
        .status(StatusCode::NOT_FOUND)
        .header(CONTENT_TYPE, "text/plain")
        .body(b"Not Found".to_vec())
        .unwrap()
}

#[cfg(test)]
mod tests {
    use super::*;
    use huefin_core::player::dj_voice::NoopSpeechBackend;
    use huefin_core::player::video_controller::NoopAwakeGuard;
    use huefin_core::storage::paths::AppPaths;
    use std::sync::Arc;

    #[tokio::test]
    async fn unknown_protocol_paths_return_404() {
        let dir = tempfile::tempdir().unwrap();
        let core = HuefinCore::init(
            AppPaths::from_root(dir.path().to_path_buf()),
            1.0,
            Arc::new(NoopSpeechBackend),
            Arc::new(NoopAwakeGuard),
        )
        .unwrap();
        let resp = dispatch(&core, "huefin-cache://localhost/unknown/path".into()).await;
        assert_eq!(resp.status(), StatusCode::NOT_FOUND);
    }
}
