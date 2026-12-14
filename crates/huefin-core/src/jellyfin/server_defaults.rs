use reqwest::Method;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::error::HuefinResult;
use crate::jellyfin::client::JellyfinClient;
use crate::state::prefs::{PrefsStore, keys};

const PREFS_ID: &str = "usersettings";
const CLIENT: &str = "prism";

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ServerDefaultValues {
    pub max_bitrate: Option<i32>,
    pub auto_skip_intro: Option<bool>,
    pub auto_skip_credits: Option<bool>,
    pub engine: Option<String>,
}

async fn load(client: &JellyfinClient, user_id: &str) -> Option<Value> {
    let raw = client
        .send_raw(
            &format!("DisplayPreferences/{PREFS_ID}"),
            &[("userId", Some(user_id)), ("client", Some(CLIENT))],
            Method::GET,
            None,
            None,
        )
        .await
        .ok()?;
    serde_json::from_str(&raw).ok()
}

pub async fn read(client: &JellyfinClient, user_id: &str) -> (ServerDefaultValues, Option<String>) {
    let obj = load(client, user_id).await;
    let custom = obj
        .as_ref()
        .and_then(|v| v.get("CustomPrefs"))
        .and_then(|v| v.as_object());
    let get_str = |k: &str| -> Option<String> {
        custom
            .and_then(|m| m.get(k))
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty() && *s != "null")
            .map(ToString::to_string)
    };
    let values = ServerDefaultValues {
        max_bitrate: get_str("prism.maxBitrate").and_then(|s| s.parse::<i32>().ok()),
        auto_skip_intro: get_str("prism.autoSkipIntro").map(|s| s == "true"),
        auto_skip_credits: get_str("prism.autoSkipCredits").map(|s| s == "true"),
        engine: get_str("prism.engine"),
    };
    (values, get_str("prism.defaultsVersion"))
}

pub async fn write(
    client: &JellyfinClient,
    user_id: &str,
    values: &ServerDefaultValues,
) -> HuefinResult<()> {
    let mut obj = load(client, user_id)
        .await
        .and_then(|v| v.as_object().cloned())
        .unwrap_or_else(|| {
            json!({
                "Id": PREFS_ID,
                "Client": CLIENT,
                "SortBy": "SortName",
                "SortOrder": "Ascending",
                "RememberIndexing": false,
                "RememberSorting": false,
                "ScrollDirection": "Horizontal",
                "ShowBackdrop": true,
                "ShowSidebar": false,
                "PrimaryImageHeight": 250,
                "PrimaryImageWidth": 250
            })
            .as_object()
            .cloned()
            .unwrap()
        });

    let mut custom = obj
        .get("CustomPrefs")
        .and_then(|v| v.as_object())
        .cloned()
        .unwrap_or_default();

    custom.insert(
        "prism.maxBitrate".into(),
        json!(
            values
                .max_bitrate
                .map(|v| v.to_string())
                .unwrap_or_default()
        ),
    );
    custom.insert(
        "prism.autoSkipIntro".into(),
        json!(
            values
                .auto_skip_intro
                .map(|v| v.to_string())
                .unwrap_or_default()
        ),
    );
    custom.insert(
        "prism.autoSkipCredits".into(),
        json!(
            values
                .auto_skip_credits
                .map(|v| v.to_string())
                .unwrap_or_default()
        ),
    );
    custom.insert(
        "prism.engine".into(),
        json!(values.engine.as_deref().unwrap_or("")),
    );
    custom.insert(
        "prism.defaultsVersion".into(),
        json!(chrono::Utc::now().timestamp().to_string()),
    );

    obj.insert("CustomPrefs".into(), Value::Object(custom));
    client
        .send_raw(
            &format!("DisplayPreferences/{PREFS_ID}"),
            &[("userId", Some(user_id)), ("client", Some(CLIENT))],
            Method::POST,
            Some(Value::Object(obj)),
            None,
        )
        .await?;
    Ok(())
}

pub async fn apply_if_new(client: &JellyfinClient, prefs: &PrefsStore) -> Option<i32> {
    let uid = client.user_id.as_deref()?;
    let (v, version) = read(client, uid).await;
    let ver = version?;
    let key = format!("prism.appliedDefaults.{uid}");
    if prefs.string(&key).as_deref() == Some(ver.as_str()) {
        return None;
    }
    let _ = prefs.set_string(&key, Some(&ver));
    if let Some(on) = v.auto_skip_intro {
        let _ = prefs.set_bool(keys::AUTO_INTRO, on);
    }
    if let Some(on) = v.auto_skip_credits {
        let _ = prefs.set_bool(keys::AUTO_CREDITS, on);
    }
    if let Some(eng) = v.engine {
        let _ = prefs.set_string(keys::ENGINE, Some(&eng));
    }
    if let Some(br) = v.max_bitrate
        && br > 0
    {
        let _ = prefs.set_int(keys::MAX_BITRATE, br);
        return Some(br);
    }
    None
}
