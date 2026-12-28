use serde::{Deserialize, Serialize};

use crate::state::prefs::{PrefsStore, keys};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SubtitleMode {
    Off,
    Forced,
    Always,
    ForeignAudio,
}

impl SubtitleMode {
    pub fn as_key(self) -> &'static str {
        match self {
            Self::Off => "off",
            Self::Forced => "forced",
            Self::Always => "always",
            Self::ForeignAudio => "foreignAudio",
        }
    }

    pub fn from_key(k: &str) -> Option<Self> {
        match k {
            "off" => Some(Self::Off),
            "forced" => Some(Self::Forced),
            "always" => Some(Self::Always),
            "foreignAudio" => Some(Self::ForeignAudio),
            _ => None,
        }
    }

    pub fn from_jellyfin(s: &str) -> Option<Self> {
        match s {
            "None" => Some(Self::Off),
            "OnlyForced" => Some(Self::Forced),
            "Always" => Some(Self::Always),
            "Smart" => Some(Self::ForeignAudio),
            _ => None,
        }
    }

    pub fn to_jellyfin(self) -> &'static str {
        match self {
            Self::Off => "None",
            Self::Forced => "OnlyForced",
            Self::Always => "Always",
            Self::ForeignAudio => "Smart",
        }
    }
}

#[derive(Debug, Clone)]
pub struct TrackInfo {
    pub id: String,
    pub label: String,
    pub selected: bool,
    pub language: Option<String>,
}

pub const LANGUAGES: &[(&str, &str)] = &[
    ("eng", "English"),
    ("spa", "Spanish"),
    ("fre", "French"),
    ("ger", "German"),
    ("ita", "Italian"),
    ("por", "Portuguese"),
    ("jpn", "Japanese"),
    ("kor", "Korean"),
    ("chi", "Chinese"),
    ("rus", "Russian"),
    ("ara", "Arabic"),
    ("hin", "Hindi"),
    ("dut", "Dutch"),
    ("swe", "Swedish"),
    ("nor", "Norwegian"),
    ("dan", "Danish"),
    ("fin", "Finnish"),
    ("pol", "Polish"),
    ("tur", "Turkish"),
    ("gre", "Greek"),
    ("heb", "Hebrew"),
    ("tha", "Thai"),
    ("vie", "Vietnamese"),
    ("ind", "Indonesian"),
    ("tgl", "Tagalog"),
];

const ALIASES: &[(&str, &[&str])] = &[
    ("eng", &["en"]),
    ("spa", &["es"]),
    ("fre", &["fra", "fr"]),
    ("ger", &["deu", "de"]),
    ("ita", &["it"]),
    ("por", &["pt"]),
    ("jpn", &["ja"]),
    ("kor", &["ko"]),
    ("chi", &["zho", "zh"]),
    ("rus", &["ru"]),
    ("ara", &["ar"]),
    ("hin", &["hi"]),
    ("dut", &["nld", "nl"]),
    ("swe", &["sv"]),
    ("nor", &["nob", "nno", "no", "nb"]),
    ("dan", &["da"]),
    ("fin", &["fi"]),
    ("pol", &["pl"]),
    ("tur", &["tr"]),
    ("gre", &["ell", "el"]),
    ("heb", &["he", "iw"]),
    ("tha", &["th"]),
    ("vie", &["vi"]),
    ("ind", &["id", "in"]),
    ("tgl", &["fil", "tl"]),
];

const OFF_SENTINEL: &str = "\u{0000}off";

pub fn code_for(raw: &str) -> Option<&'static str> {
    let lower = raw.to_ascii_lowercase();
    if let Some((code, _)) = LANGUAGES.iter().find(|(c, _)| *c == lower) {
        return Some(code);
    }
    ALIASES
        .iter()
        .find(|(_, al)| al.contains(&lower.as_str()))
        .map(|(code, _)| *code)
}

pub fn lang_name(code: &str) -> String {
    LANGUAGES
        .iter()
        .find(|(c, _)| *c == code)
        .map(|(_, n)| (*n).to_string())
        .unwrap_or_else(|| code.to_ascii_uppercase())
}

fn aliases_for(code: &str) -> &'static [&'static str] {
    ALIASES
        .iter()
        .find(|(c, _)| *c == code)
        .map(|(_, a)| *a)
        .unwrap_or(&[])
}

fn matches_track(t: &TrackInfo, code: &str) -> bool {
    if code.is_empty() {
        return false;
    }
    let al = aliases_for(code);
    if let Some(raw_lang) = t.language.as_deref() {
        let l = raw_lang.to_ascii_lowercase();
        let prefix = l.split('-').next().unwrap_or(&l);
        if l == code || al.contains(&l.as_str()) || al.contains(&prefix) {
            return true;
        }
    }
    let name_lower = lang_name(code).to_ascii_lowercase();
    t.label.to_ascii_lowercase().contains(&name_lower)
}

fn norm_label(s: &str) -> String {
    let cleaned = s
        .to_ascii_lowercase()
        .replace("default", "")
        .replace("external", "");
    cleaned
        .trim_matches(|c: char| c == ' ' || c == '·' || c == '-')
        .to_string()
}

/// The audio language to start with. Nothing chosen (or the account has none) means English, so a file
/// whose first sound track is a dub (Polish, Russian…) still starts in English.
pub fn audio_language(prefs: &PrefsStore) -> String {
    prefs
        .string(keys::TRACK_AUDIO_LANG)
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| "eng".into())
}

pub fn choose_tracks(
    prefs: &PrefsStore,
    audio: &[TrackInfo],
    subs: &[TrackInfo],
    series_id: Option<&str>,
) -> (Option<String>, Option<String>) {
    let audio_lang = audio_language(prefs);
    let sub_lang = prefs
        .string(keys::TRACK_SUB_LANG)
        .unwrap_or_else(|| "eng".into());
    let sub_mode = prefs
        .string(keys::TRACK_SUB_MODE)
        .as_deref()
        .and_then(SubtitleMode::from_key)
        .unwrap_or(SubtitleMode::Forced);

    let mut audio_pick: Option<String> = None;
    let mut playing = audio.iter().find(|t| t.selected).or_else(|| audio.first());
    if !audio_lang.is_empty()
        && let Some(hit) = audio.iter().find(|t| matches_track(t, &audio_lang))
    {
        audio_pick = Some(hit.id.clone());
        playing = Some(hit);
    }

    let matched_subs: Vec<&TrackInfo> = subs
        .iter()
        .filter(|t| matches_track(t, &sub_lang))
        .collect();
    let forced = matched_subs
        .iter()
        .find(|t| t.label.to_ascii_lowercase().contains("forced"))
        .map(|t| t.id.clone());
    let full = matched_subs
        .iter()
        .find(|t| !t.label.to_ascii_lowercase().contains("forced"))
        .map(|t| t.id.clone());

    let mut sub_pick = match sub_mode {
        SubtitleMode::Off => None,
        SubtitleMode::Forced => forced,
        SubtitleMode::Always => full.or(forced),
        SubtitleMode::ForeignAudio => {
            if playing.is_some_and(|p| matches_track(p, &sub_lang)) {
                forced
            } else {
                full.or(forced)
            }
        }
    };

    if let Some(sid) = series_id {
        if let Some(want_a) = prefs.string(&format!("show.audio.{sid}")) {
            let wn = norm_label(&want_a);
            if let Some(hit) = audio.iter().find(|t| norm_label(&t.label) == wn) {
                audio_pick = Some(hit.id.clone());
            }
        }
        if let Some(want_s) = prefs.string(&format!("show.sub.{sid}")) {
            if want_s == OFF_SENTINEL {
                sub_pick = None;
            } else {
                let wn = norm_label(&want_s);
                if let Some(hit) = subs.iter().find(|t| norm_label(&t.label) == wn) {
                    sub_pick = Some(hit.id.clone());
                }
            }
        }
    }

    (audio_pick, sub_pick)
}

pub fn remember_audio(prefs: &PrefsStore, series_id: Option<&str>, label: &str) {
    if let Some(sid) = series_id {
        let _ = prefs.set_string(&format!("show.audio.{sid}"), Some(label));
    }
}

pub fn remember_subtitle(prefs: &PrefsStore, series_id: Option<&str>, label: Option<&str>) {
    if let Some(sid) = series_id {
        let _ = prefs.set_string(
            &format!("show.sub.{sid}"),
            Some(label.unwrap_or(OFF_SENTINEL)),
        );
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use super::*;
    use crate::storage::sqlite::SqliteStore;

    #[test]
    fn picks_foreign_audio_subtitles_and_per_show_override() {
        let db = Arc::new(SqliteStore::open_in_memory().unwrap());
        let prefs = PrefsStore::new(db);
        prefs.set_string(keys::TRACK_SUB_LANG, Some("eng")).unwrap();
        prefs
            .set_string(keys::TRACK_SUB_MODE, Some("foreignAudio"))
            .unwrap();

        let audio = vec![TrackInfo {
            id: "1".into(),
            label: "Japanese · AAC".into(),
            selected: true,
            language: Some("jpn".into()),
        }];
        let subs = vec![
            TrackInfo {
                id: "2".into(),
                label: "English (Forced)".into(),
                selected: false,
                language: Some("eng".into()),
            },
            TrackInfo {
                id: "3".into(),
                label: "English".into(),
                selected: false,
                language: Some("eng".into()),
            },
        ];
        let (_a, s) = choose_tracks(&prefs, &audio, &subs, None);
        assert_eq!(s.as_deref(), Some("3"));

        remember_subtitle(&prefs, Some("show1"), None);
        let (_a2, s2) = choose_tracks(&prefs, &audio, &subs, Some("show1"));
        assert_eq!(s2, None);
    }

    #[test]
    fn english_by_default_when_first_track_is_a_dub() {
        let db = Arc::new(SqliteStore::open_in_memory().unwrap());
        let prefs = PrefsStore::new(db);
        let audio = vec![
            TrackInfo {
                id: "1".into(),
                label: "Polish · AC3".into(),
                selected: true,
                language: Some("pol".into()),
            },
            TrackInfo {
                id: "2".into(),
                label: "English · AAC".into(),
                selected: false,
                language: Some("eng".into()),
            },
        ];
        let (a, _s) = choose_tracks(&prefs, &audio, &[], None);
        assert_eq!(a.as_deref(), Some("2"));
        // An account with no language saved still means English.
        prefs.set_string(keys::TRACK_AUDIO_LANG, Some("")).unwrap();
        let (a2, _s2) = choose_tracks(&prefs, &audio, &[], None);
        assert_eq!(a2.as_deref(), Some("2"));
    }
}
