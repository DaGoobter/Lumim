use std::collections::BTreeMap;

use chrono::{DateTime, NaiveDateTime, Utc};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct PublicSystemInfo {
    #[serde(alias = "ServerName")]
    pub server_name: Option<String>,
    #[serde(alias = "Version")]
    pub version: Option<String>,
    #[serde(alias = "Id")]
    pub id: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct SystemInfo {
    #[serde(alias = "LocalAddress")]
    pub local_address: Option<String>,
    #[serde(alias = "Id")]
    pub id: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct UserDto {
    #[serde(alias = "Id")]
    pub id: String,
    #[serde(alias = "Name")]
    pub name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct AuthResult {
    #[serde(alias = "User")]
    pub user: UserDto,
    #[serde(alias = "AccessToken")]
    pub access_token: String,
    #[serde(alias = "ServerId")]
    pub server_id: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct QuickConnectState {
    #[serde(alias = "Secret")]
    pub secret: String,
    #[serde(alias = "Code")]
    pub code: Option<String>,
    #[serde(alias = "Authenticated")]
    pub authenticated: Option<bool>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ItemsResult {
    #[serde(default, alias = "Items")]
    pub items: Vec<BaseItem>,
    #[serde(alias = "TotalRecordCount")]
    pub total_record_count: Option<i32>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct NameId {
    #[serde(alias = "Name")]
    pub name: Option<String>,
    #[serde(alias = "Id")]
    pub id: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ProgramsResult {
    #[serde(default, alias = "Items")]
    pub items: Vec<ProgramInfo>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct UserItemData {
    #[serde(alias = "PlaybackPositionTicks")]
    pub playback_position_ticks: Option<i64>,
    #[serde(alias = "Played")]
    pub played: Option<bool>,
    #[serde(alias = "PlayedPercentage")]
    pub played_percentage: Option<f64>,
    #[serde(alias = "IsFavorite")]
    pub is_favorite: Option<bool>,
    #[serde(alias = "UnplayedItemCount")]
    pub unplayed_item_count: Option<i32>,
    #[serde(alias = "PlayCount")]
    pub play_count: Option<i32>,
    #[serde(alias = "LastPlayedDate")]
    pub last_played_date: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct MediaStream {
    #[serde(rename = "type", alias = "Type")]
    pub stream_type: Option<String>,
    #[serde(alias = "Index")]
    pub index: Option<i32>,
    #[serde(alias = "Codec")]
    pub codec: Option<String>,
    #[serde(alias = "Profile")]
    pub profile: Option<String>,
    #[serde(alias = "DisplayTitle")]
    pub display_title: Option<String>,
    #[serde(alias = "Title")]
    pub title: Option<String>,
    #[serde(alias = "Language")]
    pub language: Option<String>,
    #[serde(alias = "Channels")]
    pub channels: Option<i32>,
    #[serde(alias = "ChannelLayout")]
    pub channel_layout: Option<String>,
    #[serde(alias = "Width")]
    pub width: Option<i32>,
    #[serde(alias = "Height")]
    pub height: Option<i32>,
    #[serde(alias = "BitRate")]
    pub bit_rate: Option<i64>,
    #[serde(alias = "BitDepth")]
    pub bit_depth: Option<i32>,
    #[serde(alias = "VideoRange")]
    pub video_range: Option<String>,
    #[serde(alias = "VideoRangeType")]
    pub video_range_type: Option<String>,
    #[serde(alias = "AudioSpatialFormat")]
    pub audio_spatial_format: Option<String>,
    #[serde(alias = "IsDefault")]
    pub is_default: Option<bool>,
    #[serde(alias = "IsForced")]
    pub is_forced: Option<bool>,
    #[serde(alias = "IsExternal")]
    pub is_external: Option<bool>,
}

impl MediaStream {
    pub fn is_atmos(&self) -> bool {
        let prof = self.profile.as_deref().unwrap_or("").to_ascii_lowercase();
        let disp = self
            .display_title
            .as_deref()
            .unwrap_or("")
            .to_ascii_lowercase();
        prof.contains("atmos")
            || disp.contains("atmos")
            || self.audio_spatial_format.as_deref() == Some("DolbyAtmos")
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct RemoteSubtitleInfo {
    #[serde(alias = "Id")]
    pub id: String,
    #[serde(alias = "Name")]
    pub name: Option<String>,
    #[serde(alias = "ProviderName")]
    pub provider_name: Option<String>,
    #[serde(alias = "Format")]
    pub format: Option<String>,
    #[serde(alias = "DownloadCount")]
    pub download_count: Option<i32>,
    #[serde(
        rename = "threeLetterISOLanguageName",
        alias = "ThreeLetterISOLanguageName"
    )]
    pub three_letter_iso_language_name: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct MediaSource {
    #[serde(alias = "Id")]
    pub id: String,
    #[serde(alias = "Name")]
    pub name: Option<String>,
    #[serde(alias = "Container")]
    pub container: Option<String>,
    #[serde(alias = "Size")]
    pub size: Option<i64>,
    #[serde(alias = "Bitrate")]
    pub bitrate: Option<i64>,
    #[serde(alias = "RunTimeTicks")]
    pub run_time_ticks: Option<i64>,
    #[serde(alias = "SupportsDirectPlay")]
    pub supports_direct_play: Option<bool>,
    #[serde(alias = "SupportsDirectStream")]
    pub supports_direct_stream: Option<bool>,
    #[serde(alias = "SupportsTranscoding")]
    pub supports_transcoding: Option<bool>,
    #[serde(alias = "TranscodingUrl")]
    pub transcoding_url: Option<String>,
    #[serde(alias = "LiveStreamId")]
    pub live_stream_id: Option<String>,
    #[serde(alias = "DefaultAudioStreamIndex")]
    pub default_audio_stream_index: Option<i32>,
    #[serde(alias = "DefaultSubtitleStreamIndex")]
    pub default_subtitle_stream_index: Option<i32>,
    #[serde(alias = "MediaStreams")]
    pub media_streams: Option<Vec<MediaStream>>,
}

impl MediaSource {
    pub fn video_stream(&self) -> Option<&MediaStream> {
        self.media_streams
            .as_ref()?
            .iter()
            .find(|s| s.stream_type.as_deref() == Some("Video"))
    }

    pub fn audio_streams(&self) -> Vec<&MediaStream> {
        self.media_streams
            .as_ref()
            .map(|v| {
                v.iter()
                    .filter(|s| s.stream_type.as_deref() == Some("Audio"))
                    .collect()
            })
            .unwrap_or_default()
    }

    pub fn subtitle_streams(&self) -> Vec<&MediaStream> {
        self.media_streams
            .as_ref()
            .map(|v| {
                v.iter()
                    .filter(|s| s.stream_type.as_deref() == Some("Subtitle"))
                    .collect()
            })
            .unwrap_or_default()
    }

    pub fn badges(&self) -> Vec<String> {
        let mut out = Vec::new();
        if let Some(v) = self.video_stream() {
            let w = v.width.unwrap_or(0);
            let h = v.height.unwrap_or(0);
            if w >= 3200 || h >= 2000 {
                out.push("4K".to_string());
            } else if w >= 1900 || h >= 1000 {
                out.push("HD".to_string());
            }
            let r = v
                .video_range_type
                .as_deref()
                .or(v.video_range.as_deref())
                .unwrap_or("");
            if r.contains("DOVI") {
                out.push("Dolby Vision".to_string());
            } else if r.contains("HDR10Plus") {
                out.push("HDR10+".to_string());
            } else if r.contains("HDR10") || r == "HDR" {
                out.push("HDR10".to_string());
            } else if r.contains("HLG") {
                out.push("HLG".to_string());
            }
        }
        if self.audio_streams().iter().any(|s| s.is_atmos()) {
            out.push("Atmos".to_string());
        }
        out
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct PlaybackInfoResponse {
    #[serde(default, alias = "MediaSources")]
    pub media_sources: Vec<MediaSource>,
    #[serde(alias = "PlaySessionId")]
    pub play_session_id: Option<String>,
    #[serde(alias = "ErrorCode")]
    pub error_code: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct TranscodingInfo {
    #[serde(alias = "AudioCodec")]
    pub audio_codec: Option<String>,
    #[serde(alias = "VideoCodec")]
    pub video_codec: Option<String>,
    #[serde(alias = "Container")]
    pub container: Option<String>,
    #[serde(alias = "IsVideoDirect")]
    pub is_video_direct: Option<bool>,
    #[serde(alias = "IsAudioDirect")]
    pub is_audio_direct: Option<bool>,
    #[serde(alias = "Bitrate")]
    pub bitrate: Option<i64>,
    #[serde(alias = "Width")]
    pub width: Option<i32>,
    #[serde(alias = "Height")]
    pub height: Option<i32>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ProgramInfo {
    #[serde(alias = "Id")]
    pub id: String,
    #[serde(alias = "Name")]
    pub name: Option<String>,
    #[serde(alias = "EpisodeTitle")]
    pub episode_title: Option<String>,
    #[serde(alias = "Overview")]
    pub overview: Option<String>,
    #[serde(alias = "ChannelId")]
    pub channel_id: Option<String>,
    #[serde(alias = "StartDate")]
    pub start_date: Option<String>,
    #[serde(alias = "EndDate")]
    pub end_date: Option<String>,
}

impl ProgramInfo {
    pub fn start_ms(&self) -> Option<i64> {
        self.start_date
            .as_deref()
            .and_then(parse_jellyfin_date)
            .map(|dt| dt.timestamp_millis())
    }

    pub fn end_ms(&self) -> Option<i64> {
        self.end_date
            .as_deref()
            .and_then(parse_jellyfin_date)
            .map(|dt| dt.timestamp_millis())
    }

    pub fn progress_at(&self, now_ms: i64) -> Option<f64> {
        let s = self.start_ms()?;
        let e = self.end_ms()?;
        if e <= s {
            return None;
        }
        Some(((now_ms - s) as f64 / (e - s) as f64).clamp(0.0, 1.0))
    }
}

pub fn parse_jellyfin_date(s: &str) -> Option<DateTime<Utc>> {
    let trimmed = s.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Ok(dt) = DateTime::parse_from_rfc3339(trimmed) {
        return Some(dt.with_timezone(&Utc));
    }
    let candidate =
        if !trimmed.ends_with('Z') && !trimmed.contains('+') && trimmed.matches('-').count() <= 2 {
            format!("{trimmed}Z")
        } else {
            trimmed.to_string()
        };
    if let Ok(dt) = DateTime::parse_from_rfc3339(&candidate) {
        return Some(dt.with_timezone(&Utc));
    }
    if let Ok(naive) = NaiveDateTime::parse_from_str(trimmed, "%Y-%m-%dT%H:%M:%S%.f") {
        return Some(DateTime::from_naive_utc_and_offset(naive, Utc));
    }
    None
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct BaseItem {
    #[serde(alias = "Id")]
    pub id: String,
    #[serde(alias = "Name")]
    pub name: Option<String>,
    #[serde(rename = "type", alias = "Type")]
    pub item_type: Option<String>,
    #[serde(alias = "Overview")]
    pub overview: Option<String>,
    #[serde(alias = "ProductionYear")]
    pub production_year: Option<i32>,
    #[serde(alias = "RunTimeTicks")]
    pub run_time_ticks: Option<i64>,
    #[serde(alias = "OfficialRating")]
    pub official_rating: Option<String>,
    #[serde(alias = "CommunityRating")]
    pub community_rating: Option<f64>,
    #[serde(alias = "SeriesName")]
    pub series_name: Option<String>,
    #[serde(alias = "SeriesId")]
    pub series_id: Option<String>,
    #[serde(alias = "SeasonId")]
    pub season_id: Option<String>,
    #[serde(alias = "IndexNumber")]
    pub index_number: Option<i32>,
    #[serde(alias = "ParentIndexNumber")]
    pub parent_index_number: Option<i32>,
    #[serde(alias = "CollectionType")]
    pub collection_type: Option<String>,
    #[serde(alias = "ImageTags")]
    pub image_tags: Option<BTreeMap<String, String>>,
    #[serde(alias = "BackdropImageTags")]
    pub backdrop_image_tags: Option<Vec<String>>,
    #[serde(alias = "ParentBackdropItemId")]
    pub parent_backdrop_item_id: Option<String>,
    #[serde(alias = "ParentBackdropImageTags")]
    pub parent_backdrop_image_tags: Option<Vec<String>>,
    #[serde(alias = "ParentLogoItemId")]
    pub parent_logo_item_id: Option<String>,
    #[serde(alias = "ParentLogoImageTag")]
    pub parent_logo_image_tag: Option<String>,
    #[serde(alias = "SeriesPrimaryImageTag")]
    pub series_primary_image_tag: Option<String>,
    #[serde(alias = "UserData")]
    pub user_data: Option<UserItemData>,
    #[serde(alias = "MediaSources")]
    pub media_sources: Option<Vec<MediaSource>>,
    #[serde(alias = "MediaStreams")]
    pub media_streams: Option<Vec<MediaStream>>,
    #[serde(alias = "Genres")]
    pub genres: Option<Vec<String>>,
    #[serde(alias = "MediaType")]
    pub media_type: Option<String>,
    #[serde(alias = "ParentId")]
    pub parent_id: Option<String>,
    #[serde(alias = "Album")]
    pub album: Option<String>,
    #[serde(alias = "AlbumId")]
    pub album_id: Option<String>,
    #[serde(alias = "AlbumArtist")]
    pub album_artist: Option<String>,
    #[serde(alias = "Artists")]
    pub artists: Option<Vec<String>>,
    #[serde(alias = "AlbumPrimaryImageTag")]
    pub album_primary_image_tag: Option<String>,
    #[serde(alias = "ArtistItems")]
    pub artist_items: Option<Vec<NameId>>,
    #[serde(alias = "ChildCount")]
    pub child_count: Option<i32>,
    #[serde(alias = "ChannelNumber")]
    pub channel_number: Option<String>,
    #[serde(alias = "CurrentProgram")]
    pub current_program: Option<ProgramInfo>,
    #[serde(alias = "Path")]
    pub path: Option<String>,
    /// Cast and crew. Jellyfin sends this for a single item (Items/{id}), not in lists.
    #[serde(alias = "People", default, skip_serializing_if = "Option::is_none")]
    pub people: Option<Vec<BaseItemPerson>>,
}

/// One cast or crew member on an item.
#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct BaseItemPerson {
    #[serde(alias = "Id", default)]
    pub id: String,
    #[serde(alias = "Name")]
    pub name: Option<String>,
    #[serde(alias = "Role")]
    pub role: Option<String>,
    #[serde(rename = "type", alias = "Type")]
    pub person_type: Option<String>,
    #[serde(alias = "PrimaryImageTag")]
    pub primary_image_tag: Option<String>,
}

impl BaseItem {
    pub fn is_playable(&self) -> bool {
        matches!(
            self.item_type.as_deref(),
            Some("Movie" | "Episode" | "Video" | "MusicVideo" | "TvChannel")
        )
    }

    pub fn is_live_channel(&self) -> bool {
        self.item_type.as_deref() == Some("TvChannel")
    }

    pub fn is_audio(&self) -> bool {
        matches!(self.item_type.as_deref(), Some("Audio" | "AudioBook"))
    }

    pub fn is_series(&self) -> bool {
        self.item_type.as_deref() == Some("Series")
    }

    pub fn is_book(&self) -> bool {
        self.item_type.as_deref() == Some("Book")
    }

    pub fn artist_line(&self) -> Option<&str> {
        self.album_artist
            .as_deref()
            .or_else(|| self.artists.as_ref()?.first().map(String::as_str))
    }

    pub fn image_tag(&self, kind: &str) -> Option<&str> {
        let map = self.image_tags.as_ref()?;
        map.get(kind).map(String::as_str).or_else(|| {
            map.iter()
                .find(|(k, _)| k.eq_ignore_ascii_case(kind))
                .map(|(_, v)| v.as_str())
        })
    }

    pub fn display_title(&self) -> &str {
        if self.item_type.as_deref() == Some("Episode")
            && let Some(sn) = self.series_name.as_deref()
        {
            return sn;
        }
        self.name.as_deref().unwrap_or("Untitled")
    }

    pub fn episode_label(&self) -> Option<String> {
        if self.item_type.as_deref() != Some("Episode") {
            return None;
        }
        let mut code = String::new();
        if let Some(s) = self.parent_index_number {
            code.push_str(&format!("S{s}"));
        }
        if let Some(e) = self.index_number {
            if !code.is_empty() {
                code.push(':');
            }
            code.push_str(&format!("E{e}"));
        }
        let mut parts = Vec::new();
        if !code.is_empty() {
            parts.push(code);
        }
        if let Some(n) = self.name.as_deref()
            && !n.is_empty()
        {
            parts.push(n.to_string());
        }
        Some(parts.join(" · "))
    }

    pub fn runtime_text(&self) -> Option<String> {
        self.run_time_ticks.map(format_ticks)
    }

    pub fn progress(&self) -> Option<f64> {
        let pos = self.user_data.as_ref()?.playback_position_ticks?;
        let total = self.run_time_ticks?;
        if total <= 0 || pos <= 0 {
            return None;
        }
        Some((pos as f64 / total as f64).min(1.0))
    }

    pub fn resume_ticks(&self) -> i64 {
        self.user_data
            .as_ref()
            .and_then(|u| u.playback_position_ticks)
            .unwrap_or(0)
    }
}

pub fn format_ticks(ticks: i64) -> String {
    let minutes = (ticks / 600_000_000) as i32;
    let h = minutes / 60;
    let m = minutes % 60;
    if h > 0 {
        format!("{h}h {m}m")
    } else {
        format!("{m}m")
    }
}

pub fn format_bytes(bytes: i64) -> String {
    if bytes < 1024 {
        return format!("{bytes} B");
    }
    const UNITS: [&str; 4] = ["KB", "MB", "GB", "TB"];
    let mut v = bytes as f64 / 1024.0;
    let mut i = 0usize;
    while v >= 1024.0 && i < UNITS.len() - 1 {
        v /= 1024.0;
        i += 1;
    }
    format!("{v:.1} {}", UNITS[i])
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct MediaSegment {
    #[serde(rename = "type", alias = "Type")]
    pub segment_type: Option<String>,
    #[serde(alias = "StartTicks")]
    pub start_ticks: Option<i64>,
    #[serde(alias = "EndTicks")]
    pub end_ticks: Option<i64>,
}

impl MediaSegment {
    pub fn start_secs(&self) -> f64 {
        self.start_ticks.unwrap_or(0) as f64 / 10_000_000.0
    }

    pub fn end_secs(&self) -> f64 {
        self.end_ticks.unwrap_or(0) as f64 / 10_000_000.0
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct MediaSegmentsResult {
    #[serde(default, alias = "Items")]
    pub items: Vec<MediaSegment>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct LyricLine {
    #[serde(alias = "Text")]
    pub text: Option<String>,
    #[serde(alias = "Start")]
    pub start: Option<i64>,
}

impl LyricLine {
    pub fn start_ms(&self) -> Option<i64> {
        self.start.map(|t| t / 10_000)
    }

    /// Some music files carry an uploader's web address where the lyrics should be: not lyrics.
    pub fn is_web_address(&self) -> bool {
        let t = self.text.as_deref().unwrap_or("").trim().to_lowercase();
        !t.contains(char::is_whitespace)
            && ["http://", "https://", "www.", "t.me/"]
                .iter()
                .any(|p| t.starts_with(p))
    }
}

#[cfg(test)]
mod lyric_line_tests {
    use super::LyricLine;

    #[test]
    fn web_addresses_are_not_lyrics() {
        let ad = |s: &str| {
            LyricLine {
                text: Some(s.to_string()),
                start: None,
            }
            .is_web_address()
        };
        assert!(ad("www.t.me/example_music"));
        assert!(ad(" HTTPS://example.com "));
        assert!(!ad("www. is how the line begins"));
        assert!(!ad("Here comes the opening line"));
        assert!(!ad(""));
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct LyricsResult {
    #[serde(default, alias = "Lyrics")]
    pub lyrics: Vec<LyricLine>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ChapterMarker {
    #[serde(alias = "StartPositionTicks")]
    pub start_position_ticks: Option<i64>,
    #[serde(alias = "Name")]
    pub name: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct TrickplayInfo {
    #[serde(alias = "Width")]
    pub width: Option<i32>,
    #[serde(alias = "Height")]
    pub height: Option<i32>,
    #[serde(alias = "TileWidth")]
    pub tile_width: Option<i32>,
    #[serde(alias = "TileHeight")]
    pub tile_height: Option<i32>,
    #[serde(alias = "ThumbnailCount")]
    pub thumbnail_count: Option<i32>,
    #[serde(alias = "Interval")]
    pub interval: Option<i32>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct PlaybackExtras {
    #[serde(alias = "Chapters")]
    pub chapters: Option<Vec<ChapterMarker>>,
    #[serde(alias = "Trickplay")]
    pub trickplay: Option<BTreeMap<String, BTreeMap<String, TrickplayInfo>>>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct StoredSession {
    #[serde(rename = "serverURL", alias = "serverUrl")]
    pub server_url: String,
    pub server_name: Option<String>,
    pub user_id: String,
    pub user_name: String,
    pub token: String,
    pub server_id: Option<String>,
    #[serde(rename = "localURL", alias = "localUrl")]
    pub local_url: Option<String>,
    #[serde(rename = "localURLIsManual", alias = "localUrlIsManual")]
    pub local_url_is_manual: Option<bool>,
}

impl StoredSession {
    pub fn key(&self) -> String {
        format!(
            "{}|{}",
            self.server_id.as_deref().unwrap_or(&self.server_url),
            self.user_id
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn deserializes_jellyfin_pascal_and_roundtrips_camel() {
        let jf_json = r#"{
            "Id": "ep1",
            "Name": "Pilot",
            "Type": "Episode",
            "SeriesName": "Severance",
            "SeriesId": "s1",
            "IndexNumber": 1,
            "ParentIndexNumber": 2,
            "RunTimeTicks": 36000000000,
            "UserData": { "PlaybackPositionTicks": 18000000000, "Played": false }
        }"#;
        let item: BaseItem = serde_json::from_str(jf_json).unwrap();
        assert_eq!(item.display_title(), "Severance");
        assert_eq!(item.episode_label().as_deref(), Some("S2:E1 · Pilot"));
        assert_eq!(item.runtime_text().as_deref(), Some("1h 0m"));
        assert!((item.progress().unwrap() - 0.5).abs() < 1e-6);

        let camel = serde_json::to_string(&item).unwrap();
        assert!(camel.contains("\"seriesName\":\"Severance\""));
        let item2: BaseItem = serde_json::from_str(&camel).unwrap();
        assert_eq!(item2.id, "ep1");
    }

    #[test]
    fn parses_jellyfin_dates_with_and_without_z() {
        assert!(parse_jellyfin_date("2026-12-13T17:00:00.0000000Z").is_some());
        assert!(parse_jellyfin_date("2026-12-13T17:00:00").is_some());
    }
}
