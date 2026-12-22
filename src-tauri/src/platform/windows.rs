use tauri::{App, Builder, WebviewWindow, Wry};

use super::Result;

pub fn configure_builder(builder: Builder<Wry>) -> Builder<Wry> {
    builder
}

pub fn configure_app(_app: &mut App) {}

pub fn prepare_overlay(window: &WebviewWindow) -> Result<()> {
    window.set_ignore_cursor_events(true)?;
    Ok(())
}

pub fn show_overlay(window: &WebviewWindow) -> Result<()> {
    window.show()?;
    Ok(())
}
