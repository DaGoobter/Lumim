//! Which display system the Linux app runs on.
//!
//! The player draws video into the app's own window by handing mpv an X11 window id, and Wayland has no such
//! thing. So on a Wayland desktop (KDE Plasma 6, GNOME, Bazzite, SteamOS desktop mode) the app runs through
//! XWayland, which every Wayland desktop includes, and video then plays inside the app as on X11.
//! XWayland can't show HDR, so HDR and Dolby Vision videos open in mpv's own full-screen window drawn
//! natively on Wayland instead (see `VideoSurfaceConfig::hdr_own_window`).
//!
//! Set `HUEFIN_NATIVE_WAYLAND=1` to run the app natively on Wayland anyway (video then always plays in its
//! own window), or set `GDK_BACKEND` yourself to choose.

use std::sync::OnceLock;

static WAYLAND_SESSION: OnceLock<bool> = OnceLock::new();

fn env_set(name: &str) -> bool {
    std::env::var_os(name).is_some_and(|v| !v.is_empty())
}

/// Call first thing at startup, before any other threads start and before GTK opens.
pub fn prepare() {
    if !env_set("GDK_RENDERING") {
        // Once a video has played, GTK draws the whole window with OpenGL. By default it passes the page to the
        // graphics card through an X11 pixmap, and on real graphics chips the card can read it before it's
        // finished: the window then flickers see-through. An ordinary in-memory picture is always finished.
        // SAFETY: called at the very start of `run()`, before the app starts any other thread.
        unsafe { std::env::set_var("GDK_RENDERING", "image") };
    }

    let wayland = env_set("WAYLAND_DISPLAY")
        || std::env::var("XDG_SESSION_TYPE").is_ok_and(|t| t.eq_ignore_ascii_case("wayland"));
    let _ = WAYLAND_SESSION.set(wayland);

    let has_xwayland = env_set("DISPLAY");
    if wayland && has_xwayland && !env_set("GDK_BACKEND") && !env_set("HUEFIN_NATIVE_WAYLAND") {
        // SAFETY: called at the very start of `run()`, before the app starts any other thread.
        unsafe { std::env::set_var("GDK_BACKEND", "x11") };
        tracing::info!(
            "Wayland desktop: running the app through XWayland so video can play inside it"
        );
    }
}

/// True when the desktop is a Wayland session (even if the app itself runs through XWayland).
pub fn wayland_session() -> bool {
    *WAYLAND_SESSION.get().unwrap_or(&false)
}

/// True when the app's own window is a native Wayland window (no X11 id to give mpv).
pub fn app_is_native_wayland() -> bool {
    wayland_session() && std::env::var("GDK_BACKEND").map_or(true, |b| !b.starts_with("x11"))
}
