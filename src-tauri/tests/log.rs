use std::fs;
use std::path::Path;

use inspiring_overlay_lib::logging::{FILE_NAME, Log, MAX_BYTES, ROLLED_FILES};
use overlay_core::events::Event;

const MEGABYTE: usize = 1_000_000;

/// The number each line in the file starts its message with.
fn numbers(path: &Path) -> Vec<usize> {
    fs::read_to_string(path)
        .unwrap()
        .lines()
        .map(|line| {
            let line: serde_json::Value = serde_json::from_str(line).unwrap();
            let message = line["message"].as_str().unwrap();
            message.split_once(' ').unwrap().0.parse().unwrap()
        })
        .collect()
}

// X-1
#[test]
#[ignore = "integration"]
fn the_log_rolls_at_the_size_limit_and_keeps_the_newest_lines() {
    let directory = Path::new(env!("CARGO_TARGET_TMPDIR")).join("log-rolls");
    let _ = fs::remove_dir_all(&directory);
    let log = Log::open(&directory, MAX_BYTES).unwrap();
    let write = |number: usize| {
        let padding = "x".repeat(MEGABYTE);
        log.write(&Event::Error {
            message: format!("{number} {padding}"),
        });
    };
    let current = directory.join(FILE_NAME);
    let rolled = |index: usize| directory.join(format!("{FILE_NAME}.{index}"));
    let lines_per_file = MAX_BYTES / MEGABYTE;

    for number in 0..lines_per_file - 1 {
        write(number);
    }
    assert!(!rolled(1).exists(), "rolled below the limit");

    let files = ROLLED_FILES + 2;
    for number in lines_per_file - 1..files * lines_per_file + 1 {
        write(number);
    }

    assert_eq!(
        fs::read_dir(&directory).unwrap().count(),
        ROLLED_FILES + 1,
        "files kept"
    );
    assert_eq!(numbers(&current), [files * lines_per_file]);
    for index in 1..=ROLLED_FILES {
        let first = (files - index) * lines_per_file;
        let expected: Vec<_> = (first..first + lines_per_file).collect();
        assert_eq!(numbers(&rolled(index)), expected, "rolled file {index}");
    }
    fs::remove_dir_all(&directory).unwrap();
}
