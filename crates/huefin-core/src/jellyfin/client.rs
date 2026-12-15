use std::collections::BTreeMap;
use std::time::{Duration, Instant};

use chrono::Utc;
use reqwest::{Client, Method};
use serde::de::DeserializeOwned;
use serde_json::{Value, json};
use url::Url;

use crate::error::{HuefinError, HuefinResult};
use crate::jellyfin::models::*;

pub const LIST_FIELDS: &str = "PrimaryImageAspectRatio,Overview,Genres";
pub const SEARCH_TYPES: &str =
    "Movie,Series,Episode,BoxSet,MusicArtist,MusicAlbum,Audio,Book,AudioBook,TvChannel,Playlist";
pub const LIVE_SEGMENT_LENGTH: i32 = 2;
pub const LIVE_MIN_SEGMENTS: i32 = 4;

pub fn client_name() -> &'static str {
    if cfg!(windows) {
        "Huefin for Windows"
    } else {
        "Huefin for Linux"
    }
}

pub fn app_version() -> &'static str {
    option_env!("HUEFIN_VERSION").unwrap_or(env!("CARGO_PKG_VERSION"))
}

pub fn sanitized_device_name() -> String {
    let raw = std::env::var("COMPUTERNAME")
        .or_else(|_| std::env::var("HOSTNAME"))
        .unwrap_or_else(|_| {
            if cfg!(windows) {
                "Windows PC".into()
            } else {
                "Linux PC".into()
            }
        });
    let filtered: String = raw
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == ' ' || *c == '-')
        .collect();
    if filtered.trim().is_empty() {
        if cfg!(windows) {
            "Windows PC".into()
        } else {
            "Linux PC".into()
        }
    } else {
        filtered
    }
}

#[derive(Debug, Clone)]
pub struct JellyfinClient {
    pub base_url: String,
    pub access_token: Option<String>,
    pub user_id: Option<String>,
    pub device_id: String,
    pub device_name: String,
    pub screen_scale: f64,
    pub http: Client,
}

impl JellyfinClient {
    pub fn build_http() -> Client {
        Client::builder()
            .connect_timeout(Duration::from_secs(15))
            .timeout(Duration::from_secs(30))
            .build()
            .unwrap_or_else(|_| Client::new())
    }

    pub fn new(
        base_url: impl Into<String>,
        access_token: Option<String>,
        user_id: Option<String>,
        device_id: impl Into<String>,
        screen_scale: f64,
    ) -> Self {
        Self {
            base_url: base_url.into(),
            access_token,
            user_id,
            device_id: device_id.into(),
            device_name: sanitized_device_name(),
            screen_scale: screen_scale.clamp(1.0, 3.0),
            http: Self::build_http(),
        }
    }

    pub fn auth_header(&self) -> String {
        let mut h = format!(
            "MediaBrowser Client=\"{}\", Device=\"{}\", DeviceId=\"{}\", Version=\"{}\"",
            client_name(),
            self.device_name,
            self.device_id,
            app_version()
        );
        if let Some(tok) = &self.access_token {
            h.push_str(&format!(", Token=\"{tok}\""));
        }
        h
    }

    pub fn url(&self, path: &str, query: &[(&str, Option<&str>)]) -> HuefinResult<String> {
        let joined = format!(
            "{}/{}",
            self.base_url.trim_end_matches('/'),
            path.trim_start_matches('/')
        );
        let mut u = Url::parse(&joined)?;
        {
            let mut sorted: BTreeMap<&str, &str> = BTreeMap::new();
            for (k, v) in query {
                if let Some(val) = v {
                    sorted.insert(k, val);
                }
            }
            if !sorted.is_empty() {
                let mut pairs = u.query_pairs_mut();
                for (k, v) in sorted {
                    pairs.append_pair(k, v);
                }
            }
        }
        Ok(u.to_string())
    }

    pub async fn send_raw(
        &self,
        path: &str,
        query: &[(&str, Option<&str>)],
        method: Method,
        body: Option<Value>,
        timeout_override: Option<Duration>,
    ) -> HuefinResult<String> {
        let full_url = self.url(path, query)?;
        let mut req = self
            .http
            .request(method.clone(), &full_url)
            .header("Authorization", self.auth_header())
            .header("Accept", "application/json");
        if let Some(t) = timeout_override {
            req = req.timeout(t);
        }
        if let Some(b) = body {
            req = req.json(&b);
        } else if method == Method::POST {
            req = req.body("");
        }
        let resp = req.send().await?;
        let status = resp.status();
        if !status.is_success() {
            return Err(HuefinError::from_status(status.as_u16()));
        }
        Ok(resp.text().await.unwrap_or_default())
    }

    pub async fn get<T: DeserializeOwned>(
        &self,
        path: &str,
        query: &[(&str, Option<&str>)],
    ) -> HuefinResult<T> {
        let text = self.send_raw(path, query, Method::GET, None, None).await?;
        Ok(serde_json::from_str(&text)?)
    }

    pub async fn post<T: DeserializeOwned>(
        &self,
        path: &str,
        query: &[(&str, Option<&str>)],
        body: Option<Value>,
    ) -> HuefinResult<T> {
        let text = self.send_raw(path, query, Method::POST, body, None).await?;
        Ok(serde_json::from_str(&text)?)
    }

    pub async fn measure_speed(&self, bytes: usize) -> HuefinResult<f64> {
        let size_s = bytes.to_string();
        let u = self.url("Playback/BitrateTest", &[("size", Some(&size_s))])?;
        let start = Instant::now();
        let resp = self
            .http
            .get(&u)
            .header("Authorization", self.auth_header())
            .header("Cache-Control", "no-cache")
            .send()
            .await?;
        if !resp.status().is_success() {
            return Err(HuefinError::from_status(resp.status().as_u16()));
        }
        let body = resp.bytes().await?;
        if body.is_empty() {
            return Err(HuefinError::Message("Empty bitrate test payload".into()));
        }
        let secs = start.elapsed().as_secs_f64().max(0.001);
        Ok(body.len() as f64 * 8.0 / secs)
    }

    // Server & Auth
    pub async fn public_info(&self) -> HuefinResult<PublicSystemInfo> {
        self.get("System/Info/Public", &[]).await
    }

    pub async fn local_address(&self) -> Option<String> {
        self.get::<SystemInfo>("System/Info", &[])
            .await
            .ok()
            .and_then(|s| s.local_address)
    }

    pub async fn authenticate(&self, username: &str, password: &str) -> HuefinResult<AuthResult> {
        self.post(
            "Users/AuthenticateByName",
            &[],
            Some(json!({ "Username": username, "Pw": password })),
        )
        .await
    }

    pub async fn quick_connect_enabled(&self) -> bool {
        self.send_raw("QuickConnect/Enabled", &[], Method::GET, None, None)
            .await
            .map(|s| s.trim() == "true")
            .unwrap_or(false)
    }

    pub async fn quick_connect_initiate(&self) -> HuefinResult<QuickConnectState> {
        self.post("QuickConnect/Initiate", &[], None).await
    }

    pub async fn quick_connect_state(&self, secret: &str) -> HuefinResult<QuickConnectState> {
        self.get("QuickConnect/Connect", &[("secret", Some(secret))])
            .await
    }

    pub async fn quick_connect_authenticate(&self, secret: &str) -> HuefinResult<AuthResult> {
        self.post(
            "Users/AuthenticateWithQuickConnect",
            &[],
            Some(json!({ "Secret": secret })),
        )
        .await
    }

    pub async fn quick_connect_authorize(&self, code: &str) -> HuefinResult<()> {
        let uid = self.user_id.as_deref();
        self.send_raw(
            "QuickConnect/Authorize",
            &[("code", Some(code)), ("userId", uid)],
            Method::POST,
            None,
            None,
        )
        .await?;
        Ok(())
    }

    pub async fn logout(&self) -> HuefinResult<()> {
        self.send_raw("Sessions/Logout", &[], Method::POST, None, None)
            .await?;
        Ok(())
    }

    // Library & Browsing
    pub async fn user_views(&self) -> HuefinResult<Vec<BaseItem>> {
        let res: ItemsResult = self
            .get("UserViews", &[("userId", self.user_id.as_deref())])
            .await?;
        Ok(res.items)
    }

    pub async fn resume(&self) -> HuefinResult<Vec<BaseItem>> {
        let res: ItemsResult = self
            .get(
                "UserItems/Resume",
                &[
                    ("userId", self.user_id.as_deref()),
                    ("limit", Some("20")),
                    ("mediaTypes", Some("Video")),
                    ("fields", Some(LIST_FIELDS)),
                    ("enableImageTypes", Some("Primary,Backdrop,Thumb,Logo")),
                ],
            )
            .await?;
        Ok(res.items)
    }

    pub async fn next_up(&self, series_id: Option<&str>) -> HuefinResult<Vec<BaseItem>> {
        let res: ItemsResult = self
            .get(
                "Shows/NextUp",
                &[
                    ("userId", self.user_id.as_deref()),
                    ("limit", Some("20")),
                    ("seriesId", series_id),
                    ("fields", Some(LIST_FIELDS)),
                ],
            )
            .await?;
        Ok(res.items)
    }

    pub async fn latest(&self, parent_id: &str) -> HuefinResult<Vec<BaseItem>> {
        self.get(
            "Items/Latest",
            &[
                ("userId", self.user_id.as_deref()),
                ("parentId", Some(parent_id)),
                ("limit", Some("24")),
                ("fields", Some(LIST_FIELDS)),
            ],
        )
        .await
    }

    #[allow(clippy::too_many_arguments)]
    pub async fn items(
        &self,
        parent_id: Option<&str>,
        types: Option<&str>,
        recursive: bool,
        sort_by: &str,
        sort_order: &str,
        start: i32,
        limit: i32,
        filters: Option<&str>,
        genres: Option<&str>,
    ) -> HuefinResult<ItemsResult> {
        let rec_s = recursive.to_string();
        let start_s = start.to_string();
        let limit_s = limit.to_string();
        self.get(
            "Items",
            &[
                ("userId", self.user_id.as_deref()),
                ("parentId", parent_id),
                ("includeItemTypes", types),
                ("recursive", Some(&rec_s)),
                ("sortBy", Some(sort_by)),
                ("sortOrder", Some(sort_order)),
                ("startIndex", Some(&start_s)),
                ("limit", Some(&limit_s)),
                ("fields", Some(LIST_FIELDS)),
                ("enableImageTypes", Some("Primary,Backdrop,Thumb")),
                ("filters", filters),
                ("genres", genres),
            ],
        )
        .await
    }

    pub async fn browse(&self, mut params: BTreeMap<String, String>) -> HuefinResult<ItemsResult> {
        if let Some(uid) = &self.user_id {
            params.insert("userId".into(), uid.clone());
        }
        params
            .entry("fields".into())
            .or_insert_with(|| LIST_FIELDS.into());
        let borrowed: Vec<(&str, Option<&str>)> = params
            .iter()
            .map(|(k, v)| (k.as_str(), Some(v.as_str())))
            .collect();
        self.get("Items", &borrowed).await
    }

    pub async fn genres(&self, parent_id: Option<&str>) -> Vec<String> {
        self.get::<ItemsResult>(
            "Genres",
            &[
                ("userId", self.user_id.as_deref()),
                ("parentId", parent_id),
                ("sortBy", Some("SortName")),
            ],
        )
        .await
        .map(|r| r.items.into_iter().filter_map(|i| i.name).collect())
        .unwrap_or_default()
    }

    pub async fn set_favorite(&self, item_id: &str, on: bool) -> bool {
        let path = format!("UserFavoriteItems/{item_id}");
        self.send_raw(
            &path,
            &[("userId", self.user_id.as_deref())],
            if on { Method::POST } else { Method::DELETE },
            None,
            None,
        )
        .await
        .is_ok()
    }

    pub async fn mark_played(&self, item_id: &str, played: bool) {
        let path = format!("UserPlayedItems/{item_id}");
        let _ = self
            .send_raw(
                &path,
                &[("userId", self.user_id.as_deref())],
                if played { Method::POST } else { Method::DELETE },
                None,
                None,
            )
            .await;
    }

    pub async fn favorites(&self) -> Vec<BaseItem> {
        let mut p = BTreeMap::new();
        p.insert("filters".into(), "IsFavorite".into());
        p.insert("includeItemTypes".into(), "Movie,Series".into());
        p.insert("recursive".into(), "true".into());
        p.insert("sortBy".into(), "DateCreated".into());
        p.insert("sortOrder".into(), "Descending".into());
        p.insert("limit".into(), "40".into());
        p.insert("enableImageTypes".into(), "Primary,Backdrop,Thumb".into());
        self.browse(p).await.map(|r| r.items).unwrap_or_default()
    }

    pub async fn collections(&self) -> Vec<BaseItem> {
        let mut p = BTreeMap::new();
        p.insert("includeItemTypes".into(), "BoxSet".into());
        p.insert("recursive".into(), "true".into());
        p.insert("sortBy".into(), "SortName".into());
        p.insert("limit".into(), "60".into());
        self.browse(p).await.map(|r| r.items).unwrap_or_default()
    }

    pub async fn search(&self, term: &str) -> HuefinResult<Vec<BaseItem>> {
        let mut p = BTreeMap::new();
        p.insert("searchTerm".into(), term.into());
        p.insert("recursive".into(), "true".into());
        p.insert("includeItemTypes".into(), SEARCH_TYPES.into());
        p.insert("limit".into(), "120".into());
        p.insert("enableImageTypes".into(), "Primary,Backdrop,Thumb".into());
        Ok(self.browse(p).await?.items)
    }

    pub async fn special_features(&self, item_id: &str) -> Vec<BaseItem> {
        let path = format!("Items/{item_id}/SpecialFeatures");
        self.get::<Vec<BaseItem>>(&path, &[("userId", self.user_id.as_deref())])
            .await
            .unwrap_or_default()
    }

    pub async fn additional_parts(&self, item_id: &str) -> Vec<BaseItem> {
        let path = format!("Videos/{item_id}/AdditionalParts");
        self.get::<ItemsResult>(&path, &[("userId", self.user_id.as_deref())])
            .await
            .map(|r| r.items)
            .unwrap_or_default()
    }

    pub async fn similar(&self, item_id: &str) -> Vec<BaseItem> {
        let path = format!("Items/{item_id}/Similar");
        self.get::<ItemsResult>(
            &path,
            &[
                ("userId", self.user_id.as_deref()),
                ("limit", Some("16")),
                ("fields", Some(LIST_FIELDS)),
            ],
        )
        .await
        .map(|r| r.items)
        .unwrap_or_default()
    }

    pub async fn item(&self, id: &str) -> HuefinResult<BaseItem> {
        self.get(
            &format!("Items/{id}"),
            &[("userId", self.user_id.as_deref())],
        )
        .await
    }

    pub async fn seasons(&self, series_id: &str) -> HuefinResult<Vec<BaseItem>> {
        let res: ItemsResult = self
            .get(
                &format!("Shows/{series_id}/Seasons"),
                &[("userId", self.user_id.as_deref())],
            )
            .await?;
        Ok(res.items)
    }

    pub async fn episodes(&self, series_id: &str, season_id: &str) -> HuefinResult<Vec<BaseItem>> {
        let fields = format!("{LIST_FIELDS},MediaSources");
        let res: ItemsResult = self
            .get(
                &format!("Shows/{series_id}/Episodes"),
                &[
                    ("userId", self.user_id.as_deref()),
                    ("seasonId", Some(season_id)),
                    ("fields", Some(&fields)),
                    ("enableUserData", Some("true")),
                ],
            )
            .await?;
        Ok(res.items)
    }

    pub async fn episode_after(&self, ep: &BaseItem) -> Option<BaseItem> {
        let sid = ep.series_id.as_deref()?;
        let res: ItemsResult = self
            .get(
                &format!("Shows/{sid}/Episodes"),
                &[
                    ("userId", self.user_id.as_deref()),
                    ("startItemId", Some(&ep.id)),
                    ("limit", Some("2")),
                    ("Fields", Some(LIST_FIELDS)),
                    ("EnableUserData", Some("true")),
                ],
            )
            .await
            .ok()?;
        res.items.into_iter().find(|i| i.id != ep.id)
    }

    /// The episode before `ep` in its show (across seasons), or None for the first one.
    pub async fn episode_before(&self, ep: &BaseItem) -> Option<BaseItem> {
        let sid = ep.series_id.as_deref()?;
        let res: ItemsResult = self
            .get(
                &format!("Shows/{sid}/Episodes"),
                &[
                    ("userId", self.user_id.as_deref()),
                    ("Fields", Some(LIST_FIELDS)),
                    ("EnableUserData", Some("true")),
                ],
            )
            .await
            .ok()?;
        let i = res.items.iter().position(|i| i.id == ep.id)?;
        if i == 0 {
            None
        } else {
            res.items.into_iter().nth(i - 1)
        }
    }

    // Music & Audio
    pub async fn album_tracks(&self, album_id: &str) -> HuefinResult<Vec<BaseItem>> {
        let mut p = BTreeMap::new();
        p.insert("parentId".into(), album_id.into());
        p.insert("includeItemTypes".into(), "Audio".into());
        p.insert(
            "sortBy".into(),
            "ParentIndexNumber,IndexNumber,SortName".into(),
        );
        Ok(self.browse(p).await?.items)
    }

    pub async fn artist_albums(&self, artist_id: &str) -> HuefinResult<Vec<BaseItem>> {
        let mut p = BTreeMap::new();
        p.insert("artistIds".into(), artist_id.into());
        p.insert("includeItemTypes".into(), "MusicAlbum".into());
        p.insert("recursive".into(), "true".into());
        p.insert("sortBy".into(), "ProductionYear,SortName".into());
        p.insert("sortOrder".into(), "Descending".into());
        Ok(self.browse(p).await?.items)
    }

    pub async fn instant_mix(&self, item_id: &str, limit: i32) -> HuefinResult<Vec<BaseItem>> {
        let lim_s = limit.to_string();
        let res: ItemsResult = self
            .get(
                &format!("Items/{item_id}/InstantMix"),
                &[
                    ("userId", self.user_id.as_deref()),
                    ("limit", Some(&lim_s)),
                    ("fields", Some(LIST_FIELDS)),
                ],
            )
            .await?;
        Ok(res.items)
    }

    pub async fn music_genres(&self, parent_id: Option<&str>) -> HuefinResult<Vec<BaseItem>> {
        let res: ItemsResult = self
            .get(
                "MusicGenres",
                &[
                    ("userId", self.user_id.as_deref()),
                    ("parentId", parent_id),
                    ("sortBy", Some("SortName")),
                ],
            )
            .await?;
        Ok(res.items)
    }

    pub async fn songs(
        &self,
        parent_id: Option<&str>,
        sort_by: &str,
        sort_order: &str,
        filters: Option<&str>,
        genre_ids: Option<&str>,
        limit: i32,
    ) -> Vec<BaseItem> {
        let mut p = BTreeMap::new();
        if let Some(pid) = parent_id {
            p.insert("parentId".into(), pid.into());
        }
        p.insert("includeItemTypes".into(), "Audio".into());
        p.insert("recursive".into(), "true".into());
        p.insert("sortBy".into(), sort_by.into());
        p.insert("sortOrder".into(), sort_order.into());
        if let Some(f) = filters {
            p.insert("filters".into(), f.into());
        }
        if let Some(g) = genre_ids {
            p.insert("genreIds".into(), g.into());
        }
        p.insert("limit".into(), limit.to_string());
        self.browse(p).await.map(|r| r.items).unwrap_or_default()
    }

    pub async fn album_artists(&self, parent_id: &str, start: i32) -> HuefinResult<ItemsResult> {
        let start_s = start.to_string();
        self.get(
            "Artists/AlbumArtists",
            &[
                ("userId", self.user_id.as_deref()),
                ("parentId", Some(parent_id)),
                ("sortBy", Some("SortName")),
                ("startIndex", Some(&start_s)),
                ("limit", Some("100")),
                ("fields", Some("PrimaryImageAspectRatio")),
            ],
        )
        .await
    }

    pub async fn playlist_items(&self, playlist_id: &str) -> HuefinResult<Vec<BaseItem>> {
        let res: ItemsResult = self
            .get(
                &format!("Playlists/{playlist_id}/Items"),
                &[
                    ("userId", self.user_id.as_deref()),
                    ("fields", Some(LIST_FIELDS)),
                ],
            )
            .await?;
        Ok(res.items)
    }

    pub fn audio_url(&self, item_id: &str) -> HuefinResult<String> {
        self.url(
            &format!("Audio/{item_id}/universal"),
            &[
                ("userId", self.user_id.as_deref()),
                ("deviceId", Some(&self.device_id)),
                ("ApiKey", self.access_token.as_deref()),
                ("maxStreamingBitrate", Some("320000000")),
                (
                    "container",
                    Some("opus,webm,mp3,aac,m4a,m4b,mp4,flac,alac,ogg,oga,wav,aiff,aif,wma,ape,wv,dsf,dff,mka"),
                ),
                ("transcodingContainer", Some("flac")),
                ("audioCodec", Some("flac")),
                ("transcodingProtocol", Some("http")),
            ],
        )
    }

    // Live TV
    pub async fn live_channels(&self) -> HuefinResult<Vec<BaseItem>> {
        let res: ItemsResult = self
            .get(
                "LiveTv/Channels",
                &[
                    ("userId", self.user_id.as_deref()),
                    ("addCurrentProgram", Some("true")),
                    ("enableImageTypes", Some("Primary,Thumb")),
                    ("fields", Some("PrimaryImageAspectRatio,ChannelInfo")),
                    ("limit", Some("1000")),
                ],
            )
            .await?;
        Ok(res.items)
    }

    pub async fn live_guide(&self, hours: f64) -> HuefinResult<BTreeMap<String, Vec<ProgramInfo>>> {
        let now = Utc::now();
        let end = now + chrono::Duration::seconds((hours * 3600.0) as i64);
        let min_s = now.to_rfc3339();
        let max_s = end.to_rfc3339();
        let res: ProgramsResult = self
            .get(
                "LiveTv/Programs",
                &[
                    ("userId", self.user_id.as_deref()),
                    ("minEndDate", Some(&min_s)),
                    ("maxStartDate", Some(&max_s)),
                    ("sortBy", Some("StartDate")),
                    ("limit", Some("3000")),
                    ("enableImages", Some("false")),
                ],
            )
            .await?;
        let mut grouped: BTreeMap<String, Vec<ProgramInfo>> = BTreeMap::new();
        for p in res.items {
            let cid = p.channel_id.clone().unwrap_or_default();
            grouped.entry(cid).or_default().push(p);
        }
        Ok(grouped)
    }

    pub async fn close_live_stream(&self, live_stream_id: &str) {
        let _ = self
            .send_raw(
                "LiveTv/LiveStreams/Close",
                &[("liveStreamId", Some(live_stream_id))],
                Method::POST,
                None,
                None,
            )
            .await;
    }

    // Playback & Reporting
    pub fn device_profile(max_bitrate: i32) -> Value {
        let sub_formats = [
            "srt", "subrip", "ass", "ssa", "vtt", "webvtt", "pgssub", "dvdsub", "dvbsub",
            "mov_text", "ttml",
        ];
        let sub_profiles: Vec<Value> = sub_formats
            .iter()
            .map(|fmt| json!({ "Format": fmt, "Method": "Embed" }))
            .collect();
        json!({
            "Name": client_name(),
            "MaxStreamingBitrate": max_bitrate,
            "MaxStaticBitrate": 400_000_000i64,
            "DirectPlayProfiles": [
                { "Type": "Video" },
                { "Type": "Audio" }
            ],
            "TranscodingProfiles": [
                {
                    "Container": "ts",
                    "Type": "Video",
                    "VideoCodec": "h264,hevc",
                    "AudioCodec": "aac,ac3,eac3,mp3",
                    "Protocol": "hls",
                    "Context": "Streaming",
                    "MaxAudioChannels": "6",
                    "BreakOnNonKeyFrames": false
                },
                {
                    "Container": "mp3",
                    "Type": "Audio",
                    "AudioCodec": "mp3",
                    "Protocol": "http",
                    "Context": "Streaming"
                }
            ],
            "SubtitleProfiles": sub_profiles,
            "CodecProfiles": [],
            "ContainerProfiles": [],
            "DirectPlayOptions": {}
        })
    }

    #[allow(clippy::too_many_arguments)]
    pub async fn playback_info(
        &self,
        item_id: &str,
        max_bitrate: i32,
        start_ticks: i64,
        audio_stream_index: Option<i32>,
        subtitle_stream_index: Option<i32>,
        media_source_id: Option<&str>,
        enable_direct_play: bool,
    ) -> HuefinResult<PlaybackInfoResponse> {
        let mut body = serde_json::Map::new();
        body.insert(
            "UserId".into(),
            json!(self.user_id.as_deref().unwrap_or("")),
        );
        body.insert("DeviceProfile".into(), Self::device_profile(max_bitrate));
        body.insert("MaxStreamingBitrate".into(), json!(max_bitrate));
        body.insert("StartTimeTicks".into(), json!(start_ticks));
        body.insert("EnableDirectPlay".into(), json!(enable_direct_play));
        body.insert("EnableDirectStream".into(), json!(true));
        body.insert("EnableTranscoding".into(), json!(true));
        body.insert("AllowVideoStreamCopy".into(), json!(true));
        body.insert("AllowAudioStreamCopy".into(), json!(true));
        body.insert("AutoOpenLiveStream".into(), json!(true));
        if let Some(a) = audio_stream_index {
            body.insert("AudioStreamIndex".into(), json!(a));
        }
        if let Some(s) = subtitle_stream_index {
            body.insert("SubtitleStreamIndex".into(), json!(s));
        }
        if let Some(m) = media_source_id {
            body.insert("MediaSourceId".into(), json!(m));
        }
        let max_s = max_bitrate.to_string();
        let ticks_s = start_ticks.to_string();
        let audio_s = audio_stream_index.map(|v| v.to_string());
        let sub_s = subtitle_stream_index.map(|v| v.to_string());
        self.post(
            &format!("Items/{item_id}/PlaybackInfo"),
            &[
                ("userId", self.user_id.as_deref()),
                ("maxStreamingBitrate", Some(&max_s)),
                ("startTimeTicks", Some(&ticks_s)),
                ("audioStreamIndex", audio_s.as_deref()),
                ("subtitleStreamIndex", sub_s.as_deref()),
                ("mediaSourceId", media_source_id),
            ],
            Some(Value::Object(body)),
        )
        .await
    }

    pub fn direct_play_url(
        &self,
        item_id: &str,
        media_source_id: &str,
        container: Option<&str>,
    ) -> HuefinResult<String> {
        let ext = container
            .and_then(|c| c.split(',').next())
            .filter(|s| !s.is_empty())
            .unwrap_or("mp4");
        self.url(
            &format!("Videos/{item_id}/stream.{ext}"),
            &[
                ("static", Some("true")),
                ("mediaSourceId", Some(media_source_id)),
                ("deviceId", Some(&self.device_id)),
                ("ApiKey", self.access_token.as_deref()),
            ],
        )
    }

    pub fn original_download_url(&self, item_id: &str) -> HuefinResult<String> {
        self.url(
            &format!("Items/{item_id}/Download"),
            &[("ApiKey", self.access_token.as_deref())],
        )
    }

    pub fn live_hls_url(
        &self,
        channel_id: &str,
        media_source_id: &str,
        live_stream_id: Option<&str>,
        play_session_id: Option<&str>,
        max_bitrate: i32,
        hevc: bool,
    ) -> HuefinResult<String> {
        let seg_len = LIVE_SEGMENT_LENGTH.to_string();
        let min_seg = LIVE_MIN_SEGMENTS.to_string();
        let max_s = max_bitrate.to_string();
        self.url(
            &format!("Videos/{channel_id}/master.m3u8"),
            &[
                ("MediaSourceId", Some(media_source_id)),
                ("LiveStreamId", live_stream_id),
                ("PlaySessionId", play_session_id),
                ("DeviceId", Some(&self.device_id)),
                ("VideoCodec", Some(if hevc { "h264,hevc" } else { "h264" })),
                ("AudioCodec", Some("aac,eac3,ac3,mp3")),
                ("SegmentContainer", Some("ts")),
                ("SegmentLength", Some(&seg_len)),
                ("MinSegments", Some(&min_seg)),
                ("BreakOnNonKeyFrames", Some("false")),
                ("TranscodingMaxAudioChannels", Some("6")),
                ("MaxStreamingBitrate", Some(&max_s)),
                ("AllowVideoStreamCopy", Some("true")),
                ("AllowAudioStreamCopy", Some("true")),
                ("RequireAvc", Some("false")),
                ("ApiKey", self.access_token.as_deref()),
            ],
        )
    }

    pub fn absolute_url(&self, server_relative: &str, live: bool) -> String {
        let mut path = removing_subtitle_burn_in(server_relative);
        if live {
            path = tuning_live(&path);
        }
        let mut full = format!(
            "{}{}",
            self.base_url.trim_end_matches('/'),
            if path.starts_with('/') {
                path
            } else {
                format!("/{path}")
            }
        );
        let lower = full.to_ascii_lowercase();
        if !lower.contains("api_key=")
            && !lower.contains("apikey=")
            && let Some(tok) = &self.access_token
        {
            full.push(if full.contains('?') { '&' } else { '?' });
            full.push_str(&format!("ApiKey={tok}"));
        }
        full
    }

    pub async fn report_playback(&self, path: &str, body: Value) {
        let _ = self
            .send_raw(path, &[], Method::POST, Some(body), None)
            .await;
    }

    pub async fn stop_encoding(&self, play_session_id: &str) {
        let _ = self
            .send_raw(
                "Videos/ActiveEncodings",
                &[
                    ("deviceId", Some(&self.device_id)),
                    ("playSessionId", Some(play_session_id)),
                ],
                Method::DELETE,
                None,
                None,
            )
            .await;
    }

    pub async fn update_user_data(&self, item_id: &str, position_ticks: i64, played: bool) -> bool {
        let body = json!({
            "PlaybackPositionTicks": position_ticks,
            "Played": played,
            "LastPlayedDate": Utc::now().to_rfc3339(),
        });
        if self
            .send_raw(
                &format!("UserItems/{item_id}/UserData"),
                &[("userId", self.user_id.as_deref())],
                Method::POST,
                Some(body),
                None,
            )
            .await
            .is_ok()
        {
            return true;
        }
        self.send_raw(
            "Sessions/Playing/Stopped",
            &[],
            Method::POST,
            Some(json!({
                "ItemId": item_id,
                "PositionTicks": position_ticks,
                "CanSeek": true,
            })),
            None,
        )
        .await
        .is_ok()
    }

    pub async fn lyrics(&self, item_id: &str) -> Option<Vec<LyricLine>> {
        let res: LyricsResult = self
            .get(&format!("Audio/{item_id}/Lyrics"), &[])
            .await
            .ok()?;
        let filtered: Vec<LyricLine> = res
            .lyrics
            .into_iter()
            .filter(|l| l.text.is_some() && !l.is_web_address())
            .collect();
        if filtered.is_empty() {
            None
        } else {
            Some(filtered)
        }
    }

    pub async fn media_segments(&self, item_id: &str) -> Vec<MediaSegment> {
        self.get::<MediaSegmentsResult>(&format!("MediaSegments/{item_id}"), &[])
            .await
            .map(|r| r.items)
            .unwrap_or_default()
    }

    pub async fn playback_extras(&self, item_id: &str) -> PlaybackExtras {
        let uid = self.user_id.as_deref().unwrap_or("");
        self.get(
            &format!("Users/{uid}/Items/{item_id}"),
            &[("Fields", Some("Chapters,Trickplay"))],
        )
        .await
        .unwrap_or_default()
    }

    pub fn trickplay_tile_url(
        &self,
        item_id: &str,
        width: i32,
        index: i32,
        media_source_id: &str,
    ) -> HuefinResult<String> {
        self.url(
            &format!("Videos/{item_id}/Trickplay/{width}/{index}.jpg"),
            &[
                ("mediaSourceId", Some(media_source_id)),
                ("ApiKey", self.access_token.as_deref()),
            ],
        )
    }

    pub async fn search_subtitles(
        &self,
        item_id: &str,
        language: &str,
    ) -> HuefinResult<Vec<RemoteSubtitleInfo>> {
        self.get(
            &format!("Items/{item_id}/RemoteSearch/Subtitles/{language}"),
            &[("isPerfectMatch", Some("false"))],
        )
        .await
    }

    pub async fn download_subtitle(&self, item_id: &str, subtitle_id: &str) -> HuefinResult<()> {
        self.send_raw(
            &format!("Items/{item_id}/RemoteSearch/Subtitles/{subtitle_id}"),
            &[],
            Method::POST,
            None,
            None,
        )
        .await?;
        Ok(())
    }

    // Images
    pub fn image_url(
        &self,
        item_id: &str,
        image_type: &str,
        max_width: i32,
        tag: Option<&str>,
    ) -> HuefinResult<String> {
        let scaled = ((max_width as f64) * self.screen_scale * 1.25).min(3840.0) as i32;
        let mw = scaled.max(64).to_string();
        self.url(
            &format!("Items/{item_id}/Images/{image_type}"),
            &[
                ("maxWidth", Some(&mw)),
                ("quality", Some("96")),
                ("tag", tag),
            ],
        )
    }

    pub fn poster_url(&self, item: &BaseItem, width: i32) -> HuefinResult<String> {
        if item.item_type.as_deref() == Some("Episode")
            && let Some(sid) = item.series_id.as_deref()
        {
            return self.image_url(
                sid,
                "Primary",
                width,
                item.series_primary_image_tag.as_deref(),
            );
        }
        self.image_url(&item.id, "Primary", width, item.image_tag("Primary"))
    }

    pub fn landscape_url(&self, item: &BaseItem, width: i32) -> HuefinResult<String> {
        if item.item_type.as_deref() == Some("Episode") {
            return self.image_url(&item.id, "Primary", width, item.image_tag("Primary"));
        }
        self.backdrop_url(item, width)
    }

    pub fn backdrop_url(&self, item: &BaseItem, width: i32) -> HuefinResult<String> {
        if let Some(tag) = item.backdrop_image_tags.as_ref().and_then(|v| v.first()) {
            return self.image_url(&item.id, "Backdrop/0", width, Some(tag));
        }
        if let (Some(pid), Some(ptag)) = (
            item.parent_backdrop_item_id.as_deref(),
            item.parent_backdrop_image_tags
                .as_ref()
                .and_then(|v| v.first()),
        ) {
            return self.image_url(pid, "Backdrop/0", width, Some(ptag));
        }
        if let Some(t) = item.image_tag("Thumb") {
            return self.image_url(&item.id, "Thumb", width, Some(t));
        }
        self.image_url(&item.id, "Primary", width, item.image_tag("Primary"))
    }

    pub fn logo_url(&self, item: &BaseItem) -> Option<String> {
        if let Some(t) = item.image_tag("Logo") {
            return self.image_url(&item.id, "Logo", 600, Some(t)).ok();
        }
        item.parent_logo_item_id.as_deref().and_then(|pid| {
            self.image_url(pid, "Logo", 600, item.parent_logo_image_tag.as_deref())
                .ok()
        })
    }

    pub fn album_art_url(&self, item: &BaseItem, width: i32) -> HuefinResult<String> {
        if let Some(t) = item.image_tag("Primary") {
            return self.image_url(&item.id, "Primary", width, Some(t));
        }
        if let Some(aid) = item.album_id.as_deref() {
            return self.image_url(
                aid,
                "Primary",
                width,
                item.album_primary_image_tag.as_deref(),
            );
        }
        self.image_url(&item.id, "Primary", width, None)
    }

    pub fn user_image_url(&self, id: &str) -> HuefinResult<String> {
        self.url(
            &format!("Users/{id}/Images/Primary"),
            &[("maxWidth", Some("600")), ("quality", Some("96"))],
        )
    }
}

fn split_query(path: &str) -> (&str, Vec<(String, String)>) {
    let Some(i) = path.find('?') else {
        return (path, Vec::new());
    };
    let (base, rest) = path.split_at(i);
    let items = rest[1..]
        .split('&')
        .filter(|s| !s.is_empty())
        .map(|part| match part.find('=') {
            Some(j) => (part[..j].to_string(), part[j + 1..].to_string()),
            None => (part.to_string(), String::new()),
        })
        .collect();
    (base, items)
}

fn join_query(base: &str, items: &[(String, String)]) -> String {
    if items.is_empty() {
        base.to_string()
    } else {
        let q: Vec<String> = items.iter().map(|(k, v)| format!("{k}={v}")).collect();
        format!("{base}?{}", q.join("&"))
    }
}

pub fn removing_subtitle_burn_in(path: &str) -> String {
    let (base, items) = split_query(path);
    let has_encode = items
        .iter()
        .any(|(k, v)| k.eq_ignore_ascii_case("SubtitleMethod") && v.eq_ignore_ascii_case("Encode"));
    if !has_encode {
        return path.to_string();
    }
    let kept: Vec<(String, String)> = items
        .into_iter()
        .filter(|(k, _)| {
            !k.eq_ignore_ascii_case("subtitlemethod")
                && !k.eq_ignore_ascii_case("subtitlestreamindex")
                && !k.eq_ignore_ascii_case("subtitlecodec")
        })
        .collect();
    join_query(base, &kept)
}

fn tuning_live(path: &str) -> String {
    let (base, items) = split_query(path);
    let mut kept: Vec<(String, String)> = items
        .into_iter()
        .filter(|(k, _)| {
            !k.eq_ignore_ascii_case("segmentlength")
                && !k.eq_ignore_ascii_case("minsegments")
                && !k.eq_ignore_ascii_case("breakonnonkeyframes")
        })
        .collect();
    kept.push(("SegmentLength".into(), LIVE_SEGMENT_LENGTH.to_string()));
    kept.push(("MinSegments".into(), LIVE_MIN_SEGMENTS.to_string()));
    kept.push(("BreakOnNonKeyFrames".into(), "false".into()));
    join_query(base, &kept)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn removes_subtitle_burn_in_params() {
        let out = removing_subtitle_burn_in(
            "/Videos/1/master.m3u8?VideoCodec=h264&SubtitleMethod=Encode&SubtitleStreamIndex=3&SubtitleCodec=srt",
        );
        assert_eq!(out, "/Videos/1/master.m3u8?VideoCodec=h264");
    }

    #[test]
    fn formats_auth_header_correctly() {
        let c = JellyfinClient::new(
            "https://jf.example.com",
            Some("tok123".into()),
            Some("u1".into()),
            "dev-1",
            1.0,
        );
        let h = c.auth_header();
        assert!(h.contains("DeviceId=\"dev-1\""));
        assert!(h.contains("Token=\"tok123\""));
    }
}
