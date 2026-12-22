//! Everything the app needs from the operating system.

use std::error::Error;

#[cfg(target_os = "macos")]
mod macos;
#[cfg(target_os = "macos")]
pub use macos::*;

#[cfg(target_os = "windows")]
mod windows;
#[cfg(target_os = "windows")]
pub use windows::*;

pub type Result<T> = std::result::Result<T, Box<dyn Error>>;
