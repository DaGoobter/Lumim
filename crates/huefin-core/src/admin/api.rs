use reqwest::Method;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::error::HuefinResult;
use crate::jellyfin::client::JellyfinClient;

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct PlaybackReportingSummary {
    pub available: bool,
    pub daily_hours: Vec<Value>,
    pub methods: Vec<Value>,
    pub top_users: Vec<Value>,
    pub top_titles: Vec<Value>,
}

pub async fn is_admin(client: &JellyfinClient) -> bool {
    client
        .get::<Value>("Users/Me", &[])
        .await
        .ok()
        .and_then(|v| v.get("Policy")?.get("IsAdministrator")?.as_bool())
        .unwrap_or(false)
}

pub async fn sessions(
    client: &JellyfinClient,
    controllable_only: bool,
) -> HuefinResult<Vec<Value>> {
    let uid = client.user_id.as_deref();
    if controllable_only {
        client
            .get("Sessions", &[("controllableByUserId", uid)])
            .await
    } else {
        client.get("Sessions", &[]).await
    }
}

pub async fn remote_playstate(
    client: &JellyfinClient,
    session_id: &str,
    command: &str,
    seek_ticks: Option<i64>,
) -> HuefinResult<()> {
    let ticks_s = seek_ticks.map(|t| t.to_string());
    let query: Vec<(&str, Option<&str>)> = match ticks_s.as_deref() {
        Some(t) => vec![("seekPositionTicks", Some(t))],
        None => vec![],
    };
    client
        .send_raw(
            &format!("Sessions/{session_id}/Playing/{command}"),
            &query,
            Method::POST,
            None,
            None,
        )
        .await?;
    Ok(())
}

pub async fn send_session_message(
    client: &JellyfinClient,
    session_id: &str,
    header: &str,
    text: &str,
) -> HuefinResult<()> {
    client
        .send_raw(
            &format!("Sessions/{session_id}/Message"),
            &[],
            Method::POST,
            Some(json!({
                "Header": header,
                "Text": text,
                "TimeoutMs": 8000,
            })),
            None,
        )
        .await?;
    Ok(())
}

pub async fn system_info(client: &JellyfinClient) -> HuefinResult<Value> {
    client.get("System/Info", &[]).await
}

pub async fn storage_info(client: &JellyfinClient) -> HuefinResult<Value> {
    client.get("System/Info/Storage", &[]).await
}

pub async fn item_counts(client: &JellyfinClient) -> HuefinResult<Value> {
    let uid = client.user_id.as_deref();
    client.get("Items/Counts", &[("userId", uid)]).await
}

pub async fn libraries(client: &JellyfinClient) -> HuefinResult<Vec<Value>> {
    client.get("Library/VirtualFolders", &[]).await
}

pub async fn scan_all_libraries(client: &JellyfinClient) -> HuefinResult<()> {
    client
        .send_raw("Library/Refresh", &[], Method::POST, None, None)
        .await?;
    Ok(())
}

pub async fn refresh_item(
    client: &JellyfinClient,
    item_id: &str,
    replace_all_metadata: bool,
) -> HuefinResult<()> {
    let rep = if replace_all_metadata {
        "true"
    } else {
        "false"
    };
    client
        .send_raw(
            &format!("Items/{item_id}/Refresh"),
            &[
                ("Recursive", Some("true")),
                (
                    "MetadataRefreshMode",
                    Some(if replace_all_metadata {
                        "FullRefresh"
                    } else {
                        "Default"
                    }),
                ),
                (
                    "ImageRefreshMode",
                    Some(if replace_all_metadata {
                        "FullRefresh"
                    } else {
                        "Default"
                    }),
                ),
                ("ReplaceAllMetadata", Some(rep)),
                ("ReplaceAllImages", Some("false")),
            ],
            Method::POST,
            None,
            None,
        )
        .await?;
    Ok(())
}

pub async fn users(client: &JellyfinClient) -> HuefinResult<Vec<Value>> {
    client.get("Users", &[]).await
}

pub async fn user_by_id(client: &JellyfinClient, user_id: &str) -> HuefinResult<Value> {
    client.get(&format!("Users/{user_id}"), &[]).await
}

pub async fn update_user_policy(
    client: &JellyfinClient,
    user_id: &str,
    policy: Value,
) -> HuefinResult<()> {
    client
        .send_raw(
            &format!("Users/{user_id}/Policy"),
            &[],
            Method::POST,
            Some(policy),
            None,
        )
        .await?;
    Ok(())
}

pub async fn scheduled_tasks(client: &JellyfinClient) -> HuefinResult<Vec<Value>> {
    client
        .get("ScheduledTasks", &[("isHidden", Some("false"))])
        .await
}

pub async fn run_task(client: &JellyfinClient, task_id: &str) -> HuefinResult<()> {
    client
        .send_raw(
            &format!("ScheduledTasks/Running/{task_id}"),
            &[],
            Method::POST,
            None,
            None,
        )
        .await?;
    Ok(())
}

pub async fn stop_task(client: &JellyfinClient, task_id: &str) -> HuefinResult<()> {
    client
        .send_raw(
            &format!("ScheduledTasks/Running/{task_id}"),
            &[],
            Method::DELETE,
            None,
            None,
        )
        .await?;
    Ok(())
}

pub async fn activity_log(client: &JellyfinClient, limit: i32) -> HuefinResult<Value> {
    let lim = limit.max(1).to_string();
    client
        .get("System/ActivityLog/Entries", &[("limit", Some(&lim))])
        .await
}

pub async fn server_logs(client: &JellyfinClient) -> HuefinResult<Vec<Value>> {
    client.get("System/Logs", &[]).await
}

pub async fn server_log_text(client: &JellyfinClient, name: &str) -> HuefinResult<String> {
    client
        .send_raw(
            "System/Logs/Log",
            &[("name", Some(name))],
            Method::GET,
            None,
            None,
        )
        .await
}

pub async fn devices(client: &JellyfinClient) -> HuefinResult<Value> {
    client.get("Devices", &[]).await
}

pub async fn delete_device(client: &JellyfinClient, id: &str) -> HuefinResult<()> {
    client
        .send_raw("Devices", &[("id", Some(id))], Method::DELETE, None, None)
        .await?;
    Ok(())
}

pub async fn plugins(client: &JellyfinClient) -> HuefinResult<Vec<Value>> {
    client.get("Plugins", &[]).await
}

pub async fn restart_server(client: &JellyfinClient) -> HuefinResult<()> {
    client
        .send_raw("System/Restart", &[], Method::POST, None, None)
        .await?;
    Ok(())
}

pub async fn shutdown_server(client: &JellyfinClient) -> HuefinResult<()> {
    client
        .send_raw("System/Shutdown", &[], Method::POST, None, None)
        .await?;
    Ok(())
}

/// Runs a Playback Reporting query. The plugin answers each row as a list of text values (in the order of
/// `columns`), so each row is turned into an object keyed by `columns`, with numbers as numbers. User ids come back
/// as user names.
async fn custom_query(client: &JellyfinClient, sql: &str, columns: &[&str]) -> Option<Vec<Value>> {
    let val: Value = client
        .post(
            "user_usage_stats/submit_custom_query",
            &[],
            Some(json!({ "CustomQueryString": sql, "ReplaceUserId": true })),
        )
        .await
        .ok()?;
    let rows = val.get("results")?.as_array()?;
    Some(
        rows.iter()
            .map(|row| match row {
                Value::Array(cells) => {
                    let mut obj = serde_json::Map::new();
                    for (name, cell) in columns.iter().zip(cells) {
                        let v = match cell {
                            Value::String(s) => s
                                .parse::<f64>()
                                .ok()
                                .and_then(serde_json::Number::from_f64)
                                .map(Value::Number)
                                .unwrap_or_else(|| Value::String(s.clone())),
                            other => other.clone(),
                        };
                        obj.insert((*name).to_string(), v);
                    }
                    Value::Object(obj)
                }
                other => other.clone(),
            })
            .collect(),
    )
}

pub async fn playback_reporting_summary(client: &JellyfinClient) -> PlaybackReportingSummary {
    let q_daily = "SELECT strftime('%Y-%m-%d', DateCreated) AS day, ROUND(SUM(PlayDuration) / 3600.0, 2) AS hours \
                   FROM PlaybackActivity WHERE DateCreated >= date('now', '-14 day') \
                   GROUP BY day ORDER BY day ASC";
    let q_methods = "SELECT PlaybackMethod, COUNT(*) AS plays \
                     FROM PlaybackActivity WHERE DateCreated >= date('now', '-30 day') \
                     GROUP BY PlaybackMethod ORDER BY plays DESC";
    let q_users = "SELECT UserId, COUNT(*) AS plays, ROUND(SUM(PlayDuration) / 3600.0, 2) AS hours \
                   FROM PlaybackActivity WHERE DateCreated >= date('now', '-30 day') \
                   GROUP BY UserId ORDER BY hours DESC LIMIT 10";
    let q_titles = "SELECT ItemName, ItemType, COUNT(*) AS plays \
                    FROM PlaybackActivity WHERE DateCreated >= date('now', '-30 day') \
                    GROUP BY ItemName, ItemType ORDER BY plays DESC LIMIT 12";

    let (d, m, u, t) = tokio::join!(
        custom_query(client, q_daily, &["day", "hours"]),
        custom_query(client, q_methods, &["PlaybackMethod", "plays"]),
        custom_query(client, q_users, &["UserId", "plays", "hours"]),
        custom_query(client, q_titles, &["ItemName", "ItemType", "plays"]),
    );
    let available = d.is_some() || m.is_some() || u.is_some() || t.is_some();
    PlaybackReportingSummary {
        available,
        daily_hours: d.unwrap_or_default(),
        methods: m.unwrap_or_default(),
        top_users: u.unwrap_or_default(),
        top_titles: t.unwrap_or_default(),
    }
}

// ---- More of the Server Dashboard (Windows/Linux Admin, matching the iPhone and iPad) ----

/// Approves a Quick Connect code shown on a TV or another device, signing it in as the admin.
pub async fn quick_connect_authorize(client: &JellyfinClient, code: &str) -> HuefinResult<()> {
    client
        .send_raw(
            "QuickConnect/Authorize",
            &[("code", Some(code))],
            Method::POST,
            None,
            None,
        )
        .await?;
    Ok(())
}

/// Adds a user (they can sign in straight away; an empty password means none).
pub async fn create_user(
    client: &JellyfinClient,
    name: &str,
    password: &str,
) -> HuefinResult<Value> {
    client
        .post(
            "Users/New",
            &[],
            Some(json!({ "Name": name, "Password": password })),
        )
        .await
}

pub async fn delete_user(client: &JellyfinClient, user_id: &str) -> HuefinResult<()> {
    client
        .send_raw(&format!("Users/{user_id}"), &[], Method::DELETE, None, None)
        .await?;
    Ok(())
}

/// Sets a new password for a user (as an admin, no current password needed).
pub async fn set_user_password(
    client: &JellyfinClient,
    user_id: &str,
    password: &str,
) -> HuefinResult<()> {
    client
        .send_raw(
            &format!("Users/{user_id}/Password"),
            &[],
            Method::POST,
            Some(json!({ "NewPw": password, "ResetPassword": false })),
            None,
        )
        .await?;
    Ok(())
}

/// The parental ratings the server knows (for a user's "highest rating allowed").
pub async fn parental_ratings(client: &JellyfinClient) -> HuefinResult<Vec<Value>> {
    client.get("Localization/ParentalRatings", &[]).await
}

/// Turns a plugin on or off (takes effect after a server restart).
pub async fn set_plugin_enabled(
    client: &JellyfinClient,
    plugin_id: &str,
    version: &str,
    enabled: bool,
) -> HuefinResult<()> {
    let action = if enabled { "Enable" } else { "Disable" };
    client
        .send_raw(
            &format!("Plugins/{plugin_id}/{version}/{action}"),
            &[],
            Method::POST,
            None,
            None,
        )
        .await?;
    Ok(())
}

/// Feedback people sent from the Huefin apps (kept by the Huefin DJ plugin), newest first.
pub async fn feedback(client: &JellyfinClient) -> HuefinResult<Vec<Value>> {
    client.get("HuefinDJ/Feedback", &[]).await
}

pub async fn feedback_done(client: &JellyfinClient, id: &str, done: bool) -> HuefinResult<()> {
    let d = if done { "true" } else { "false" };
    client
        .send_raw(
            &format!("HuefinDJ/Feedback/{id}/Done"),
            &[("done", Some(d))],
            Method::POST,
            None,
            None,
        )
        .await?;
    Ok(())
}

/// Activity entries with paging (the iPhone's "load more").
pub async fn activity_page(client: &JellyfinClient, start: i32, limit: i32) -> HuefinResult<Value> {
    let s = start.to_string();
    let l = limit.to_string();
    client
        .get(
            "System/ActivityLog/Entries",
            &[("startIndex", Some(&s)), ("limit", Some(&l))],
        )
        .await
}

/// The server's own settings (shown read-only on the System tab: name, cache and metadata folders).
pub async fn server_configuration(client: &JellyfinClient) -> HuefinResult<Value> {
    client.get("System/Configuration", &[]).await
}
