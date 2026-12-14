use reqwest::Method;
use serde_json::Value;

use crate::jellyfin::client::JellyfinClient;
use crate::media::track_prefs::{self, SubtitleMode};
use crate::state::prefs::{PrefsStore, keys};

fn norm_code(raw: Option<&str>) -> Option<String> {
    let r = raw
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| !s.is_empty() && s != "null")?;
    Some(
        track_prefs::code_for(&r)
            .map(ToString::to_string)
            .unwrap_or(r),
    )
}

pub async fn pull(client: &JellyfinClient, prefs: &PrefsStore) {
    let Some(uid) = client.user_id.as_deref() else {
        return;
    };
    let Ok(raw) = client
        .send_raw(&format!("Users/{uid}"), &[], Method::GET, None, None)
        .await
    else {
        return;
    };
    let Ok(val) = serde_json::from_str::<Value>(&raw) else {
        return;
    };
    let Some(cfg) = val.get("Configuration").and_then(|v| v.as_object()) else {
        return;
    };
    let audio = norm_code(cfg.get("AudioLanguagePreference").and_then(|v| v.as_str()));
    let sub = norm_code(
        cfg.get("SubtitleLanguagePreference")
            .and_then(|v| v.as_str()),
    );
    let mode = cfg
        .get("SubtitleMode")
        .and_then(|v| v.as_str())
        .and_then(SubtitleMode::from_jellyfin);

    if audio.is_none() && sub.is_none() && mode.is_none() {
        return;
    }
    let _ = prefs.set_string(keys::TRACK_AUDIO_LANG, Some(audio.as_deref().unwrap_or("")));
    if let Some(s) = sub {
        let _ = prefs.set_string(keys::TRACK_SUB_LANG, Some(&s));
    }
    if let Some(m) = mode {
        let _ = prefs.set_string(keys::TRACK_SUB_MODE, Some(m.as_key()));
    }
}

pub async fn push(client: &JellyfinClient, prefs: &PrefsStore) {
    let Some(uid) = client.user_id.as_deref() else {
        return;
    };
    let Ok(raw) = client
        .send_raw(&format!("Users/{uid}"), &[], Method::GET, None, None)
        .await
    else {
        return;
    };
    let Ok(val) = serde_json::from_str::<Value>(&raw) else {
        return;
    };
    let Some(mut cfg) = val
        .get("Configuration")
        .and_then(|v| v.as_object())
        .cloned()
    else {
        return;
    };

    let audio_lang = prefs.string(keys::TRACK_AUDIO_LANG).unwrap_or_default();
    let sub_lang = prefs
        .string(keys::TRACK_SUB_LANG)
        .unwrap_or_else(|| "eng".into());
    let sub_mode = prefs
        .string(keys::TRACK_SUB_MODE)
        .as_deref()
        .and_then(SubtitleMode::from_key)
        .unwrap_or(SubtitleMode::Forced);

    cfg.insert(
        "AudioLanguagePreference".into(),
        Value::String(audio_lang.clone()),
    );
    cfg.insert(
        "PlayDefaultAudioTrack".into(),
        Value::Bool(audio_lang.is_empty()),
    );
    cfg.insert("SubtitleLanguagePreference".into(), Value::String(sub_lang));
    cfg.insert(
        "SubtitleMode".into(),
        Value::String(sub_mode.to_jellyfin().into()),
    );

    let body = Value::Object(cfg);
    if client
        .send_raw(
            "Users/Configuration",
            &[("userId", Some(uid))],
            Method::POST,
            Some(body.clone()),
            None,
        )
        .await
        .is_err()
    {
        let _ = client
            .send_raw(
                &format!("Users/{uid}/Configuration"),
                &[],
                Method::POST,
                Some(body),
                None,
            )
            .await;
    }
}
