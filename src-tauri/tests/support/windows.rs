use inspiring_overlay_lib::platform::SESSION_WINDOW_CLASS;
use serde_json::Value;
use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
use windows::Win32::UI::Input::KeyboardAndMouse::{GetLastInputInfo, LASTINPUTINFO};
use windows::Win32::UI::WindowsAndMessaging::{
    FindWindowExW, GWL_EXSTYLE, GetForegroundWindow, GetWindowLongPtrW, GetWindowThreadProcessId,
    HWND_MESSAGE, IsWindowVisible, PostMessageW, WINDOW_EX_STYLE, WM_WTSSESSION_CHANGE,
    WS_EX_LAYERED, WS_EX_NOACTIVATE, WS_EX_TOPMOST, WS_EX_TRANSPARENT, WTS_SESSION_UNLOCK,
};
use windows::core::PCWSTR;

use super::Foreground;

/// Changes with every input, pointer movement included.
pub fn input_mark() -> u32 {
    let mut info = LASTINPUTINFO {
        cbSize: size_of::<LASTINPUTINFO>() as u32,
        ..Default::default()
    };
    // SAFETY: `info` outlives the call and knows its size.
    unsafe { GetLastInputInfo(&mut info) }.ok().unwrap();
    info.dwTime
}

/// Nothing is in the foreground while it moves from one window to another.
pub fn foreground() -> Option<Foreground> {
    // SAFETY: takes no arguments.
    let window = unsafe { GetForegroundWindow() };
    (!window.is_invalid()).then(|| Foreground {
        pid: owner(window),
        window: window.0 as u64,
    })
}

/// Does nothing until the app has made its session window.
pub fn post_unlock(pid: u32) {
    let mut previous = None;
    // SAFETY: the class name is static, and the handles come from the system.
    while let Ok(window) = unsafe {
        FindWindowExW(
            Some(HWND_MESSAGE),
            previous,
            SESSION_WINDOW_CLASS,
            PCWSTR::null(),
        )
    } {
        if owner(window) == pid {
            let unlock = WPARAM(WTS_SESSION_UNLOCK as usize);
            unsafe { PostMessageW(Some(window), WM_WTSSESSION_CHANGE, unlock, LPARAM(0)) }.unwrap();
            return;
        }
        previous = Some(window);
    }
}

pub fn check_traits(pid: u32, shown: &Value) -> Result<(), String> {
    let window = HWND(shown["window"].as_u64().unwrap() as *mut _);
    if owner(window) != pid {
        return Err("the window is not the app's".into());
    }
    // SAFETY: a handle that is no longer valid only makes the calls fail.
    let (visible, style) = unsafe {
        (
            IsWindowVisible(window).as_bool(),
            WINDOW_EX_STYLE(GetWindowLongPtrW(window, GWL_EXSTYLE) as u32),
        )
    };
    if !visible {
        return Err("the window is not on screen".into());
    }
    for (trait_name, expected) in [
        ("no-activate", WS_EX_NOACTIVATE),
        ("top-most", WS_EX_TOPMOST),
        ("click-through", WS_EX_TRANSPARENT | WS_EX_LAYERED),
    ] {
        if !style.contains(expected) {
            return Err(format!("not {trait_name}: extended style {:#x}", style.0));
        }
    }
    Ok(())
}

fn owner(window: HWND) -> u32 {
    let mut pid = 0;
    // SAFETY: `pid` outlives the call.
    unsafe { GetWindowThreadProcessId(window, Some(&mut pid)) };
    pid
}
