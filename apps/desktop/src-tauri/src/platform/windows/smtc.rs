use std::ffi::c_void;
use std::sync::{Arc, Mutex, OnceLock};

use huefin_core::HuefinCore;
use raw_window_handle::{HasWindowHandle, RawWindowHandle};
use tauri::WebviewWindow;
use windows::Foundation::TypedEventHandler;
use windows::Media::{
    MediaPlaybackStatus, MediaPlaybackType, SystemMediaTransportControls,
    SystemMediaTransportControlsButton, SystemMediaTransportControlsButtonPressedEventArgs,
};
use windows::Win32::Foundation::HWND;
use windows::Win32::System::WinRT::ISystemMediaTransportControlsInterop;
use windows::core::{HSTRING, factory};

struct SendSmtc(SystemMediaTransportControls);
unsafe impl Send for SendSmtc {}

struct SmtcState {
    controls: SendSmtc,
    _token: i64,
    last_title: String,
    last_artist: String,
    last_playing: Option<bool>,
}

static SMTC: OnceLock<Mutex<Option<SmtcState>>> = OnceLock::new();

fn smtc_cell() -> &'static Mutex<Option<SmtcState>> {
    SMTC.get_or_init(|| Mutex::new(None))
}

pub fn init(window: &WebviewWindow, core: Arc<HuefinCore>) {
    let parent_hwnd = window
        .window_handle()
        .ok()
        .and_then(|h| match h.as_raw() {
            RawWindowHandle::Win32(win32) => Some(win32.hwnd.get()),
            _ => None,
        })
        .unwrap_or(0);
    if parent_hwnd == 0 {
        return;
    }

    let _ = window.run_on_main_thread(move || {
        let hwnd = HWND(parent_hwnd as *mut c_void);
        let interop =
            match factory::<SystemMediaTransportControls, ISystemMediaTransportControlsInterop>() {
                Ok(i) => i,
                Err(err) => {
                    tracing::warn!("SMTC interop factory unavailable: {err}");
                    return;
                }
            };
        let controls: SystemMediaTransportControls = match unsafe { interop.GetForWindow(hwnd) } {
            Ok(c) => c,
            Err(err) => {
                tracing::warn!("SMTC GetForWindow failed: {err}");
                return;
            }
        };

        let _ = controls.SetIsEnabled(true);
        let _ = controls.SetIsPlayEnabled(true);
        let _ = controls.SetIsPauseEnabled(true);
        let _ = controls.SetIsNextEnabled(true);
        let _ = controls.SetIsPreviousEnabled(true);
        let _ = controls.SetPlaybackStatus(MediaPlaybackStatus::Closed);

        let core_handler = Arc::clone(&core);
        let handler = TypedEventHandler::<
            SystemMediaTransportControls,
            SystemMediaTransportControlsButtonPressedEventArgs,
        >::new(move |_sender, args| {
            let Some(args) = args.as_ref() else {
                return Ok(());
            };
            let btn = match args.Button() {
                Ok(b) => b,
                Err(_) => return Ok(()),
            };
            let c = Arc::clone(&core_handler);
            tauri::async_runtime::spawn(async move {
                let video_active = c.video.snapshot().await.active;
                let audio_snap = c.audio.snapshot().await;
                if btn == SystemMediaTransportControlsButton::Play {
                    if video_active {
                        c.video.set_paused(false).await;
                    } else if audio_snap.active && audio_snap.is_paused {
                        c.audio.toggle_pause().await;
                    }
                } else if btn == SystemMediaTransportControlsButton::Pause {
                    if video_active {
                        c.video.set_paused(true).await;
                    } else if audio_snap.active && !audio_snap.is_paused {
                        c.audio.toggle_pause().await;
                    }
                } else if btn == SystemMediaTransportControlsButton::Next {
                    if video_active {
                        let _ = c.video.play_next_episode().await;
                    } else if audio_snap.active {
                        let _ = c.audio.next().await;
                    }
                } else if btn == SystemMediaTransportControlsButton::Previous {
                    if video_active {
                        let _ = c.video.play_previous_episode().await;
                    } else if audio_snap.active {
                        let _ = c.audio.previous().await;
                    } else if video_active {
                        c.video.skip_relative(-10.0).await;
                    }
                }
            });
            Ok(())
        });

        match controls.ButtonPressed(&handler) {
            Ok(token) => {
                if let Ok(mut guard) = smtc_cell().lock() {
                    *guard = Some(SmtcState {
                        controls: SendSmtc(controls),
                        _token: token,
                        last_title: String::new(),
                        last_artist: String::new(),
                        last_playing: None,
                    });
                }
            }
            Err(err) => {
                tracing::warn!("SMTC ButtonPressed registration failed: {err}");
            }
        }
    });
}

pub fn update(title: &str, artist: &str, is_playing: bool) {
    let Ok(mut guard) = smtc_cell().lock() else {
        return;
    };
    let Some(st) = guard.as_mut() else {
        return;
    };

    if st.last_playing == Some(is_playing) && st.last_title == title && st.last_artist == artist {
        return;
    }

    let status = if is_playing {
        MediaPlaybackStatus::Playing
    } else {
        MediaPlaybackStatus::Paused
    };
    let _ = st.controls.0.SetPlaybackStatus(status);

    if st.last_title != title || st.last_artist != artist {
        if let Ok(updater) = st.controls.0.DisplayUpdater() {
            let _ = updater.SetType(MediaPlaybackType::Music);
            if let Ok(props) = updater.MusicProperties() {
                let _ = props.SetTitle(&HSTRING::from(title));
                let _ = props.SetArtist(&HSTRING::from(artist));
            }
            let _ = updater.Update();
        }
        st.last_title = title.to_string();
        st.last_artist = artist.to_string();
    }
    st.last_playing = Some(is_playing);
}

pub fn clear() {
    let Ok(mut guard) = smtc_cell().lock() else {
        return;
    };
    if let Some(st) = guard.as_mut() {
        let _ = st
            .controls
            .0
            .SetPlaybackStatus(MediaPlaybackStatus::Stopped);
        st.last_playing = None;
        st.last_title.clear();
        st.last_artist.clear();
    }
}
