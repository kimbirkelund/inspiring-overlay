use std::cell::OnceCell;
use std::sync::mpsc;
use std::thread;

use ::windows::Win32::Foundation::{HINSTANCE, HWND, LPARAM, LRESULT, RECT, WPARAM};
use ::windows::Win32::System::LibraryLoader::GetModuleHandleW;
use ::windows::Win32::System::RemoteDesktop::{
    NOTIFY_FOR_THIS_SESSION, WTSRegisterSessionNotification,
};
use ::windows::Win32::UI::Input::KeyboardAndMouse::GetAsyncKeyState;
use ::windows::Win32::UI::WindowsAndMessaging::{
    CallNextHookEx, CreateWindowExW, DefWindowProcW, DispatchMessageW, GWL_EXSTYLE, GetMessageW,
    GetWindowLongPtrW, GetWindowRect, HC_ACTION, HWND_MESSAGE, HWND_TOPMOST, KBDLLHOOKSTRUCT, MSG,
    MSLLHOOKSTRUCT, RegisterClassW, SW_HIDE, SW_SHOWNA, SWP_NOACTIVATE, SetWindowLongPtrW,
    SetWindowPos, SetWindowsHookExW, ShowWindow, WH_KEYBOARD_LL, WH_MOUSE_LL, WINDOW_EX_STYLE,
    WINDOW_STYLE, WM_KEYDOWN, WM_LBUTTONDOWN, WM_MBUTTONDOWN, WM_RBUTTONDOWN, WM_SYSKEYDOWN,
    WM_WTSSESSION_CHANGE, WM_XBUTTONDOWN, WNDCLASSW, WS_EX_APPWINDOW, WS_EX_NOACTIVATE,
    WS_EX_TOOLWINDOW, WTS_SESSION_UNLOCK,
};
use ::windows::core::{self, PCWSTR, w};
use overlay_core::events::Permission;
use overlay_core::geometry::{Point, Rect, Size};
use overlay_core::paths::BaseDirs;
use tauri::{App, Builder, Manager, WebviewWindow, Wry};

use super::{Result, Shown, on_main_thread, physical_frame};

/// The class of the message-only window that receives session changes.
pub const SESSION_WINDOW_CLASS: PCWSTR = w!("InspiringOverlaySession");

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

// Tauri's handle type comes from the older `windows` crate it depends on.
fn handle_of(window: &WebviewWindow) -> Result<HWND> {
    Ok(HWND(window.hwnd()?.0))
}

pub fn prepare_overlay(window: &WebviewWindow) -> Result<()> {
    // Rewrites the extended style, so it comes first.
    window.set_ignore_cursor_events(true)?;
    let handle = handle_of(window)?;
    // SAFETY: the handle belongs to a live window of this process.
    unsafe {
        let style = WINDOW_EX_STYLE(GetWindowLongPtrW(handle, GWL_EXSTYLE) as u32);
        let style = (style & !WS_EX_APPWINDOW) | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW;
        SetWindowLongPtrW(handle, GWL_EXSTYLE, style.0 as isize);
    }
    Ok(())
}

/// Sizes and places the window and shows it directly, because showing it through Tauri activates
/// it. Callable from any thread, but blocks until the main thread has done it.
pub fn show_overlay(window: &WebviewWindow, content: Size) -> Result<Shown> {
    on_main_thread(window, move |window| {
        let handle = handle_of(window)?;
        let (frame, _) = physical_frame(window, content)?;
        let place = || {
            // SAFETY: the handle belongs to a live window of this process.
            unsafe {
                SetWindowPos(
                    handle,
                    Some(HWND_TOPMOST),
                    frame.x as i32,
                    frame.y as i32,
                    frame.width as i32,
                    frame.height as i32,
                    SWP_NOACTIVATE,
                )
            }
        };
        place()?;
        // Arriving on a screen with another scale factor makes the window resize itself.
        place()?;
        let mut actual = RECT::default();
        // SAFETY: as above, and `actual` outlives the call.
        unsafe {
            let _ = ShowWindow(handle, SW_SHOWNA);
            GetWindowRect(handle, &mut actual)?;
        }
        Ok(Shown {
            window: handle.0 as u64,
            frame: Rect {
                x: actual.left.into(),
                y: actual.top.into(),
                width: (actual.right - actual.left).into(),
                height: (actual.bottom - actual.top).into(),
            },
        })
    })
}

/// Callable from any thread, but blocks until the main thread has done it.
pub fn hide_overlay(window: &WebviewWindow) -> Result<()> {
    on_main_thread(window, |window| {
        // SAFETY: the handle belongs to a live window of this process.
        let _ = unsafe { ShowWindow(handle_of(window)?, SW_HIDE) };
        Ok(())
    })
}

/// Observing keys needs no permission here.
pub fn missing_permission() -> Option<Permission> {
    None
}

// The system calls hooks and window procedures on the thread that installed them, so each finds its
// report there.
thread_local! {
    static ON_UNLOCK: OnceCell<Box<dyn Fn()>> = const { OnceCell::new() };
    static ON_CLICK: OnceCell<Box<dyn Fn(Point)>> = const { OnceCell::new() };
    static ON_KEY: OnceCell<Box<dyn Fn()>> = const { OnceCell::new() };
}

/// Calls `report` from a thread of its own at every unlock, for as long as the process lives.
pub fn observe_unlocks(report: impl Fn() + Send + Sync + 'static) -> Result<()> {
    on_message_loop(move || {
        ON_UNLOCK.with(|cell| cell.set(Box::new(report)).ok());
        let instance = module()?;
        let class = WNDCLASSW {
            lpfnWndProc: Some(session_window),
            hInstance: instance,
            lpszClassName: SESSION_WINDOW_CLASS,
            ..Default::default()
        };
        // SAFETY: the class name and procedure are static.
        unsafe {
            // Fails if the class exists, which is fine, and otherwise makes the next call fail.
            RegisterClassW(&class);
            let window = CreateWindowExW(
                WINDOW_EX_STYLE::default(),
                SESSION_WINDOW_CLASS,
                PCWSTR::null(),
                WINDOW_STYLE::default(),
                0,
                0,
                0,
                0,
                Some(HWND_MESSAGE),
                None,
                Some(instance),
                None,
            )?;
            WTSRegisterSessionNotification(window, NOTIFY_FOR_THIS_SESSION)
        }
    })
}

/// Calls `report` from a thread of its own with the position of every click, for as long as the
/// process lives.
pub fn observe_clicks(report: impl Fn(Point) + Send + Sync + 'static) -> Result<()> {
    on_message_loop(move || {
        ON_CLICK.with(|cell| cell.set(Box::new(report)).ok());
        // SAFETY: the hook lives in this module, and this thread runs a message loop.
        unsafe { SetWindowsHookExW(WH_MOUSE_LL, Some(mouse_hook), Some(module()?), 0) }.map(|_| ())
    })
}

/// Calls `report` from a thread of its own at every key press, for as long as the process lives.
pub fn observe_keys(report: impl Fn() + Send + 'static) -> Result<()> {
    on_message_loop(move || {
        ON_KEY.with(|cell| cell.set(Box::new(report)).ok());
        // SAFETY: the hook lives in this module, and this thread runs a message loop.
        unsafe { SetWindowsHookExW(WH_KEYBOARD_LL, Some(key_hook), Some(module()?), 0) }.map(|_| ())
    })
}

fn module() -> core::Result<HINSTANCE> {
    // SAFETY: asks for the running executable, which is always loaded.
    Ok(unsafe { GetModuleHandleW(None) }?.into())
}

/// Runs `install` on a new thread, which then handles messages until the process ends.
fn on_message_loop(install: impl FnOnce() -> core::Result<()> + Send + 'static) -> Result<()> {
    let (sender, receiver) = mpsc::channel();
    thread::spawn(move || {
        let installed = install();
        let running = installed.is_ok();
        let _ = sender.send(installed);
        if !running {
            return;
        }
        let mut message = MSG::default();
        // SAFETY: `message` outlives both calls. The result is negative on an error.
        while unsafe { GetMessageW(&mut message, None, 0, 0) }.0 > 0 {
            unsafe { DispatchMessageW(&message) };
        }
    });
    Ok(receiver.recv()??)
}

unsafe extern "system" fn session_window(
    window: HWND,
    message: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    if message == WM_WTSSESSION_CHANGE {
        if wparam.0 as u32 == WTS_SESSION_UNLOCK {
            ON_UNLOCK.with(|cell| {
                if let Some(report) = cell.get() {
                    report();
                }
            });
        }
        return LRESULT(0);
    }
    // SAFETY: passes on what the system passed in.
    unsafe { DefWindowProcW(window, message, wparam, lparam) }
}

unsafe extern "system" fn mouse_hook(code: i32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    let button_down = matches!(
        wparam.0 as u32,
        WM_LBUTTONDOWN | WM_RBUTTONDOWN | WM_MBUTTONDOWN | WM_XBUTTONDOWN
    );
    if code == HC_ACTION as i32 && button_down {
        // SAFETY: with this code, the system passes a valid structure of this type.
        let position = unsafe { &*(lparam.0 as *const MSLLHOOKSTRUCT) }.pt;
        let point = Point {
            x: position.x.into(),
            y: position.y.into(),
        };
        ON_CLICK.with(|cell| {
            if let Some(report) = cell.get() {
                report(point);
            }
        });
    }
    // SAFETY: passes on what the system passed in.
    unsafe { CallNextHookEx(None, code, wparam, lparam) }
}

unsafe extern "system" fn key_hook(code: i32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    if code == HC_ACTION as i32 && matches!(wparam.0 as u32, WM_KEYDOWN | WM_SYSKEYDOWN) {
        // SAFETY: with this code, the system passes a valid structure of this type.
        let key = unsafe { &*(lparam.0 as *const KBDLLHOOKSTRUCT) }.vkCode;
        // The key state is updated after the hook, so a key that is down already is repeating.
        let repeating = unsafe { GetAsyncKeyState(key as i32) } < 0;
        if !repeating {
            ON_KEY.with(|cell| {
                if let Some(report) = cell.get() {
                    report();
                }
            });
        }
    }
    // SAFETY: passes on what the system passed in.
    unsafe { CallNextHookEx(None, code, wparam, lparam) }
}
