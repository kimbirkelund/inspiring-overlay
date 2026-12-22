use overlay_core::paths::BaseDirs;
use tauri::{App, Builder, Manager, WebviewWindow, Wry};

use super::Result;

pub fn configure_builder(builder: Builder<Wry>) -> Builder<Wry> {
    builder
}

pub fn configure_app(_app: &mut App) {}

pub fn base_dirs(app: &App) -> Result<BaseDirs> {
    Ok(BaseDirs::Windows {
        home: app.path().home_dir()?,
        local_app_data: app.path().local_data_dir()?,
    })
}

pub fn prepare_overlay(window: &WebviewWindow) -> Result<()> {
    window.set_ignore_cursor_events(true)?;
    Ok(())
}

pub fn show_overlay(window: &WebviewWindow) -> Result<()> {
    window.show()?;
    Ok(())
}
