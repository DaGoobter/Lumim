use std::collections::BTreeMap;
use std::time::Duration;

use serde::{Deserialize, Serialize};
use tokio::net::UdpSocket;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DiscoveredServer {
    pub id: String,
    pub name: String,
    pub address: String,
}

/// Discovers Jellyfin servers on the local network using Jellyfin's UDP port 7359 broadcast.
pub async fn scan_lan(wait_ms: u64) -> Vec<DiscoveredServer> {
    let mut found: BTreeMap<String, DiscoveredServer> = BTreeMap::new();
    let Ok(socket) = UdpSocket::bind("0.0.0.0:0").await else {
        return Vec::new();
    };
    if socket.set_broadcast(true).is_err() {
        return Vec::new();
    }
    let _ = socket
        .send_to(b"who is JellyfinServer?", "255.255.255.255:7359")
        .await;

    let deadline = tokio::time::Instant::now() + Duration::from_millis(wait_ms.max(400));
    let mut buf = [0u8; 4096];
    while tokio::time::Instant::now() < deadline {
        let remaining = deadline.saturating_duration_since(tokio::time::Instant::now());
        match tokio::time::timeout(
            remaining.min(Duration::from_millis(400)),
            socket.recv_from(&mut buf),
        )
        .await
        {
            Ok(Ok((len, _addr))) => {
                if let Ok(text) = std::str::from_utf8(&buf[..len])
                    && let Ok(val) = serde_json::from_str::<serde_json::Value>(text)
                    && let (Some(id), Some(address)) = (
                        val.get("Id").and_then(|v| v.as_str()),
                        val.get("Address").and_then(|v| v.as_str()),
                    )
                {
                    let name = val
                        .get("Name")
                        .and_then(|v| v.as_str())
                        .unwrap_or("Jellyfin")
                        .to_string();
                    found.insert(
                        id.to_string(),
                        DiscoveredServer {
                            id: id.to_string(),
                            name,
                            address: address.to_string(),
                        },
                    );
                }
            }
            _ => continue,
        }
    }
    found.into_values().collect()
}
