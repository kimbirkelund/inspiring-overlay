use std::fs::{self, OpenOptions};
use std::io::{self, Write};
use std::path::Path;
use std::sync::{Arc, Mutex, PoisonError};

use file_rotate::compression::Compression;
use file_rotate::suffix::AppendCount;
use file_rotate::{ContentLimit, FileRotate};
use jiff::Timestamp;
use overlay_core::events::Event;
use serde::Serialize;

pub const FILE_NAME: &str = "inspiring-overlay.log";
pub const MAX_BYTES: usize = 5_000_000;
pub const ROLLED_FILES: usize = 5;

#[derive(Serialize)]
struct Line<'a> {
    timestamp: String,
    #[serde(flatten)]
    event: &'a Event,
}

/// Clones write to the same file.
#[derive(Clone)]
pub struct Log {
    file: Arc<Mutex<FileRotate<AppendCount>>>,
}

impl Log {
    /// Rolls the file over between lines, once it is larger than `max_bytes`.
    pub fn open(directory: &Path, max_bytes: usize) -> io::Result<Self> {
        let path = directory.join(FILE_NAME);
        // FileRotate panics on a missing directory and hides a file it cannot open.
        fs::create_dir_all(directory)?;
        OpenOptions::new().create(true).append(true).open(&path)?;
        let file = FileRotate::new(
            path,
            AppendCount::new(ROLLED_FILES),
            ContentLimit::BytesSurpassed(max_bytes),
            Compression::None,
            None,
        );
        Ok(Self {
            file: Arc::new(Mutex::new(file)),
        })
    }

    pub fn write(&self, event: &Event) {
        if let Err(error) = self.try_write(event) {
            eprintln!("cannot write to the log: {error}");
        }
    }

    fn try_write(&self, event: &Event) -> io::Result<()> {
        let mut line = serde_json::to_vec(&Line {
            timestamp: format!("{:.3}", Timestamp::now()),
            event,
        })?;
        line.push(b'\n');
        self.file
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .write_all(&line)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use overlay_core::state::HideReason;

    #[test]
    fn a_line_is_the_event_with_a_timestamp() {
        let line = serde_json::to_value(Line {
            timestamp: "now".into(),
            event: &Event::OverlayHidden {
                reason: HideReason::Key,
            },
        })
        .unwrap();

        assert_eq!(
            line,
            serde_json::json!({"timestamp": "now", "event": "overlay.hidden", "reason": "key"})
        );
    }
}
