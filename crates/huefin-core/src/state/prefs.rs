use std::sync::Arc;

use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::error::HuefinResult;
use crate::storage::registry_migrate;
use crate::storage::sqlite::SqliteStore;

/// Preference keys compatible with legacy Kotlin `Prefs.kt` and extended with the modernized UI shell controls.
pub mod keys {
    pub const DEVICE_ID: &str = "deviceId";
    pub const SESSION: &str = "session";
    pub const ACCOUNTS: &str = "accounts";
    pub const AUTO_INTRO: &str = "prism.autoSkipIntro";
    pub const AUTO_RECAP: &str = "prism.autoSkipRecap";
    pub const AUTO_CREDITS: &str = "prism.autoSkipCredits";
    pub const DELAY: &str = "prism.autoSkipDelay";
    pub const BACK: &str = "prism.skipBack";
    pub const FORWARD: &str = "prism.skipForward";
    pub const ENGINE: &str = "prism.engine";
    pub const MAX_BITRATE: &str = "lumen.maxBitrate";
    pub const PREFER_LOCAL: &str = "lumen.preferLocal";
    pub const AUTO_QUALITY: &str = "huefin.autoQuality";
    pub const ASK_WHO: &str = "prism.askWhoIsWatching";
    pub const LIVE_LAYOUT: &str = "prism.liveLayout";
    pub const RECENT_SEARCHES: &str = "prism.recentSearches";
    pub const PASSTHROUGH: &str = "huefin.audioPassthrough";
    pub const NIGHT_MODE: &str = "huefin.nightMode";
    pub const PROBLEM_REPORTS: &str = "problemReports";
    pub const ACCENT: &str = "huefin.accent";
    pub const SECTION_COLORS: &str = "huefin.sectionColors";
    pub const LIBRARY_MODE: &str = "huefin.libraryMode";
    pub const SMART_RULES: &str = "prism.smartRules";
    pub const READER_FONT_SCALE: &str = "reader.fontScale";
    pub const TRACK_AUDIO_LANG: &str = "track.audioLanguage";
    pub const TRACK_SUB_LANG: &str = "track.subtitleLanguage";
    pub const TRACK_SUB_MODE: &str = "track.subtitleMode";
    pub const SUB_SIZE: &str = "huefin.sub.size";
    pub const SUB_COLOR: &str = "huefin.sub.color";
    pub const SUB_BACKGROUND: &str = "huefin.sub.background";
    pub const SUB_POSITION: &str = "huefin.sub.position";

    // Mockup shell appearance settings
    pub const UI_NAV_MODE: &str = "ui.navMode";
    pub const UI_SIDEBAR_STYLE: &str = "ui.sidebarStyle";
    pub const UI_SIDEBAR_WIDTH: &str = "ui.sidebarWidth";
    pub const UI_SIDEBAR_COLLAPSED: &str = "ui.sidebarCollapsed";
    pub const UI_GLASS_DEPTH: &str = "ui.glassDepth";
    pub const UI_REDUCE_TRANSPARENCY: &str = "ui.reduceTransparency";
    pub const PLAYER_CHILD_HWND_FALLBACK: &str = "player.useChildHwndFallback";
    pub const VIDEO_QUALITY_PRESET: &str = "player.videoQualityPreset";
    pub const VIDEO_DEBAND: &str = "player.videoDeband";
    pub const PLAYER_VOLUME: &str = "player.volume";
    pub const PLAYER_MUTED: &str = "player.muted";
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UiAppearanceSettings {
    pub nav_mode: String,
    pub sidebar_style: String,
    pub sidebar_width: i32,
    pub sidebar_collapsed: bool,
    pub glass_depth: String,
    pub reduce_transparency: bool,
    pub accent: String,
    pub section_colors: bool,
    pub use_child_hwnd_fallback: bool,
}

impl Default for UiAppearanceSettings {
    fn default() -> Self {
        Self {
            nav_mode: "sidebar".into(),
            sidebar_style: "floating".into(),
            sidebar_width: 224,
            sidebar_collapsed: false,
            glass_depth: "balanced".into(),
            reduce_transparency: false,
            accent: "ice".into(),
            section_colors: true,
            use_child_hwnd_fallback: false,
        }
    }
}

pub struct PrefsStore {
    db: Arc<SqliteStore>,
}

impl PrefsStore {
    pub fn new(db: Arc<SqliteStore>) -> Self {
        Self { db }
    }

    pub fn device_id(&self) -> String {
        if let Ok(Some(existing)) = self.db.get_pref(keys::DEVICE_ID)
            && !existing.is_empty()
        {
            return existing;
        }
        let generated = Uuid::new_v4().to_string();
        let _ = self.db.set_pref(keys::DEVICE_ID, Some(&generated));
        generated
    }

    pub fn string(&self, key: &str) -> Option<String> {
        if registry_migrate::is_secret_key(key) {
            return self.db.get_secret(key).ok().flatten();
        }
        self.db.get_pref(key).ok().flatten()
    }

    pub fn set_string(&self, key: &str, value: Option<&str>) -> HuefinResult<()> {
        if registry_migrate::is_secret_key(key) {
            return self.db.set_secret(key, value);
        }
        self.db.set_pref(key, value)
    }

    pub fn bool(&self, key: &str, default: bool) -> bool {
        match self.string(key).as_deref() {
            Some("true") | Some("1") => true,
            Some("false") | Some("0") => false,
            _ => default,
        }
    }

    pub fn set_bool(&self, key: &str, value: bool) -> HuefinResult<()> {
        self.set_string(key, Some(if value { "true" } else { "false" }))
    }

    pub fn int(&self, key: &str, default: i32) -> i32 {
        self.string(key)
            .and_then(|s| s.parse::<i32>().ok())
            .unwrap_or(default)
    }

    pub fn set_int(&self, key: &str, value: i32) -> HuefinResult<()> {
        self.set_string(key, Some(&value.to_string()))
    }

    pub fn float(&self, key: &str, default: f32) -> f32 {
        self.string(key)
            .and_then(|s| s.parse::<f32>().ok())
            .unwrap_or(default)
    }

    pub fn set_float(&self, key: &str, value: f32) -> HuefinResult<()> {
        self.set_string(key, Some(&value.to_string()))
    }

    pub fn double(&self, key: &str, default: f64) -> f64 {
        self.string(key)
            .and_then(|s| s.parse::<f64>().ok())
            .unwrap_or(default)
    }

    pub fn contains(&self, key: &str) -> bool {
        self.string(key).is_some()
    }

    pub fn auto_skip_intro(&self) -> bool {
        self.bool(keys::AUTO_INTRO, false)
    }

    pub fn auto_skip_recap(&self) -> bool {
        self.bool(keys::AUTO_RECAP, false)
    }

    pub fn auto_skip_credits(&self) -> bool {
        self.bool(keys::AUTO_CREDITS, false)
    }

    pub fn auto_skip_delay(&self) -> i32 {
        if self.contains(keys::DELAY) {
            self.int(keys::DELAY, 3)
        } else {
            3
        }
    }

    pub fn skip_back_secs(&self) -> i32 {
        let v = self.int(keys::BACK, 10);
        if matches!(v, 5 | 10 | 15 | 30) { v } else { 10 }
    }

    pub fn skip_forward_secs(&self) -> i32 {
        let v = self.int(keys::FORWARD, 10);
        if matches!(v, 5 | 10 | 15 | 30) { v } else { 10 }
    }

    pub fn appearance(&self) -> UiAppearanceSettings {
        let def = UiAppearanceSettings::default();
        let accent_raw = self
            .string(keys::ACCENT)
            .unwrap_or_else(|| def.accent.clone());
        let accent = match accent_raw.as_str() {
            "sky" => "ice".to_string(),
            other => other.to_string(),
        };
        UiAppearanceSettings {
            nav_mode: self.string(keys::UI_NAV_MODE).unwrap_or(def.nav_mode),
            sidebar_style: self
                .string(keys::UI_SIDEBAR_STYLE)
                .unwrap_or(def.sidebar_style),
            sidebar_width: self
                .int(keys::UI_SIDEBAR_WIDTH, def.sidebar_width)
                .clamp(180, 340),
            sidebar_collapsed: self.bool(keys::UI_SIDEBAR_COLLAPSED, def.sidebar_collapsed),
            glass_depth: self.string(keys::UI_GLASS_DEPTH).unwrap_or(def.glass_depth),
            reduce_transparency: self.bool(keys::UI_REDUCE_TRANSPARENCY, def.reduce_transparency),
            accent,
            section_colors: self.bool(keys::SECTION_COLORS, def.section_colors),
            use_child_hwnd_fallback: self.bool(
                keys::PLAYER_CHILD_HWND_FALLBACK,
                def.use_child_hwnd_fallback,
            ),
        }
    }

    pub fn set_appearance(&self, a: &UiAppearanceSettings) -> HuefinResult<()> {
        self.set_string(keys::UI_NAV_MODE, Some(&a.nav_mode))?;
        self.set_string(keys::UI_SIDEBAR_STYLE, Some(&a.sidebar_style))?;
        self.set_int(keys::UI_SIDEBAR_WIDTH, a.sidebar_width.clamp(180, 340))?;
        self.set_bool(keys::UI_SIDEBAR_COLLAPSED, a.sidebar_collapsed)?;
        self.set_string(keys::UI_GLASS_DEPTH, Some(&a.glass_depth))?;
        self.set_bool(keys::UI_REDUCE_TRANSPARENCY, a.reduce_transparency)?;
        self.set_string(keys::ACCENT, Some(&a.accent))?;
        self.set_bool(keys::SECTION_COLORS, a.section_colors)?;
        self.set_bool(keys::PLAYER_CHILD_HWND_FALLBACK, a.use_child_hwnd_fallback)?;
        Ok(())
    }

    pub fn recent_searches(&self) -> Vec<String> {
        self.string(keys::RECENT_SEARCHES)
            .map(|s| {
                s.split('\u{0001}')
                    .filter(|p| !p.trim().is_empty())
                    .map(ToString::to_string)
                    .collect()
            })
            .unwrap_or_default()
    }

    pub fn push_recent_search(&self, term: &str) -> HuefinResult<Vec<String>> {
        let t = term.trim();
        if t.chars().count() < 2 {
            return Ok(self.recent_searches());
        }
        let mut list: Vec<String> = Vec::with_capacity(8);
        list.push(t.to_string());
        for existing in self.recent_searches() {
            if !existing.eq_ignore_ascii_case(t) {
                list.push(existing);
            }
            if list.len() >= 8 {
                break;
            }
        }
        self.set_string(keys::RECENT_SEARCHES, Some(&list.join("\u{0001}")))?;
        Ok(list)
    }

    pub fn clear_recent_searches(&self) -> HuefinResult<()> {
        self.set_string(keys::RECENT_SEARCHES, None)
    }
}
