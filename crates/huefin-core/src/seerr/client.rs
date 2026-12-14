use std::collections::BTreeMap;
use std::time::Duration;

use reqwest::{Client, Method};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use tokio::sync::RwLock;
use url::Url;

use crate::error::{HuefinError, HuefinResult};
use crate::jellyfin::client::{JellyfinClient, client_name};

const PREFS_ID: &str = "huefin-requests";
const PREFS_CLIENT: &str = "huefin";
const PREFIX_ADDRESS: &str = "seerrAddress";
const PREFIX_SESSION: &str = "seerrSession";

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SeerrMediaInfo {
    pub status: Option<i32>,
    pub jellyfin_media_id: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SeerrResult {
    pub id: i64,
    pub media_type: Option<String>,
    pub title: Option<String>,
    pub name: Option<String>,
    pub release_date: Option<String>,
    pub first_air_date: Option<String>,
    pub poster_path: Option<String>,
    pub overview: Option<String>,
    pub media_info: Option<SeerrMediaInfo>,
}

impl SeerrResult {
    pub fn display_title(&self) -> &str {
        self.title
            .as_deref()
            .or(self.name.as_deref())
            .unwrap_or("Untitled")
    }

    pub fn display_year(&self) -> Option<&str> {
        self.release_date
            .as_deref()
            .or(self.first_air_date.as_deref())
            .filter(|s| s.len() >= 4)
            .map(|s| &s[..4])
    }

    pub fn effective_media_type(&self) -> &str {
        if let Some(mt) = self.media_type.as_deref() {
            return mt;
        }
        if self.name.is_some() && self.title.is_none() {
            "tv"
        } else {
            "movie"
        }
    }

    pub fn poster_url(&self) -> Option<String> {
        self.poster_path
            .as_deref()
            .filter(|p| !p.is_empty())
            .map(|p| format!("https://image.tmdb.org/t/p/w342{p}"))
    }
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct SeerrSearchPage {
    #[serde(default)]
    pub results: Vec<SeerrResult>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct SeerrUser {
    pub id: Option<i64>,
    pub display_name: Option<String>,
    pub jellyfin_username: Option<String>,
    pub permissions: Option<i64>,
}

impl SeerrUser {
    pub fn can_manage(&self) -> bool {
        let p = self.permissions.unwrap_or(0);
        (p & 2) != 0 || (p & 16) != 0
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct SeerrRequestMedia {
    pub tmdb_id: Option<i64>,
    pub media_type: Option<String>,
    pub status: Option<i32>,
    pub jellyfin_media_id: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct SeerrRequestItem {
    pub id: i64,
    pub status: Option<i32>,
    #[serde(rename = "type")]
    pub kind: Option<String>,
    pub media: Option<SeerrRequestMedia>,
    pub requested_by: Option<SeerrUser>,
    pub created_at: Option<String>,
    /// TV: the seasons asked for.
    #[serde(default)]
    pub seasons: Vec<SeerrRequestSeason>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct SeerrRequestSeason {
    pub season_number: Option<i32>,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
struct SeerrRequestsPage {
    #[serde(default)]
    results: Vec<SeerrRequestItem>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SeerrSessionState {
    pub address: Option<String>,
    pub session_cookie: Option<String>,
    pub user: Option<SeerrUser>,
}

pub struct SeerrService {
    http: Client,
    state: RwLock<SeerrSessionState>,
}

impl Default for SeerrService {
    fn default() -> Self {
        Self::new()
    }
}

impl SeerrService {
    pub fn new() -> Self {
        Self {
            http: Client::builder()
                .connect_timeout(Duration::from_secs(10))
                .timeout(Duration::from_secs(20))
                .build()
                .unwrap_or_else(|_| Client::new()),
            state: RwLock::new(SeerrSessionState {
                address: None,
                session_cookie: None,
                user: None,
            }),
        }
    }

    pub async fn snapshot(&self) -> SeerrSessionState {
        self.state.read().await.clone()
    }

    pub async fn clear(&self) {
        *self.state.write().await = SeerrSessionState {
            address: None,
            session_cookie: None,
            user: None,
        };
    }

    pub async fn restore_from_jellyfin(
        &self,
        jf: &JellyfinClient,
    ) -> HuefinResult<SeerrSessionState> {
        let Some(uid) = jf.user_id.as_deref() else {
            return Err(HuefinError::Unauthorized);
        };
        let obj = self.load_prefs_obj(jf, uid).await;
        let custom = obj
            .as_ref()
            .and_then(|v| v.get("CustomPrefs"))
            .and_then(|v| v.as_object());

        let address = custom
            .and_then(|m| m.get(PREFIX_ADDRESS))
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty() && *s != "null")
            .map(ToString::to_string);
        let session_cookie = custom
            .and_then(|m| m.get(PREFIX_SESSION))
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty() && *s != "null")
            .map(ToString::to_string);

        {
            let mut st = self.state.write().await;
            st.address = address.clone();
            st.session_cookie = session_cookie.clone();
            st.user = None;
        }

        if address.is_some()
            && session_cookie.is_some()
            && let Ok(me) = self.me().await
        {
            self.state.write().await.user = Some(me);
        }
        Ok(self.snapshot().await)
    }

    pub async fn discover(&self, jellyfin_url: &str) -> Option<String> {
        let parsed = Url::parse(jellyfin_url).ok()?;
        let host = parsed.host_str()?;
        let scheme = parsed.scheme();

        let mut candidates = vec![
            format!("{scheme}://{host}:5055"),
            format!("http://{host}:5055"),
        ];
        if !host.eq_ignore_ascii_case("localhost") && host.parse::<std::net::IpAddr>().is_err() {
            let parts: Vec<&str> = host.split('.').collect();
            if parts.len() >= 2 {
                let root = if parts.len() > 2 {
                    parts[1..].join(".")
                } else {
                    host.to_string()
                };
                for sub in ["requests", "seerr", "jellyseerr", "request"] {
                    candidates.push(format!("{scheme}://{sub}.{root}"));
                }
            }
        }

        for cand in candidates {
            if self.probe_seerr(&cand).await {
                return Some(cand);
            }
        }
        None
    }

    pub async fn probe_seerr(&self, base_url: &str) -> bool {
        let base = base_url.trim().trim_end_matches('/');
        let Ok(resp) = tokio::time::timeout(
            Duration::from_millis(2500),
            self.http
                .get(format!("{base}/api/v1/settings/public"))
                .send(),
        )
        .await
        else {
            return false;
        };
        let Ok(r) = resp else {
            return false;
        };
        if !r.status().is_success() {
            return false;
        }
        let Ok(v) = r.json::<Value>().await else {
            return false;
        };
        v.get("initialized").and_then(|x| x.as_bool()) == Some(true)
            && v.get("mediaServerType").and_then(|x| x.as_i64()) == Some(2)
    }

    pub async fn sign_in_with_jellyfin(
        &self,
        jf: &JellyfinClient,
        seerr_address: &str,
        username: &str,
        password: &str,
    ) -> HuefinResult<SeerrSessionState> {
        let base = seerr_address.trim().trim_end_matches('/').to_string();
        let url = format!("{base}/api/v1/auth/jellyfin");
        let resp = self
            .http
            .post(&url)
            .json(&json!({
                "username": username.trim(),
                "password": password,
                "hostname": jf.base_url,
            }))
            .send()
            .await?;

        let status = resp.status();
        if !status.is_success() {
            return Err(HuefinError::from_status(status.as_u16()));
        }

        let cookie = resp
            .headers()
            .get_all(reqwest::header::SET_COOKIE)
            .iter()
            .filter_map(|v| v.to_str().ok())
            .find_map(|raw| raw.split(';').next().map(ToString::to_string));

        let user: SeerrUser = resp.json().await.unwrap_or_default();
        {
            let mut st = self.state.write().await;
            st.address = Some(base.clone());
            st.session_cookie = cookie.clone();
            st.user = Some(user);
        }
        self.save_prefs_to_jellyfin(jf).await?;
        Ok(self.snapshot().await)
    }

    pub async fn sign_out(&self, jf: &JellyfinClient) -> HuefinResult<()> {
        if let Some((base, cookie)) = self.creds().await {
            let _ = self
                .http
                .post(format!("{base}/api/v1/auth/logout"))
                .header("Cookie", cookie)
                .send()
                .await;
        }
        self.clear().await;
        self.save_prefs_to_jellyfin(jf).await
    }

    pub async fn me(&self) -> HuefinResult<SeerrUser> {
        self.request_json(Method::GET, "auth/me", None).await
    }

    pub async fn search(&self, query: &str) -> HuefinResult<Vec<SeerrResult>> {
        let enc = url::form_urlencoded::byte_serialize(query.trim().as_bytes()).collect::<String>();
        let page: SeerrSearchPage = self
            .request_json(Method::GET, &format!("search?query={enc}&page=1"), None)
            .await?;
        Ok(page
            .results
            .into_iter()
            .filter(|r| matches!(r.media_type.as_deref(), Some("movie" | "tv")))
            .collect())
    }

    pub async fn trending(&self) -> HuefinResult<Vec<SeerrResult>> {
        let page: SeerrSearchPage = self
            .request_json(Method::GET, "discover/trending?page=1", None)
            .await?;
        Ok(page
            .results
            .into_iter()
            .filter(|r| matches!(r.media_type.as_deref(), Some("movie" | "tv")))
            .collect())
    }

    pub async fn request_media(&self, media_type: &str, media_id: i64) -> HuefinResult<Value> {
        let body = if media_type == "tv" {
            json!({ "mediaType": "tv", "mediaId": media_id, "seasons": "all" })
        } else {
            json!({ "mediaType": "movie", "mediaId": media_id })
        };
        self.request_json(Method::POST, "request", Some(body)).await
    }

    pub async fn requests(&self) -> HuefinResult<Vec<SeerrRequestItem>> {
        let page: SeerrRequestsPage = self
            .request_json(
                Method::GET,
                "request?take=40&skip=0&sort=added&filter=all",
                None,
            )
            .await?;
        Ok(page.results)
    }

    pub async fn details(&self, media_type: &str, tmdb_id: i64) -> HuefinResult<SeerrResult> {
        let kind = if media_type == "tv" { "tv" } else { "movie" };
        self.request_json(Method::GET, &format!("{kind}/{tmdb_id}"), None)
            .await
    }

    pub async fn approve(&self, request_id: i64) -> HuefinResult<Value> {
        self.request_json(Method::POST, &format!("request/{request_id}/approve"), None)
            .await
    }

    pub async fn decline(&self, request_id: i64) -> HuefinResult<Value> {
        self.request_json(Method::POST, &format!("request/{request_id}/decline"), None)
            .await
    }

    async fn creds(&self) -> Option<(String, String)> {
        let st = self.state.read().await;
        Some((st.address.clone()?, st.session_cookie.clone()?))
    }

    async fn request_json<T: serde::de::DeserializeOwned>(
        &self,
        method: Method,
        path: &str,
        body: Option<Value>,
    ) -> HuefinResult<T> {
        let (base, cookie) = self.creds().await.ok_or(HuefinError::Unauthorized)?;
        let url = format!("{base}/api/v1/{}", path.trim_start_matches('/'));
        let mut req = self
            .http
            .request(method, &url)
            .header("Cookie", cookie)
            .header("Accept", "application/json")
            .header("User-Agent", client_name());
        if let Some(b) = body {
            req = req.json(&b);
        }
        let resp = req.send().await?;
        let status = resp.status();
        if !status.is_success() {
            return Err(HuefinError::from_status(status.as_u16()));
        }
        Ok(resp.json().await?)
    }

    async fn load_prefs_obj(&self, jf: &JellyfinClient, user_id: &str) -> Option<Value> {
        let raw = jf
            .send_raw(
                &format!("DisplayPreferences/{PREFS_ID}"),
                &[("userId", Some(user_id)), ("client", Some(PREFS_CLIENT))],
                Method::GET,
                None,
                None,
            )
            .await
            .ok()?;
        serde_json::from_str(&raw).ok()
    }

    async fn save_prefs_to_jellyfin(&self, jf: &JellyfinClient) -> HuefinResult<()> {
        let Some(uid) = jf.user_id.as_deref() else {
            return Ok(());
        };
        let st = self.state.read().await.clone();
        let mut obj = self
            .load_prefs_obj(jf, uid)
            .await
            .and_then(|v| v.as_object().cloned())
            .unwrap_or_else(|| {
                json!({
                    "Id": PREFS_ID,
                    "Client": PREFS_CLIENT,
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
            PREFIX_ADDRESS.into(),
            json!(st.address.as_deref().unwrap_or("")),
        );
        custom.insert(
            PREFIX_SESSION.into(),
            json!(st.session_cookie.as_deref().unwrap_or("")),
        );
        obj.insert("CustomPrefs".into(), Value::Object(custom));

        let mut map = BTreeMap::new();
        map.insert("userId", Some(uid));
        map.insert("client", Some(PREFS_CLIENT));
        let query: Vec<(&str, Option<&str>)> = map.into_iter().collect();
        jf.send_raw(
            &format!("DisplayPreferences/{PREFS_ID}"),
            &query,
            Method::POST,
            Some(Value::Object(obj)),
            None,
        )
        .await?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn checks_seerr_manage_permission_bits() {
        let admin = SeerrUser {
            permissions: Some(2),
            ..Default::default()
        };
        let manager = SeerrUser {
            permissions: Some(16),
            ..Default::default()
        };
        let viewer = SeerrUser {
            permissions: Some(32),
            ..Default::default()
        };
        assert!(admin.can_manage());
        assert!(manager.can_manage());
        assert!(!viewer.can_manage());
    }
}
