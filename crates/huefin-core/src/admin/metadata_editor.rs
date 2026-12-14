use reqwest::Method;
use serde_json::Value;

use crate::error::{HuefinError, HuefinResult};
use crate::jellyfin::client::JellyfinClient;

pub fn identifiable_types() -> &'static [&'static str] {
    &[
        "Movie",
        "Series",
        "BoxSet",
        "MusicAlbum",
        "MusicArtist",
        "Person",
        "Book",
        "MusicVideo",
        "Trailer",
    ]
}

pub async fn get_raw_item(client: &JellyfinClient, item_id: &str) -> HuefinResult<Value> {
    let uid = client.user_id.as_deref().ok_or(HuefinError::Unauthorized)?;
    client
        .get(&format!("Users/{uid}/Items/{item_id}"), &[])
        .await
}

pub async fn metadata_editor_info(client: &JellyfinClient, item_id: &str) -> HuefinResult<Value> {
    client
        .get(&format!("Items/{item_id}/MetadataEditor"), &[])
        .await
}

/// Applies only fields modified between `old_form` and `new_form` onto a freshly fetched server item JSON,
/// avoiding accidental loss of server fields not exposed in the editor UI.
pub fn apply_diff_patch(fresh: &mut Value, old_form: &Value, new_form: &Value) {
    let (Some(fresh_map), Some(new_map)) = (fresh.as_object_mut(), new_form.as_object()) else {
        return;
    };
    let old_map = old_form.as_object();
    for (k, new_val) in new_map {
        let changed = match old_map.and_then(|m| m.get(k)) {
            Some(old_val) => old_val != new_val,
            None => !new_val.is_null(),
        };
        if changed {
            fresh_map.insert(k.clone(), new_val.clone());
        }
    }
}

pub async fn save_metadata_diff(
    client: &JellyfinClient,
    item_id: &str,
    old_form: &Value,
    new_form: &Value,
) -> HuefinResult<()> {
    let mut fresh = get_raw_item(client, item_id).await?;
    apply_diff_patch(&mut fresh, old_form, new_form);
    client
        .send_raw(
            &format!("Items/{item_id}"),
            &[],
            Method::POST,
            Some(fresh),
            None,
        )
        .await?;
    Ok(())
}

pub async fn remote_search(
    client: &JellyfinClient,
    item_type: &str,
    query: Value,
) -> HuefinResult<Vec<Value>> {
    client
        .post(&format!("Items/RemoteSearch/{item_type}"), &[], Some(query))
        .await
}

pub async fn apply_remote_search(
    client: &JellyfinClient,
    item_id: &str,
    search_result: Value,
    replace_all_images: bool,
) -> HuefinResult<()> {
    let rep = if replace_all_images { "true" } else { "false" };
    client
        .send_raw(
            &format!("Items/RemoteSearch/Apply/{item_id}"),
            &[("replaceAllImages", Some(rep))],
            Method::POST,
            Some(search_result),
            None,
        )
        .await?;
    Ok(())
}

pub async fn list_images(client: &JellyfinClient, item_id: &str) -> HuefinResult<Vec<Value>> {
    client.get(&format!("Items/{item_id}/Images"), &[]).await
}

pub async fn remote_images(
    client: &JellyfinClient,
    item_id: &str,
    image_type: Option<&str>,
) -> HuefinResult<Value> {
    // Every language (the editor filters to yours unless "All languages" is ticked).
    let mut query: Vec<(&str, Option<&str>)> = vec![("includeAllLanguages", Some("true"))];
    if let Some(t) = image_type {
        query.push(("type", Some(t)));
    }
    client
        .get(&format!("Items/{item_id}/RemoteImages"), &query)
        .await
}

pub async fn download_remote_image(
    client: &JellyfinClient,
    item_id: &str,
    image_type: &str,
    image_url: &str,
) -> HuefinResult<()> {
    client
        .send_raw(
            &format!("Items/{item_id}/RemoteImages/Download"),
            &[("type", Some(image_type)), ("imageUrl", Some(image_url))],
            Method::POST,
            None,
            None,
        )
        .await?;
    Ok(())
}

pub async fn delete_image(
    client: &JellyfinClient,
    item_id: &str,
    image_type: &str,
    index: i32,
) -> HuefinResult<()> {
    let path = if index > 0 {
        format!("Items/{item_id}/Images/{image_type}/{index}")
    } else {
        format!("Items/{item_id}/Images/{image_type}")
    };
    client
        .send_raw(&path, &[], Method::DELETE, None, None)
        .await?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn patches_only_modified_fields_preserving_untouched_server_keys() {
        let mut fresh = json!({
            "Id": "m1",
            "Name": "Old Name",
            "Overview": "Untouched overview from server",
            "Path": "/media/movies/m1.mkv",
            "ServerSecretInternalTag": 42
        });
        let old_form = json!({
            "Name": "Old Name",
            "Overview": "Stale copy",
            "CommunityRating": 7.5
        });
        let new_form = json!({
            "Name": "New Name",
            "Overview": "Stale copy",
            "CommunityRating": 8.4
        });
        apply_diff_patch(&mut fresh, &old_form, &new_form);
        assert_eq!(fresh["Name"], "New Name");
        assert_eq!(fresh["CommunityRating"], 8.4);
        // Untouched field stays intact from fresh server payload:
        assert_eq!(fresh["Overview"], "Untouched overview from server");
        assert_eq!(fresh["ServerSecretInternalTag"], 42);
    }
}
