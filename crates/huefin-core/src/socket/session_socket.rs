use std::sync::Arc;
use std::time::Duration;

use futures_util::{SinkExt, StreamExt};
use reqwest::Method;
use serde_json::{Value, json};
use tokio::sync::{Mutex, broadcast, watch};
use tokio::task::JoinHandle;
use tokio_tungstenite::connect_async;
use tokio_tungstenite::tungstenite::Message;

use crate::events::AppEvent;
use crate::jellyfin::client::JellyfinClient;
use crate::socket::syncplay::SyncPlayService;

pub struct SessionSocketManager {
    events: broadcast::Sender<AppEvent>,
    syncplay: Arc<SyncPlayService>,
    stop_tx: Mutex<Option<watch::Sender<bool>>>,
    task: Mutex<Option<JoinHandle<()>>>,
}

impl SessionSocketManager {
    pub fn new(events: broadcast::Sender<AppEvent>, syncplay: Arc<SyncPlayService>) -> Self {
        Self {
            events,
            syncplay,
            stop_tx: Mutex::new(None),
            task: Mutex::new(None),
        }
    }

    pub async fn start(&self, client: JellyfinClient) {
        self.stop().await;
        let (stop_tx, stop_rx) = watch::channel(false);
        *self.stop_tx.lock().await = Some(stop_tx);

        let events = self.events.clone();
        let syncplay = Arc::clone(&self.syncplay);
        let handle = tokio::spawn(async move {
            run_socket_loop(client, events, syncplay, stop_rx).await;
        });
        *self.task.lock().await = Some(handle);
    }

    pub async fn stop(&self) {
        if let Some(tx) = self.stop_tx.lock().await.take() {
            let _ = tx.send(true);
        }
        if let Some(handle) = self.task.lock().await.take() {
            handle.abort();
        }
    }
}

async fn publish_capabilities(client: &JellyfinClient) {
    let body = json!({
        "PlayableMediaTypes": ["Video", "Audio"],
        "SupportedCommands": [
            "DisplayMessage",
            "Play",
            "PlayState",
            "PlayNext",
            "SetVolume"
        ],
        "SupportsMediaControl": true,
        "SupportsSync": true,
        "SupportsPersistentIdentifier": true,
    });
    let _ = client
        .send_raw(
            "Sessions/Capabilities/Full",
            &[],
            Method::POST,
            Some(body),
            None,
        )
        .await;
}

pub fn build_ws_url(client: &JellyfinClient) -> Option<String> {
    let token = client.access_token.as_deref()?;
    let base = client.base_url.trim_end_matches('/');
    let ws_base = if let Some(rest) = base.strip_prefix("https://") {
        format!("wss://{rest}")
    } else {
        let rest = base.strip_prefix("http://")?;
        format!("ws://{rest}")
    };
    Some(format!(
        "{ws_base}/socket?ApiKey={}&deviceId={}",
        url::form_urlencoded::byte_serialize(token.as_bytes()).collect::<String>(),
        url::form_urlencoded::byte_serialize(client.device_id.as_bytes()).collect::<String>()
    ))
}

async fn run_socket_loop(
    client: JellyfinClient,
    events: broadcast::Sender<AppEvent>,
    syncplay: Arc<SyncPlayService>,
    mut stop_rx: watch::Receiver<bool>,
) {
    publish_capabilities(&client).await;

    loop {
        if *stop_rx.borrow() {
            break;
        }
        let Some(ws_url) = build_ws_url(&client) else {
            break;
        };

        if let Ok((stream, _)) = connect_async(&ws_url).await {
            let (mut sink, mut source) = stream.split();
            let mut keep_alive = tokio::time::interval(Duration::from_secs(30));
            keep_alive.tick().await;

            loop {
                tokio::select! {
                    _ = stop_rx.changed() => {
                        if *stop_rx.borrow() {
                            return;
                        }
                    }
                    _ = keep_alive.tick() => {
                        if sink.send(Message::Text(r#"{"MessageType":"KeepAlive"}"#.into())).await.is_err() {
                            break;
                        }
                    }
                    msg = source.next() => {
                        match msg {
                            Some(Ok(Message::Text(txt))) => {
                                handle_message(txt.as_str(), &events, &syncplay).await;
                            }
                            Some(Ok(Message::Ping(payload))) => {
                                if sink.send(Message::Pong(payload)).await.is_err() {
                                    break;
                                }
                            }
                            Some(Ok(Message::Close(_))) | Some(Err(_)) | None => break,
                            _ => {}
                        }
                    }
                }
            }
        }

        tokio::select! {
            _ = stop_rx.changed() => {
                if *stop_rx.borrow() {
                    break;
                }
            }
            _ = tokio::time::sleep(Duration::from_secs(5)) => {}
        }
    }
}

async fn handle_message(
    raw: &str,
    events: &broadcast::Sender<AppEvent>,
    syncplay: &Arc<SyncPlayService>,
) {
    let Ok(msg) = serde_json::from_str::<Value>(raw) else {
        return;
    };
    let msg_type = msg
        .get("MessageType")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    let data = msg.get("Data").cloned().unwrap_or(Value::Null);

    match msg_type {
        "SyncPlayGroupUpdate" => {
            syncplay.set_group_state(Some(data.clone())).await;
            let _ = events.send(AppEvent::SyncPlayEvent {
                kind: "groupUpdate".into(),
                data,
            });
        }
        "SyncPlayCommand" => {
            let _ = events.send(AppEvent::SyncPlayEvent {
                kind: "command".into(),
                data,
            });
        }
        "Playstate" => {
            let command = data
                .get("Command")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let seek_ticks = data.get("SeekPositionTicks").and_then(|v| v.as_i64());
            if !command.is_empty() {
                let _ = events.send(AppEvent::RemotePlaystate {
                    command,
                    seek_ticks,
                });
            }
        }
        "GeneralCommand" => {
            let name = data.get("Name").and_then(|v| v.as_str()).unwrap_or("");
            if name == "DisplayMessage" {
                let args = data.get("Arguments");
                let title = args
                    .and_then(|a| a.get("Header"))
                    .and_then(|v| v.as_str())
                    .unwrap_or("Server Message")
                    .to_string();
                let text = args
                    .and_then(|a| a.get("Text"))
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_string();
                if !text.is_empty() {
                    let _ = events.send(AppEvent::Notice {
                        title,
                        message: text,
                    });
                }
            }
        }
        _ => {}
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builds_wss_and_ws_socket_urls_with_encoded_params() {
        let c1 = JellyfinClient::new(
            "https://jf.example.com/",
            Some("tok+1".into()),
            Some("u1".into()),
            "dev 1",
            1.0,
        );
        assert_eq!(
            build_ws_url(&c1).as_deref(),
            Some("wss://jf.example.com/socket?ApiKey=tok%2B1&deviceId=dev+1")
        );
        let c2 = JellyfinClient::new(
            "http://192.168.1.50:8096",
            Some("abc".into()),
            Some("u1".into()),
            "pc",
            1.0,
        );
        assert_eq!(
            build_ws_url(&c2).as_deref(),
            Some("ws://192.168.1.50:8096/socket?ApiKey=abc&deviceId=pc")
        );
    }
}
