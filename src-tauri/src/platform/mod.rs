//! Everything the app needs from the operating system.
//!
//! Positions and sizes on screen are in the units of the system's own window list: points on macOS,
//! physical pixels on Windows. The origin is the top-left corner of the primary screen.

use std::error::Error;
use std::sync::mpsc;

use overlay_core::geometry::{Rect, Size, overlay_frame};
use tauri::WebviewWindow;

#[cfg(target_os = "macos")]
mod macos;
#[cfg(target_os = "macos")]
pub use macos::*;

#[cfg(target_os = "windows")]
mod windows;
#[cfg(target_os = "windows")]
pub use windows::*;

pub type Result<T> = std::result::Result<T, Box<dyn Error>>;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Shown {
    /// The number or handle the system knows the window by.
    pub window: u64,
    pub frame: Rect,
}

/// Runs `action` on the main thread and waits for it, so the main thread must not be waiting for
/// the caller.
fn on_main_thread<T: Send + 'static>(
    window: &WebviewWindow,
    action: impl FnOnce(&WebviewWindow) -> Result<T> + Send + 'static,
) -> Result<T> {
    let (sender, receiver) = mpsc::channel();
    let target = window.clone();
    window.run_on_main_thread(move || {
        let _ = sender.send(action(&target).map_err(|error| error.to_string()));
    })?;
    Ok(receiver
        .recv()
        .map_err(|_| "the app stopped before the window was updated")??)
}

/// The overlay's frame in physical pixels, and the primary screen's scale factor. `content` is in
/// the page's own, unscaled pixels.
fn physical_frame(window: &WebviewWindow, content: Size) -> Result<(Rect, f64)> {
    let monitor = window.primary_monitor()?.ok_or("there is no screen")?;
    let scale = monitor.scale_factor();
    let area = monitor.work_area();
    let work_area = Rect {
        x: area.position.x.into(),
        y: area.position.y.into(),
        width: area.size.width.into(),
        height: area.size.height.into(),
    };
    let content = Size {
        width: content.width * scale,
        height: content.height * scale,
    };
    let frame = overlay_frame(work_area, monitor.size().height.into(), content);
    Ok((to_whole_pixels(frame), scale))
}

/// Grows the frame to whole pixels, keeping its bottom-left corner.
fn to_whole_pixels(frame: Rect) -> Rect {
    let height = frame.height.ceil();
    Rect {
        x: frame.x,
        y: frame.y + frame.height - height,
        width: frame.width.ceil(),
        height,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_frame_grows_to_whole_pixels_from_its_bottom_left_corner() {
        let frame = Rect {
            x: -100.0,
            y: 49.75,
            width: 80.5,
            height: 50.25,
        };

        assert_eq!(
            to_whole_pixels(frame),
            Rect {
                x: -100.0,
                y: 49.0,
                width: 81.0,
                height: 51.0,
            }
        );
    }
}
