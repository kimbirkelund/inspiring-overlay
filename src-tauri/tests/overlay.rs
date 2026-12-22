#![cfg(any(target_os = "macos", target_os = "windows"))]

mod support;

use std::time::Duration;

use support::platform;
use support::{Attempt, ForegroundWatch, Instance, exclusively};

// ROV-4, ROV-5, ROV-8
#[test]
#[ignore = "integration"]
fn the_shown_window_is_top_most_click_through_and_does_not_activate() {
    exclusively(|| {
        let mut app = Instance::start();
        let input = platform::input_mark();
        let shown = app.show();
        match platform::check_traits(app.pid(), &shown) {
            Ok(()) => Attempt::Passed,
            Err(_) if app.was_hidden() && platform::input_mark() != input => {
                Attempt::Disturbed("input hid the overlay".into())
            }
            Err(problem) => panic!("{problem}"),
        }
    });
}

// ROV-5
#[test]
#[ignore = "integration"]
fn showing_keeps_the_foreground_app() {
    exclusively(|| {
        let input = platform::input_mark();
        let watch = ForegroundWatch::start();
        let mut app = Instance::start();
        app.show();
        let seen = watch.stop_after(Duration::from_secs(1));

        let own = app.launched();
        assert!(
            !seen.iter().any(|front| own.contains(&front.pid)),
            "the app came to the foreground: {seen:?}, own processes {own:?}"
        );
        match seen[..] {
            [_] => Attempt::Passed,
            _ if platform::input_mark() != input => {
                Attempt::Disturbed(format!("the foreground changed with input: {seen:?}"))
            }
            _ => panic!("the foreground changed without any input: {seen:?}"),
        }
    });
}

// ROV-1
#[test]
#[ignore = "integration"]
fn an_unlock_reaches_the_unlock_handler() {
    exclusively(|| {
        let app = Instance::start();
        let unlock = || platform::post_unlock(app.pid());
        app.wait_for("overlay.shown", unlock, |_| true);
        // Names the trigger, which the line above does not.
        app.wait_for("trigger.ignored", unlock, |event| {
            event["trigger"] == "unlock"
        });
        Attempt::Passed
    });
}
