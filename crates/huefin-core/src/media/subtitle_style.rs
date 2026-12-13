use serde::{Deserialize, Serialize};

use crate::state::prefs::{PrefsStore, keys};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SubtitleStyleSettings {
    pub size: String,
    pub color: String,
    pub background: String,
    pub position: String,
}

impl Default for SubtitleStyleSettings {
    fn default() -> Self {
        Self {
            size: "medium".into(),
            color: "white".into(),
            background: "shadow".into(),
            position: "bottom".into(),
        }
    }
}

impl SubtitleStyleSettings {
    pub fn load(prefs: &PrefsStore) -> Self {
        Self {
            size: prefs
                .string(keys::SUB_SIZE)
                .unwrap_or_else(|| "medium".into()),
            color: prefs
                .string(keys::SUB_COLOR)
                .unwrap_or_else(|| "white".into()),
            background: prefs
                .string(keys::SUB_BACKGROUND)
                .unwrap_or_else(|| "shadow".into()),
            position: prefs
                .string(keys::SUB_POSITION)
                .unwrap_or_else(|| "bottom".into()),
        }
    }

    pub fn save(&self, prefs: &PrefsStore) {
        let _ = prefs.set_string(keys::SUB_SIZE, Some(&self.size));
        let _ = prefs.set_string(keys::SUB_COLOR, Some(&self.color));
        let _ = prefs.set_string(keys::SUB_BACKGROUND, Some(&self.background));
        let _ = prefs.set_string(keys::SUB_POSITION, Some(&self.position));
    }

    pub fn mpv_options(&self) -> Vec<(&'static str, &'static str)> {
        vec![
            (
                "sub-scale",
                match self.size.as_str() {
                    "small" => "0.8",
                    "large" => "1.3",
                    "huge" => "1.65",
                    _ => "1",
                },
            ),
            (
                "sub-color",
                match self.color.as_str() {
                    "yellow" => "#FFEB4D",
                    "cyan" => "#99E6FF",
                    _ => "#FFFFFF",
                },
            ),
            (
                "sub-border-style",
                if self.background == "box" {
                    "background-box"
                } else {
                    "outline-and-shadow"
                },
            ),
            ("sub-back-color", "#B8000000"),
            (
                "sub-border-size",
                if self.background == "none" {
                    "0"
                } else {
                    "2.5"
                },
            ),
            (
                "sub-shadow-offset",
                if self.background == "shadow" {
                    "1"
                } else {
                    "0"
                },
            ),
            (
                "sub-pos",
                if self.position == "raised" {
                    "90"
                } else {
                    "100"
                },
            ),
        ]
    }
}
