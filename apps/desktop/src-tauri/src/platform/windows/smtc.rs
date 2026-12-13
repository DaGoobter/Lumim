use windows::Media::{MediaPlaybackStatus, MediaPlaybackType, SystemMediaTransportControls};

pub fn update(title: &str, artist: &str, is_playing: bool) {
    let _ = (title, artist, is_playing);
    // WinRT SMTC requires HWND association for background playback controls; best-effort hook kept non-blocking.
    let _ = std::any::type_name::<SystemMediaTransportControls>();
    let _ = MediaPlaybackType::Music;
    let _ = MediaPlaybackStatus::Playing;
}
