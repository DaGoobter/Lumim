pub mod commands;
pub mod platform;
pub mod protocol;

use std::sync::Arc;

use huefin_core::HuefinCore;
use huefin_core::events::AppEvent;
use huefin_core::storage::paths::AppPaths;
use tauri::menu::{Menu, MenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{Emitter, Manager};

pub fn run() {
    platform::prepare_display();
    let _ = tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("info")),
        )
        .try_init();

    let paths = AppPaths::resolve();
    let _ = std::fs::create_dir_all(&paths.root_dir);
    let crash_log_path = paths.root_dir.join("crash.log");
    let prev_hook = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        if let Ok(mut f) = std::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(&crash_log_path)
        {
            use std::io::Write;
            let _ = writeln!(f, "PANIC: {info}");
        }
        prev_hook(info);
    }));

    let awake = platform::create_awake_guard();
    let speech = platform::create_speech_backend();
    let core =
        HuefinCore::init(paths, 1.0, speech, awake).expect("Failed to initialize HuefinCore");
    core.video
        .set_surface_host(platform::create_video_surface_host());

    let core_proto = Arc::clone(&core);
    let core_setup = Arc::clone(&core);

    tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, _argv, _cwd| {
            if let Some(win) = app.get_webview_window("main") {
                let _ = win.show();
                let _ = win.unminimize();
                let _ = win.set_focus();
            }
        }))
        .plugin(tauri_plugin_notification::init())
        .plugin(
            tauri_plugin_window_state::Builder::default()
                .with_state_flags(
                    tauri_plugin_window_state::StateFlags::SIZE
                        | tauri_plugin_window_state::StateFlags::POSITION
                        | tauri_plugin_window_state::StateFlags::MAXIMIZED
                        | tauri_plugin_window_state::StateFlags::VISIBLE,
                )
                .build(),
        )
        .manage(core)
        .on_window_event(|window, event| match event {
            tauri::WindowEvent::Resized(size)
            | tauri::WindowEvent::ScaleFactorChanged {
                new_inner_size: size,
                ..
            } if window.label() == "main" => {
                let app = window.app_handle();
                if let Some(win) = app.get_webview_window("main") {
                    platform::resize_video_surface(&win, size.width, size.height);
                }
                let core = app.state::<Arc<HuefinCore>>();
                core.video.resize_surface_sync(size.width, size.height);
            }
            _ => {}
        })
        .register_asynchronous_uri_scheme_protocol("huefin-cache", move |_ctx, req, responder| {
            protocol::handle_request(Arc::clone(&core_proto), req, responder);
        })
        .setup(move |app| {
            let app_handle = app.handle().clone();
            let core_events = Arc::clone(&core_setup);

            if let Some(win) = app.get_webview_window("main") {
                let _ = win.set_decorations(false);
                platform::init_window_chrome(&win);
                platform::ensure_video_backdrop(&win);
                platform::init_media_controls(&win, Arc::clone(&core_setup));
            }

            // Start internal listeners inside Tauri's Tokio runtime and attach persisted session
            let core_boot = Arc::clone(&core_setup);
            tauri::async_runtime::spawn(async move {
                core_boot.start_background_listeners();
                core_boot.on_session_changed().await;
            });

            // Forward core broadcast events to frontend & native OS media controls
            let mut rx = core_events.events.subscribe();
            tauri::async_runtime::spawn(async move {
                while let Ok(ev) = rx.recv().await {
                    match &ev {
                        AppEvent::AudioTick(snap) => {
                            if snap.active {
                                let artist = snap
                                    .current_item
                                    .as_ref()
                                    .and_then(|i| i.artist_line())
                                    .unwrap_or("");
                                let title = snap
                                    .current_item
                                    .as_ref()
                                    .map(|i| i.display_title())
                                    .unwrap_or("");
                                platform::update_media_controls(
                                    title,
                                    artist,
                                    snap.is_playing && !snap.is_paused,
                                );
                            } else {
                                platform::clear_media_controls();
                            }
                        }
                        AppEvent::PlayerTick(snap) if snap.active => {
                            platform::update_media_controls(
                                &snap.title,
                                snap.subtitle.as_deref().unwrap_or(""),
                                snap.is_playing && !snap.is_paused,
                            );
                        }
                        _ => {}
                    }
                    let _ = app_handle.emit("huefin://event", &ev);
                }
            });

            // Configure system tray
            if let Ok(show_item) = MenuItem::with_id(app, "show", "Show Huefin", true, None::<&str>)
                && let Ok(toggle_item) =
                    MenuItem::with_id(app, "play_pause", "Play / Pause", true, None::<&str>)
                && let Ok(quit_item) = MenuItem::with_id(app, "quit", "Quit", true, None::<&str>)
                && let Ok(menu) = Menu::with_items(app, &[&show_item, &toggle_item, &quit_item])
            {
                let mut builder = TrayIconBuilder::new().menu(&menu).tooltip("Huefin");
                if let Some(icon) = app.default_window_icon() {
                    builder = builder.icon(icon.clone());
                }
                let core_tray = Arc::clone(&core_setup);
                let _ = builder
                    .on_menu_event(move |app, event| match event.id.as_ref() {
                        "show" => {
                            if let Some(w) = app.get_webview_window("main") {
                                let _ = w.show();
                                let _ = w.unminimize();
                                let _ = w.set_focus();
                            }
                        }
                        "play_pause" => {
                            let c = Arc::clone(&core_tray);
                            tauri::async_runtime::spawn(async move {
                                if c.video.snapshot().await.active {
                                    c.video.toggle_pause().await;
                                } else if c.audio.snapshot().await.active {
                                    c.audio.toggle_pause().await;
                                }
                            });
                        }
                        "quit" => {
                            app.exit(0);
                        }
                        _ => {}
                    })
                    .on_tray_icon_event(|tray, event| {
                        if let TrayIconEvent::Click {
                            button: MouseButton::Left,
                            button_state: MouseButtonState::Up,
                            ..
                        } = event
                            && let Some(w) = tray.app_handle().get_webview_window("main")
                        {
                            let _ = w.show();
                            let _ = w.unminimize();
                            let _ = w.set_focus();
                        }
                    })
                    .build(app);
            }

            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            // Auth & Session
            commands::auth::discover_servers,
            commands::auth::probe_server,
            commands::auth::login,
            commands::auth::quick_connect_enabled,
            commands::auth::quick_connect_start,
            commands::auth::quick_connect_poll,
            commands::auth::quick_connect_authorize,
            commands::auth::switch_account,
            commands::auth::remove_account,
            commands::auth::logout,
            commands::auth::session_snapshot,
            commands::auth::set_manual_local_url,
            commands::auth::refresh_route,
            commands::auth::check_speed,
            commands::auth::profile_has_pin,
            commands::auth::set_profile_pin,
            commands::auth::verify_profile_pin,
            commands::auth::remove_profile_pin,
            // Library & Browsing
            commands::library::get_user_views,
            commands::library::get_home_sections,
            commands::library::get_items,
            commands::library::browse_items,
            commands::library::get_genres,
            commands::library::search_items,
            commands::library::recent_searches,
            commands::library::clear_recent_searches,
            commands::library::get_item,
            commands::library::get_seasons,
            commands::library::get_episodes,
            commands::library::get_similar,
            commands::library::get_special_features,
            commands::library::get_additional_parts,
            commands::library::set_favorite,
            commands::library::mark_played,
            commands::library::get_album_tracks,
            commands::library::get_artist_albums,
            commands::library::get_music_genres,
            commands::library::get_songs,
            commands::library::get_album_artists,
            commands::library::get_playlist_items,
            commands::library::get_live_channels,
            commands::library::get_live_guide,
            commands::library::get_studio_catalog,
            commands::library::get_rewind,
            // Video Player
            commands::player::play_video,
            commands::player::apply_player_surface,
            commands::player::player_snapshot,
            commands::player::player_toggle_pause,
            commands::player::player_set_paused,
            commands::player::player_seek,
            commands::player::player_skip_relative,
            commands::player::player_set_rate,
            commands::player::player_set_quality,
            commands::player::player_send_report,
            commands::player::player_set_volume,
            commands::player::player_toggle_mute,
            commands::player::player_set_audio_track,
            commands::player::player_set_subtitle_track,
            commands::player::player_set_audio_delay,
            commands::player::player_set_sub_delay,
            commands::player::player_set_aspect,
            commands::player::player_set_zoom,
            commands::player::player_toggle_deinterlace,
            commands::player::player_toggle_night_mode,
            commands::player::player_toggle_passthrough,
            commands::player::player_set_sleep_timer,
            commands::player::player_dismiss_still_watching,
            commands::player::player_user_activity,
            commands::player::player_skip_segment,
            commands::player::player_play_next_episode,
            commands::player::player_play_previous_episode,
            commands::player::player_stop,
            commands::player::search_remote_subtitles,
            commands::player::download_remote_subtitle,
            commands::player::get_subtitle_style,
            commands::player::save_subtitle_style,
            // Audio Player & DJ
            commands::audio::audio_stations,
            commands::audio::audio_play_tracks,
            commands::audio::audio_play_station,
            commands::audio::audio_play_radio,
            commands::audio::audio_snapshot,
            commands::audio::audio_next,
            commands::audio::audio_previous,
            commands::audio::audio_toggle_pause,
            commands::audio::audio_seek,
            commands::audio::audio_set_volume,
            commands::audio::audio_set_shuffle,
            commands::audio::audio_cycle_repeat,
            commands::audio::audio_stop,
            commands::audio::audio_play_index,
            commands::audio::audio_remove_at,
            commands::audio::audio_move_item,
            commands::audio::audio_enqueue,
            commands::audio::audio_clear_upcoming,
            commands::audio::music_settings,
            commands::audio::music_set_settings,
            commands::audio::music_clear_cache,
            commands::audio::get_dj_voice_settings,
            commands::audio::save_dj_voice_settings,
            commands::audio::test_dj_voice,
            // Downloads
            commands::downloads::list_downloads,
            commands::downloads::start_download,
            commands::downloads::retry_download,
            commands::downloads::pause_download,
            commands::downloads::resume_download,
            commands::downloads::remove_download,
            commands::downloads::list_smart_rules,
            commands::downloads::set_smart_rule,
            commands::downloads::sync_offline_progress,
            // Seerr Requests
            commands::seerr::seerr_snapshot,
            commands::seerr::seerr_discover,
            commands::seerr::seerr_restore,
            commands::seerr::seerr_sign_in,
            commands::seerr::seerr_sign_out,
            commands::seerr::seerr_search,
            commands::seerr::seerr_trending,
            commands::seerr::seerr_request,
            commands::seerr::seerr_requests,
            commands::seerr::seerr_details,
            commands::seerr::seerr_approve,
            commands::seerr::seerr_decline,
            // Admin & Metadata Editor
            commands::admin::admin_is_admin,
            commands::admin::admin_sessions,
            commands::admin::admin_remote_playstate,
            commands::admin::admin_send_message,
            commands::admin::admin_server_info,
            commands::admin::admin_storage_info,
            commands::admin::admin_item_counts,
            commands::admin::admin_libraries,
            commands::admin::admin_scan_libraries,
            commands::admin::admin_refresh_item,
            commands::admin::admin_users,
            commands::admin::admin_update_user_policy,
            commands::admin::admin_scheduled_tasks,
            commands::admin::admin_run_task,
            commands::admin::admin_stop_task,
            commands::admin::admin_activity_log,
            commands::admin::admin_server_logs,
            commands::admin::admin_server_log_text,
            commands::admin::admin_devices,
            commands::admin::admin_delete_device,
            commands::admin::admin_plugins,
            commands::admin::admin_restart_server,
            commands::admin::admin_shutdown_server,
            commands::admin::admin_playback_reporting,
            commands::admin::admin_quick_connect,
            commands::admin::admin_create_user,
            commands::admin::admin_delete_user,
            commands::admin::admin_set_user_password,
            commands::admin::admin_parental_ratings,
            commands::admin::admin_set_plugin_enabled,
            commands::admin::admin_feedback,
            commands::admin::admin_feedback_done,
            commands::admin::admin_activity_page,
            commands::admin::admin_server_configuration,
            commands::admin::open_in_browser,
            commands::admin::meta_identifiable_types,
            commands::admin::meta_raw_item,
            commands::admin::meta_editor_info,
            commands::admin::meta_save_diff,
            commands::admin::meta_remote_search,
            commands::admin::meta_apply_remote_search,
            commands::admin::meta_list_images,
            commands::admin::meta_remote_images,
            commands::admin::meta_download_remote_image,
            commands::admin::meta_delete_image,
            // Book Reader
            commands::reader::reader_open_book,
            commands::reader::reader_get_position,
            commands::reader::reader_save_position,
            commands::reader::reader_font_scale,
            commands::reader::reader_set_font_scale,
            // SyncPlay
            commands::syncplay::syncplay_status,
            commands::syncplay::syncplay_list_groups,
            commands::syncplay::syncplay_create_group,
            commands::syncplay::syncplay_set_queue,
            commands::syncplay::syncplay_join,
            commands::syncplay::syncplay_leave,
            commands::syncplay::syncplay_pause,
            commands::syncplay::syncplay_unpause,
            commands::syncplay::syncplay_seek,
            commands::syncplay::syncplay_sync_clock,
            // Settings & System
            commands::settings::get_all_settings,
            commands::settings::set_appearance,
            commands::settings::set_stream_prefs,
            commands::settings::set_playback_prefs,
            commands::settings::set_track_prefs,
            commands::settings::pull_track_prefs,
            commands::settings::read_server_defaults,
            commands::settings::write_server_defaults,
            commands::settings::clear_image_cache,
            commands::settings::get_licenses_components,
            commands::system::app_info,
            commands::system::window_set_fullscreen,
            commands::system::window_is_fullscreen,
            commands::system::window_minimize,
            commands::system::window_toggle_maximize,
            commands::system::window_is_maximized,
            commands::system::window_close,
            commands::system::window_start_dragging,
            commands::system::window_outer_position,
            commands::system::window_set_position,
            commands::system::window_set_aspect_lock,
        ])
        .run(tauri::generate_context!())
        .expect("error while running Huefin desktop application");
}
