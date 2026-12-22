use std::process::Command;
use std::time::Duration;

use objc2_app_kit::{NSApplicationActivationPolicy, NSRunningApplication};
use objc2_core_foundation::{
    CFArray, CFDictionary, CFNotificationCenter, CFNumber, CFRetained, CFString, CFType,
};
use objc2_core_graphics::{
    CGDisplayBounds, CGEventSource, CGEventSourceStateID, CGEventType, CGMainDisplayID,
    CGWindowLevelForKey, CGWindowLevelKey, CGWindowListCopyWindowInfo, CGWindowListOption,
    kCGWindowLayer, kCGWindowNumber,
};
use serde_json::Value;

use super::{Foreground, poll_for};

/// Changes with every click and key press.
pub fn input_mark() -> u32 {
    [
        CGEventType::KeyDown,
        CGEventType::FlagsChanged,
        CGEventType::LeftMouseDown,
        CGEventType::RightMouseDown,
        CGEventType::OtherMouseDown,
    ]
    .into_iter()
    .map(|kind| {
        CGEventSource::counter_for_event_type(CGEventSourceStateID::CombinedSessionState, kind)
    })
    .fold(0, u32::wrapping_add)
}

/// Asks the system through a tool, because AppKit only keeps up with changes on a main thread that
/// runs an event loop.
pub fn foreground() -> Option<Foreground> {
    let ask = |arguments: &[&str]| {
        let output = Command::new("lsappinfo").args(arguments).output().unwrap();
        String::from_utf8(output.stdout).unwrap()
    };
    let front = ask(&["front"]);
    let pid = ask(&["info", "-only", "pid", front.trim()]);
    // Written as `"pid"=1` or `pid = 1`, depending on what the caller may see.
    let digits: String = pid
        .split_once("pid")?
        .1
        .trim_start_matches(['"', '=', ' '])
        .chars()
        .take_while(char::is_ascii_digit)
        .collect();
    Some(Foreground {
        pid: digits.parse().ok()?,
        window: 0,
    })
}

pub fn post_unlock(_pid: u32) {
    let center = CFNotificationCenter::distributed_center().unwrap();
    let name = CFString::from_static_str("com.apple.screenIsUnlocked");
    // SAFETY: the object and the user info may be null.
    unsafe { center.post_notification(Some(&name), std::ptr::null(), None, true) };
}

pub fn check_traits(pid: u32, shown: &Value) -> Result<(), String> {
    let window = shown["window"].as_i64().unwrap();

    // The window server lists a new window a moment after the app has ordered it in.
    let mut level = None;
    poll_for(Duration::from_secs(1), || {
        level = level_on_screen(window);
        level.is_some()
    });
    let level = level.ok_or("the window is not on screen")?;
    let screen_saver = CGWindowLevelForKey(CGWindowLevelKey::ScreenSaverWindowLevelKey);
    if level < screen_saver.into() {
        return Err(format!(
            "not top-most: level {level}, expected at least {screen_saver}"
        ));
    }

    let length = |name: &str| shown["frame"][name].as_f64().unwrap();
    let screen_height = CGDisplayBounds(CGMainDisplayID()).size.height;
    let x = length("x") + length("width") / 2.0;
    let y = screen_height - (length("y") + length("height") / 2.0);
    match window_hit_by_click(x, y) {
        0 => return Err("cannot tell which window a click would hit".into()),
        hit if hit == window => {
            return Err("not click-through: a click would hit the window".into());
        }
        _ => {}
    }
    // Once the window is gone, a click hits whatever was behind it.
    level_on_screen(window).ok_or("the window left the screen during the check")?;

    // Stands in for the window's own non-activating style, which other processes cannot read.
    // For a millisecond or two after any app starts or quits, such as the one asked above, AppKit
    // finds no process at all.
    let mut app = None;
    poll_for(Duration::from_secs(1), || {
        app = NSRunningApplication::runningApplicationWithProcessIdentifier(pid as i32);
        app.is_some()
    });
    let app = app.ok_or("the app is not known to the system")?;
    let policy = app.activationPolicy();
    if policy != NSApplicationActivationPolicy::Accessory {
        return Err(format!("the app activates like a regular one: {policy:?}"));
    }
    Ok(())
}

/// The origin is the bottom-left corner of the primary screen. Asks from a process of its own,
/// because the answer is always zero in one that is not an AppKit app.
fn window_hit_by_click(x: f64, y: f64) -> i64 {
    let script = format!(
        "ObjC.import('AppKit'); $.NSApplication.sharedApplication; \
         $.NSWindow.windowNumberAtPointBelowWindowWithWindowNumber($.NSMakePoint({x}, {y}), 0)"
    );
    let output = Command::new("osascript")
        .args(["-l", "JavaScript", "-e", &script])
        .output()
        .unwrap();
    String::from_utf8(output.stdout)
        .unwrap()
        .trim()
        .parse()
        .unwrap_or(0)
}

fn level_on_screen(window: i64) -> Option<i64> {
    let windows = CGWindowListCopyWindowInfo(CGWindowListOption::OptionOnScreenOnly, 0)?;
    // SAFETY: the documented contents of the list.
    let windows: CFRetained<CFArray<CFDictionary<CFString, CFType>>> =
        unsafe { CFRetained::cast_unchecked(windows) };
    // SAFETY: constants of the system.
    let (number_key, level_key) = unsafe { (kCGWindowNumber, kCGWindowLayer) };
    let number = |info: &CFDictionary<CFString, CFType>, key: &CFString| {
        info.get(key)?.downcast_ref::<CFNumber>()?.as_i64()
    };
    windows
        .iter()
        .find(|info| number(info, number_key) == Some(window))
        .and_then(|info| number(&info, level_key))
}
