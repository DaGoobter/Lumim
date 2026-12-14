use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicI32, Ordering};
use std::time::{Duration, Instant};

use reqwest::Method;
use serde::{Deserialize, Serialize};
use tokio::sync::RwLock;

use crate::error::{HuefinError, HuefinResult};
use crate::jellyfin::client::JellyfinClient;
use crate::jellyfin::models::{AuthResult, PublicSystemInfo, QuickConnectState, StoredSession};
use crate::jellyfin::server_defaults;
use crate::state::prefs::{PrefsStore, keys};

const ONE_MB: usize = 1024 * 1024;
const EIGHT_MB: usize = 8 * ONE_MB;
const THIRTY_MB: usize = 30 * ONE_MB;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SessionSnapshot {
    pub active_session: Option<StoredSession>,
    pub accounts: Vec<StoredSession>,
    pub active_url: String,
    pub is_local_route: bool,
    pub measured_bitrate: Option<i32>,
    pub effective_bitrate: i32,
    pub ask_who: bool,
    pub prefer_local: bool,
    pub auto_quality: bool,
    pub max_bitrate: i32,
}

pub struct AppState {
    pub prefs: Arc<PrefsStore>,
    session: RwLock<Option<StoredSession>>,
    accounts: RwLock<Vec<StoredSession>>,
    active_url: RwLock<String>,
    client: RwLock<Option<JellyfinClient>>,
    measured_bitrate: RwLock<Option<i32>>,
    last_speed_check_at: RwLock<Option<Instant>>,
    is_local_route: AtomicBool,
    pub max_bitrate: AtomicI32,
    pub prefer_local: AtomicBool,
    pub auto_quality: AtomicBool,
    pub ask_who: AtomicBool,
    pub screen_scale: f64,
}

impl AppState {
    pub fn new(prefs: Arc<PrefsStore>, screen_scale: f64) -> Self {
        let accounts: Vec<StoredSession> = prefs
            .string(keys::ACCOUNTS)
            .and_then(|s| serde_json::from_str(&s).ok())
            .unwrap_or_default();

        let mut session: Option<StoredSession> = prefs
            .string(keys::SESSION)
            .and_then(|s| serde_json::from_str(&s).ok());
        if session.is_none() && accounts.len() == 1 {
            session = accounts.first().cloned();
        }

        let max_bitrate = prefs.int(keys::MAX_BITRATE, 1_000_000_000).max(500_000);
        let prefer_local = prefs.bool(keys::PREFER_LOCAL, true);
        let auto_quality = prefs.bool(keys::AUTO_QUALITY, true);
        let ask_who = prefs.bool(keys::ASK_WHO, false);
        let device_id = prefs.device_id();

        let initial_url = session
            .as_ref()
            .map(|s| s.server_url.clone())
            .unwrap_or_default();
        let client = session.as_ref().map(|s| {
            JellyfinClient::new(
                &s.server_url,
                Some(s.token.clone()),
                Some(s.user_id.clone()),
                &device_id,
                screen_scale,
            )
        });

        Self {
            prefs,
            session: RwLock::new(session),
            accounts: RwLock::new(accounts),
            active_url: RwLock::new(initial_url),
            client: RwLock::new(client),
            measured_bitrate: RwLock::new(None),
            last_speed_check_at: RwLock::new(None),
            is_local_route: AtomicBool::new(false),
            max_bitrate: AtomicI32::new(max_bitrate),
            prefer_local: AtomicBool::new(prefer_local),
            auto_quality: AtomicBool::new(auto_quality),
            ask_who: AtomicBool::new(ask_who),
            screen_scale,
        }
    }

    pub async fn client(&self) -> Option<JellyfinClient> {
        self.client.read().await.clone()
    }

    pub async fn require_client(&self) -> HuefinResult<JellyfinClient> {
        self.client().await.ok_or(HuefinError::Unauthorized)
    }

    pub async fn session(&self) -> Option<StoredSession> {
        self.session.read().await.clone()
    }

    pub async fn accounts(&self) -> Vec<StoredSession> {
        self.accounts.read().await.clone()
    }

    pub async fn snapshot(&self) -> SessionSnapshot {
        SessionSnapshot {
            active_session: self.session.read().await.clone(),
            accounts: self.accounts.read().await.clone(),
            active_url: self.active_url.read().await.clone(),
            is_local_route: self.is_local_route.load(Ordering::Relaxed),
            measured_bitrate: *self.measured_bitrate.read().await,
            effective_bitrate: self.playback_bitrate().await,
            ask_who: self.ask_who.load(Ordering::Relaxed),
            prefer_local: self.prefer_local.load(Ordering::Relaxed),
            auto_quality: self.auto_quality.load(Ordering::Relaxed),
            max_bitrate: self.max_bitrate.load(Ordering::Relaxed),
        }
    }

    pub async fn playback_bitrate(&self) -> i32 {
        let max_br = self.max_bitrate.load(Ordering::Relaxed);
        if !self.auto_quality.load(Ordering::Relaxed) {
            return max_br;
        }
        let measured = *self.measured_bitrate.read().await;
        match measured {
            None => max_br,
            Some(m) if m >= 150_000_000 => max_br,
            Some(m) => {
                let scaled = ((m as f64) * 0.7).round() as i32;
                max_br.min(1_500_000.max(scaled))
            }
        }
    }

    pub async fn set_max_bitrate(&self, bitrate: i32) -> HuefinResult<()> {
        let clamped = bitrate.clamp(500_000, 200_000_000);
        self.max_bitrate.store(clamped, Ordering::Relaxed);
        self.prefs.set_int(keys::MAX_BITRATE, clamped)
    }

    pub async fn set_auto_quality(&self, on: bool) -> HuefinResult<()> {
        self.auto_quality.store(on, Ordering::Relaxed);
        self.prefs.set_bool(keys::AUTO_QUALITY, on)
    }

    pub async fn set_prefer_local(&self, on: bool) -> HuefinResult<()> {
        self.prefer_local.store(on, Ordering::Relaxed);
        self.prefs.set_bool(keys::PREFER_LOCAL, on)?;
        let _ = self.refresh_route().await;
        Ok(())
    }

    pub async fn set_ask_who(&self, on: bool) -> HuefinResult<()> {
        self.ask_who.store(on, Ordering::Relaxed);
        self.prefs.set_bool(keys::ASK_WHO, on)
    }

    pub async fn probe_server(&self, raw_url: &str) -> HuefinResult<(String, PublicSystemInfo)> {
        let candidates = build_candidates(raw_url);
        if candidates.is_empty() {
            return Err(HuefinError::Message(
                "Please enter a server address.".into(),
            ));
        }
        let device_id = self.prefs.device_id();
        let mut last_err = HuefinError::Message("Could not reach Jellyfin server.".into());
        for cand in candidates {
            let probe = JellyfinClient::new(&cand, None, None, &device_id, self.screen_scale);
            match tokio::time::timeout(Duration::from_secs(6), probe.public_info()).await {
                Ok(Ok(info)) => return Ok((cand, info)),
                Ok(Err(e)) => last_err = e,
                Err(_) => {
                    last_err = HuefinError::Message(format!("Timed out reaching {cand}"));
                }
            }
        }
        Err(last_err)
    }

    pub async fn quick_connect_enabled(&self, server_url: &str) -> bool {
        let device_id = self.prefs.device_id();
        let probe = JellyfinClient::new(server_url, None, None, &device_id, self.screen_scale);
        probe.quick_connect_enabled().await
    }

    pub async fn quick_connect_start(&self, server_url: &str) -> HuefinResult<QuickConnectState> {
        let device_id = self.prefs.device_id();
        let probe = JellyfinClient::new(server_url, None, None, &device_id, self.screen_scale);
        probe.quick_connect_initiate().await
    }

    pub async fn quick_connect_poll(
        &self,
        server_url: &str,
        secret: &str,
    ) -> HuefinResult<Option<StoredSession>> {
        let device_id = self.prefs.device_id();
        let probe = JellyfinClient::new(server_url, None, None, &device_id, self.screen_scale);
        let st = probe.quick_connect_state(secret).await?;
        if st.authenticated == Some(true) {
            let auth = probe.quick_connect_authenticate(secret).await?;
            let sess = self.finish_login(server_url, auth).await?;
            return Ok(Some(sess));
        }
        Ok(None)
    }

    pub async fn login(
        &self,
        server_input: &str,
        username: &str,
        password: &str,
    ) -> HuefinResult<StoredSession> {
        let (resolved_url, _) = self.probe_server(server_input).await?;
        let device_id = self.prefs.device_id();
        let probe = JellyfinClient::new(&resolved_url, None, None, &device_id, self.screen_scale);
        let auth = probe.authenticate(username.trim(), password).await?;
        self.finish_login(&resolved_url, auth).await
    }

    async fn finish_login(&self, base_url: &str, auth: AuthResult) -> HuefinResult<StoredSession> {
        let device_id = self.prefs.device_id();
        let authed = JellyfinClient::new(
            base_url,
            Some(auth.access_token.clone()),
            Some(auth.user.id.clone()),
            &device_id,
            self.screen_scale,
        );
        let info = authed.public_info().await.ok();
        let discovered_local = authed
            .local_address()
            .await
            .map(|s| s.trim_end_matches('/').to_string())
            .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case(base_url));

        let existing = {
            let guard = self.accounts.read().await;
            guard
                .iter()
                .find(|a| {
                    a.user_id == auth.user.id
                        && (a.server_id == auth.server_id || a.server_url == base_url)
                })
                .cloned()
        };

        let local_url = if existing.as_ref().and_then(|e| e.local_url_is_manual) == Some(true) {
            existing.as_ref().and_then(|e| e.local_url.clone())
        } else {
            discovered_local.or_else(|| existing.as_ref().and_then(|e| e.local_url.clone()))
        };

        let sess = StoredSession {
            server_url: base_url.trim_end_matches('/').to_string(),
            server_name: info.and_then(|i| i.server_name),
            user_id: auth.user.id,
            user_name: auth.user.name,
            token: auth.access_token,
            server_id: auth.server_id,
            local_url,
            local_url_is_manual: existing.and_then(|e| e.local_url_is_manual),
        };

        if let Some(br) = server_defaults::apply_if_new(&authed, &self.prefs).await {
            self.max_bitrate.store(br, Ordering::Relaxed);
        }

        self.upsert_session(sess.clone()).await?;
        Ok(sess)
    }

    pub async fn upsert_session(&self, sess: StoredSession) -> HuefinResult<()> {
        let key = sess.key();
        {
            let mut list = self.accounts.write().await;
            list.retain(|a| a.key() != key);
            list.insert(0, sess.clone());
            self.persist_accounts(&list)?;
        }
        self.activate_session(sess).await?;
        Ok(())
    }

    pub async fn activate_session(&self, sess: StoredSession) -> HuefinResult<()> {
        let json = serde_json::to_string(&sess)?;
        self.prefs.set_string(keys::SESSION, Some(&json))?;
        let device_id = self.prefs.device_id();
        let client = JellyfinClient::new(
            &sess.server_url,
            Some(sess.token.clone()),
            Some(sess.user_id.clone()),
            &device_id,
            self.screen_scale,
        );
        *self.active_url.write().await = sess.server_url.clone();
        *self.session.write().await = Some(sess);
        *self.client.write().await = Some(client);
        self.is_local_route.store(false, Ordering::Relaxed);
        *self.measured_bitrate.write().await = None;
        *self.last_speed_check_at.write().await = None;
        Ok(())
    }

    pub async fn switch_to(&self, key: &str) -> HuefinResult<StoredSession> {
        let found = {
            let guard = self.accounts.read().await;
            guard.iter().find(|a| a.key() == key).cloned()
        }
        .ok_or_else(|| HuefinError::Message("Profile not found.".into()))?;
        self.activate_session(found.clone()).await?;
        Ok(found)
    }

    pub async fn remove_account(&self, key: &str) -> HuefinResult<()> {
        let was_active = self
            .session
            .read()
            .await
            .as_ref()
            .is_some_and(|s| s.key() == key);
        let remaining = {
            let mut list = self.accounts.write().await;
            list.retain(|a| a.key() != key);
            self.persist_accounts(&list)?;
            list.clone()
        };
        if was_active {
            if let Some(next) = remaining.first() {
                self.activate_session(next.clone()).await?;
            } else {
                self.clear_active_session().await?;
            }
        }
        Ok(())
    }

    pub async fn logout(&self) -> HuefinResult<()> {
        if let Some(c) = self.client().await {
            let _ = c.logout().await;
        }
        if let Some(active) = self.session().await {
            return self.remove_account(&active.key()).await;
        }
        self.clear_active_session().await
    }

    pub async fn clear_active_session(&self) -> HuefinResult<()> {
        self.prefs.set_string(keys::SESSION, None)?;
        *self.session.write().await = None;
        *self.client.write().await = None;
        *self.active_url.write().await = String::new();
        self.is_local_route.store(false, Ordering::Relaxed);
        Ok(())
    }

    pub async fn set_manual_local_url(&self, local_url: Option<&str>) -> HuefinResult<()> {
        let Some(mut sess) = self.session().await else {
            return Err(HuefinError::Unauthorized);
        };
        let cleaned = local_url
            .map(|s| s.trim().trim_end_matches('/').to_string())
            .filter(|s| !s.is_empty());
        sess.local_url = cleaned.clone();
        sess.local_url_is_manual = Some(cleaned.is_some());
        self.upsert_session(sess).await?;
        let _ = self.refresh_route().await;
        Ok(())
    }

    pub async fn refresh_route(&self) -> bool {
        let Some(sess) = self.session().await else {
            return false;
        };
        let prefer = self.prefer_local.load(Ordering::Relaxed);
        let device_id = self.prefs.device_id();

        let target = if prefer && let Some(local) = sess.local_url.as_deref() {
            let probe = JellyfinClient::new(local, None, None, &device_id, self.screen_scale);
            let ok = tokio::time::timeout(
                Duration::from_millis(2500),
                probe.send_raw("System/Info/Public", &[], Method::GET, None, None),
            )
            .await
            .is_ok_and(|r| r.is_ok());
            if ok {
                self.is_local_route.store(true, Ordering::Relaxed);
                local.to_string()
            } else {
                self.is_local_route.store(false, Ordering::Relaxed);
                sess.server_url.clone()
            }
        } else {
            self.is_local_route.store(false, Ordering::Relaxed);
            sess.server_url.clone()
        };

        let changed = {
            let cur = self.active_url.read().await;
            *cur != target
        };
        if changed {
            *self.active_url.write().await = target.clone();
            *self.client.write().await = Some(JellyfinClient::new(
                &target,
                Some(sess.token),
                Some(sess.user_id),
                &device_id,
                self.screen_scale,
            ));
        }
        changed
    }

    pub async fn check_speed(&self, force: bool) -> Option<i32> {
        if !force
            && let Some(last) = *self.last_speed_check_at.read().await
            && last.elapsed() < Duration::from_secs(600)
        {
            return *self.measured_bitrate.read().await;
        }
        let client = self.client().await?;
        let mut bps = client.measure_speed(ONE_MB).await.ok()?;
        if bps > 8_000_000.0
            && let Ok(faster) = client.measure_speed(EIGHT_MB).await
        {
            bps = faster;
        }
        if bps > 80_000_000.0
            && let Ok(fastest) = client.measure_speed(THIRTY_MB).await
        {
            bps = fastest;
        }
        let measured = bps.round() as i32;
        *self.measured_bitrate.write().await = Some(measured);
        *self.last_speed_check_at.write().await = Some(Instant::now());
        Some(measured)
    }

    fn persist_accounts(&self, list: &[StoredSession]) -> HuefinResult<()> {
        let json = serde_json::to_string(list)?;
        self.prefs.set_string(keys::ACCOUNTS, Some(&json))
    }
}

pub fn build_candidates(raw_input: &str) -> Vec<String> {
    let trimmed = raw_input.trim().trim_end_matches('/');
    if trimmed.is_empty() {
        return Vec::new();
    }
    if trimmed.starts_with("http://") || trimmed.starts_with("https://") {
        return vec![trimmed.to_string()];
    }

    let host_port = trimmed.split('/').next().unwrap_or(trimmed);
    let has_port = if host_port.starts_with('[') {
        host_port.contains("]:")
    } else {
        host_port.contains(':')
    };
    let host_only = if host_port.starts_with('[') {
        host_port
    } else {
        host_port.split(':').next().unwrap_or(host_port)
    };
    let is_local_or_ip = host_only.eq_ignore_ascii_case("localhost")
        || host_only.parse::<std::net::IpAddr>().is_ok()
        || host_only.starts_with('[');

    let mut out = Vec::new();
    if is_local_or_ip {
        if has_port {
            out.push(format!("http://{trimmed}"));
            out.push(format!("https://{trimmed}"));
        } else {
            out.push(format!("http://{trimmed}:8096"));
            out.push(format!("http://{trimmed}"));
            out.push(format!("https://{trimmed}"));
        }
    } else if has_port {
        out.push(format!("https://{trimmed}"));
        out.push(format!("http://{trimmed}"));
    } else {
        out.push(format!("https://{trimmed}"));
        out.push(format!("http://{trimmed}:8096"));
        out.push(format!("http://{trimmed}"));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::storage::sqlite::SqliteStore;

    #[test]
    fn builds_ip_and_domain_candidates_in_priority_order() {
        assert_eq!(
            build_candidates("192.168.1.50"),
            vec![
                "http://192.168.1.50:8096",
                "http://192.168.1.50",
                "https://192.168.1.50",
            ]
        );
        assert_eq!(
            build_candidates("media.example.com"),
            vec![
                "https://media.example.com",
                "http://media.example.com:8096",
                "http://media.example.com",
            ]
        );
        assert_eq!(
            build_candidates("https://jf.home.arpa:8920/"),
            vec!["https://jf.home.arpa:8920"]
        );
    }

    #[tokio::test]
    async fn manages_accounts_and_playback_bitrate_math() {
        let db = Arc::new(SqliteStore::open_in_memory().unwrap());
        let prefs = Arc::new(PrefsStore::new(db));
        let state = AppState::new(prefs, 1.0);

        state.set_max_bitrate(80_000_000).await.unwrap();
        assert_eq!(state.playback_bitrate().await, 80_000_000);

        *state.measured_bitrate.write().await = Some(20_000_000);
        assert_eq!(state.playback_bitrate().await, 14_000_000);

        *state.measured_bitrate.write().await = Some(1_000_000);
        assert_eq!(state.playback_bitrate().await, 1_500_000);

        *state.measured_bitrate.write().await = Some(200_000_000);
        assert_eq!(state.playback_bitrate().await, 80_000_000);

        let s1 = StoredSession {
            server_url: "http://jf1:8096".into(),
            server_name: Some("Home".into()),
            user_id: "u1".into(),
            user_name: "Alice".into(),
            token: "tok1".into(),
            server_id: Some("srv1".into()),
            local_url: None,
            local_url_is_manual: None,
        };
        let s2 = StoredSession {
            server_url: "http://jf1:8096".into(),
            server_name: Some("Home".into()),
            user_id: "u2".into(),
            user_name: "Bob".into(),
            token: "tok2".into(),
            server_id: Some("srv1".into()),
            local_url: None,
            local_url_is_manual: None,
        };
        state.upsert_session(s1.clone()).await.unwrap();
        state.upsert_session(s2.clone()).await.unwrap();
        assert_eq!(state.accounts().await.len(), 2);
        assert_eq!(state.session().await.unwrap().user_id, "u2");

        state.switch_to(&s1.key()).await.unwrap();
        assert_eq!(state.session().await.unwrap().user_id, "u1");

        state.remove_account(&s1.key()).await.unwrap();
        assert_eq!(state.session().await.unwrap().user_id, "u2");
    }
}
