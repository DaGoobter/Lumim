use std::sync::{Mutex, OnceLock};
use std::time::Instant;

use regex::Regex;

use crate::error::{HuefinError, HuefinResult};
use crate::jellyfin::client::{JellyfinClient, app_version};
use crate::state::prefs::{PrefsStore, keys};

fn secret_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)(api_key|apikey|x-emby-token|token|authorization)=[^&\s\x22,)]*")
            .expect("valid regex")
    })
}

pub fn redact_secrets(s: &str) -> String {
    secret_re().replace_all(s, "$1=…").into_owned()
}

pub fn problem_reports_enabled(prefs: &PrefsStore) -> bool {
    prefs.string(keys::PROBLEM_REPORTS).as_deref() != Some("off")
}

pub fn set_problem_reports_enabled(prefs: &PrefsStore, on: bool) {
    let _ = prefs.set_string(keys::PROBLEM_REPORTS, Some(if on { "on" } else { "off" }));
}

pub struct PlaybackDiary {
    player: String,
    title: String,
    opened: Instant,
    lines: Mutex<Vec<String>>,
    problem: Mutex<Option<String>>,
    ever_played: Mutex<bool>,
    held_by_group: Mutex<bool>,
    stalls: Mutex<u32>,
    ended: Mutex<bool>,
}

impl PlaybackDiary {
    pub fn new(player: impl Into<String>, title: impl Into<String>) -> Self {
        let d = Self {
            player: player.into(),
            title: title.into(),
            opened: Instant::now(),
            lines: Mutex::new(Vec::new()),
            problem: Mutex::new(None),
            ever_played: Mutex::new(false),
            held_by_group: Mutex::new(false),
            stalls: Mutex::new(0),
            ended: Mutex::new(false),
        };
        d.note("opened");
        d
    }

    pub fn note(&self, s: &str) {
        let mut lines = self.lines.lock().unwrap();
        if lines.len() >= 200 {
            return;
        }
        let elapsed = self.opened.elapsed().as_secs_f64();
        lines.push(format!("{elapsed:7.2}s  {}", redact_secrets(s)));
    }

    pub fn playing(&self) {
        let mut ep = self.ever_played.lock().unwrap();
        if !*ep {
            self.note("playing");
        }
        *ep = true;
    }

    pub fn held_by_group(&self) {
        let mut h = self.held_by_group.lock().unwrap();
        if !*h {
            self.note("held paused by Watch Together");
        }
        *h = true;
    }

    pub fn stalled(&self, detail: &str) {
        let mut st = self.stalls.lock().unwrap();
        *st += 1;
        let n = *st;
        drop(st);
        self.note(&format!("stall #{n} {detail}"));
    }

    pub fn failed(&self, why: &str) {
        {
            let mut p = self.problem.lock().unwrap();
            if p.is_none() {
                *p = Some(why.to_string());
            }
        }
        self.note(&format!("problem: {why}"));
    }

    pub fn finish_report_payload(&self, enabled: bool, reason: &str) -> Option<String> {
        {
            let mut ended = self.ended.lock().unwrap();
            if *ended {
                return None;
            }
            *ended = true;
        }
        self.note(reason);
        let seconds = self.opened.elapsed().as_secs_f64();
        let problem = self.problem.lock().unwrap().clone();
        let ever = *self.ever_played.lock().unwrap();
        let held = *self.held_by_group.lock().unwrap();
        let stalls = *self.stalls.lock().unwrap();

        let why = if let Some(p) = problem {
            format!("error: {p}")
        } else if !ever && !held && seconds > 1.5 {
            format!(
                "closed after {} s without the picture ever starting",
                seconds as u64
            )
        } else if stalls >= 3 {
            format!("{stalls} stalls")
        } else {
            return None;
        };

        if !enabled {
            return None;
        }
        Some(self.report_text(&why))
    }

    fn report_text(&self, why: &str) -> String {
        let body = self.lines.lock().unwrap().join("\n");
        let os_label = if cfg!(windows) { "Windows" } else { "Linux" };
        format!(
            "Huefin problem report · {os_label} · {} · {}\nTitle: {}\nWhat went wrong: {why}\n\n{body}\n",
            app_version(),
            self.player,
            self.title,
        )
    }

    /// The person pressed "Send a playback report": everything noted so far, sent whatever the automatic
    /// problem-report setting says (they asked for it). Playback carries on and the diary keeps going.
    pub fn send_now_payload(&self, extra: &str) -> String {
        if !extra.is_empty() {
            self.note(extra);
        }
        self.report_text("sent by you from the player")
    }

    pub async fn send_now(&self, client: &JellyfinClient, extra: &str) -> HuefinResult<()> {
        upload_report(client, self.send_now_payload(extra)).await
    }

    pub fn end(&self, client: Option<JellyfinClient>, enabled: bool, reason: &str) {
        let Some(text) = self.finish_report_payload(enabled, reason) else {
            return;
        };
        let Some(c) = client else {
            return;
        };
        tokio::spawn(async move {
            let _ = upload_report(&c, text).await;
        });
    }
}

/// Sends a report to the person's own server (Dashboard → Logs on the server).
pub async fn upload_report(client: &JellyfinClient, text: String) -> HuefinResult<()> {
    let url = client.url("ClientLog/Document", &[])?;
    let resp = client
        .http
        .post(&url)
        .header("Authorization", client.auth_header())
        .header("Content-Type", "text/plain")
        .body(text)
        .send()
        .await?;
    if resp.status().is_success() {
        Ok(())
    } else {
        Err(HuefinError::HttpStatus(resp.status().as_u16()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn redacts_tokens_and_keys() {
        let s = redact_secrets("GET https://jf/video?ApiKey=abc123&x-emby-token=xyz other=1");
        assert!(s.contains("ApiKey=…"));
        assert!(s.contains("x-emby-token=…"));
        assert!(!s.contains("abc123"));
    }

    #[test]
    fn report_on_request_is_sent_even_without_a_problem() {
        let d = PlaybackDiary::new("mpv-gpu-next", "Some Film");
        let text = d.send_now_payload("report requested at 12 s · Transcode");
        assert!(text.contains("What went wrong: sent by you from the player"));
        assert!(text.contains("Title: Some Film"));
        assert!(text.contains("report requested at 12 s"));
        // The diary keeps going: closing normally afterwards still sends nothing.
        assert!(d.finish_report_payload(true, "stopped").is_none());
    }
}
