use std::sync::mpsc;

use overlay_core::paths::BaseDirs;
use tauri::{ActivationPolicy, App, Builder, Manager, WebviewWindow, Wry};
use tauri_nspanel::{
    CollectionBehavior, ManagerExt, PanelLevel, StyleMask, WebviewWindowExt, tauri_panel,
};

tauri_panel! {
    panel!(OverlayPanel {
        config: {
            can_become_key_window: false,
            can_become_main_window: false,
            hides_on_deactivate: false
        }
    })
}

pub fn configure_builder(builder: Builder<Wry>) -> Builder<Wry> {
    builder
        .plugin(tauri_nspanel::init())
        .activate_ignoring_other_apps(false)
}

/// Must run before the event loop starts: launching with the default policy activates the app.
pub fn configure_app(app: &mut App) {
    app.set_activation_policy(ActivationPolicy::Accessory);
}

pub fn base_dirs(app: &App) -> super::Result<BaseDirs> {
    Ok(BaseDirs::MacOs {
        home: app.path().home_dir()?,
    })
}

pub fn prepare_overlay(window: &WebviewWindow) -> super::Result<()> {
    let panel = window.to_panel::<OverlayPanel<Wry>>()?;
    panel.add_style_mask(StyleMask::empty().nonactivating_panel().into())?;
    panel.set_level(PanelLevel::ScreenSaver.value());
    panel.set_collection_behavior(
        CollectionBehavior::new()
            .can_join_all_spaces()
            .full_screen_auxiliary()
            .stationary()
            .ignores_cycle()
            .into(),
    );
    window.set_ignore_cursor_events(true)?;
    Ok(())
}

/// Orders the panel in directly, because showing it through Tauri activates the app.
///
/// Callable from any thread. Blocks until the main thread has shown the panel, so the main thread
/// must not be waiting for the caller.
pub fn show_overlay(window: &WebviewWindow) -> super::Result<()> {
    let (sender, receiver) = mpsc::channel();
    let target = window.clone();
    window.run_on_main_thread(move || {
        let shown = target
            .get_webview_panel(target.label())
            .map(|panel| panel.show())
            .map_err(|error| format!("the overlay panel is missing: {error:?}"));
        let _ = sender.send(shown);
    })?;
    receiver
        .recv()
        .map_err(|_| "the app stopped before the overlay was shown")??;
    Ok(())
}
