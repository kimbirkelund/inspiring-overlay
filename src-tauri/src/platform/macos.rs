use std::cell::{Cell, OnceCell};
use std::ffi::c_void;
use std::mem;
use std::ptr::{self, NonNull};
use std::sync::mpsc;
use std::thread;

use block2::RcBlock;
use objc2::MainThreadMarker;
use objc2_app_kit::{NSEvent, NSEventMask, NSScreen};
use objc2_core_foundation::{
    CFDictionary, CFMachPort, CFNotificationCenter, CFNotificationName,
    CFNotificationSuspensionBehavior, CFRetained, CFRunLoop, CFString, kCFRunLoopCommonModes,
};
use objc2_core_graphics::{
    CGEvent, CGEventField, CGEventFlags, CGEventSource, CGEventSourceStateID, CGEventTapLocation,
    CGEventTapOptions, CGEventTapPlacement, CGEventTapProxy, CGEventType,
    CGPreflightListenEventAccess,
};
use objc2_foundation::{NSPoint, NSRect, NSSize};
use overlay_core::events::Permission;
use overlay_core::geometry::{Point, Rect, Size};
use overlay_core::paths::BaseDirs;
use tauri::{ActivationPolicy, App, Builder, Manager, WebviewWindow, Wry};
use tauri_nspanel::{
    CollectionBehavior, ManagerExt, PanelHandle, PanelLevel, StyleMask, WebviewWindowExt,
};

use panel::OverlayPanel;

use super::{Shown, on_main_thread, physical_frame};

/// A module of its own, because the macro imports names of its choosing.
mod panel {
    tauri_nspanel::tauri_panel! {
        panel!(OverlayPanel {
            config: {
                can_become_key_window: false,
                can_become_main_window: false,
                hides_on_deactivate: false
            }
        })
    }
}

pub fn configure_builder(builder: Builder<Wry>) -> Builder<Wry> {
    builder
        .plugin(tauri_nspanel::init())
        .activate_ignoring_other_apps(false)
}

/// Must run before the event loop starts: launching with the default policy activates the app.
pub fn configure_app(app: &mut App) {
    app.set_activation_policy(ActivationPolicy::Accessory);
}

pub fn base_dirs(app: &App) -> super::Result<BaseDirs> {
    Ok(BaseDirs::MacOs {
        home: app.path().home_dir()?,
    })
}

pub fn prepare_overlay(window: &WebviewWindow) -> super::Result<()> {
    let panel = window.to_panel::<OverlayPanel<Wry>>()?;
    panel.add_style_mask(StyleMask::empty().nonactivating_panel().into())?;
    panel.set_level(PanelLevel::ScreenSaver.value());
    panel.set_collection_behavior(
        CollectionBehavior::new()
            .can_join_all_spaces()
            .full_screen_auxiliary()
            .stationary()
            .ignores_cycle()
            .into(),
    );
    window.set_ignore_cursor_events(true)?;
    Ok(())
}

/// Sizes and places the panel and orders it in directly, because showing it through Tauri activates
/// the app. Callable from any thread, but blocks until the main thread has done it.
pub fn show_overlay(window: &WebviewWindow, content: Size) -> super::Result<Shown> {
    on_main_thread(window, move |window| {
        let handle = overlay_panel(window)?;
        let panel = handle.as_panel();
        let primary_height = primary_screen_height()?;
        let (frame, scale) = physical_frame(window, content)?;
        let size = NSSize::new(frame.width / scale, frame.height / scale);
        let bottom = primary_height - (frame.y / scale + size.height);
        panel.setFrame_display(
            NSRect::new(NSPoint::new(frame.x / scale, bottom), size),
            true,
        );
        handle.show();

        let actual = panel.frame();
        let top_left = Point::from_bottom_left(
            actual.origin.x,
            actual.origin.y + actual.size.height,
            primary_height,
        );
        Ok(Shown {
            window: panel.windowNumber().try_into()?,
            frame: Rect {
                x: top_left.x,
                y: top_left.y,
                width: actual.size.width,
                height: actual.size.height,
            },
        })
    })
}

/// Callable from any thread, but blocks until the main thread has done it.
pub fn hide_overlay(window: &WebviewWindow) -> super::Result<()> {
    on_main_thread(window, |window| {
        overlay_panel(window)?.hide();
        Ok(())
    })
}

fn overlay_panel(window: &WebviewWindow) -> super::Result<PanelHandle<Wry>> {
    window
        .get_webview_panel(window.label())
        .map_err(|error| format!("the overlay panel is missing: {error:?}").into())
}

/// The primary screen is the one whose bottom-left corner is the origin of AppKit's coordinates.
fn primary_screen_height() -> super::Result<f64> {
    let main_thread = MainThreadMarker::new().ok_or("not on the main thread")?;
    let screen = NSScreen::screens(main_thread)
        .firstObject()
        .ok_or("there is no screen")?;
    Ok(screen.frame().size.height)
}

/// The permission the app lacks for [`observe_keys`]. Does not prompt the user.
pub fn missing_permission() -> Option<Permission> {
    (!CGPreflightListenEventAccess()).then_some(Permission::InputMonitoring)
}

/// Calls `report` from the main run loop at every unlock, for as long as the process lives.
pub fn observe_unlocks(report: impl Fn() + Send + Sync + 'static) -> super::Result<()> {
    let center = CFNotificationCenter::distributed_center().ok_or("no notification center")?;
    let report: &'static Report = Box::leak(Box::new(Report(Box::new(report))));
    // Delivery is otherwise held back while the app is inactive, which it always is.
    let delivery = CFNotificationSuspensionBehavior::DeliverImmediately;
    // SAFETY: `unlocked` expects the observer to be a `Report`, and this one is never freed.
    unsafe {
        center.add_observer(
            ptr::from_ref(report).cast(),
            Some(unlocked),
            Some(&CFString::from_static_str(UNLOCKED)),
            ptr::null(),
            delivery,
        );
    }
    Ok(())
}

const UNLOCKED: &str = "com.apple.screenIsUnlocked";

struct Report(Box<dyn Fn() + Send + Sync>);

unsafe extern "C-unwind" fn unlocked(
    _center: *mut CFNotificationCenter,
    observer: *mut c_void,
    _name: *const CFNotificationName,
    _object: *const c_void,
    _info: *const CFDictionary,
) {
    // SAFETY: `observe_unlocks` registers a leaked `Report` as the observer.
    let report = unsafe { &*observer.cast::<Report>() };
    (report.0)();
}

/// Calls `report` with the position of every click in another app, for as long as the process
/// lives. The overlay lets clicks through, so clicks on it are among them. Needs the main thread.
pub fn observe_clicks(report: impl Fn(Point) + Send + Sync + 'static) -> super::Result<()> {
    MainThreadMarker::new().ok_or("not on the main thread")?;
    let handler = RcBlock::new(move |event: NonNull<NSEvent>| {
        // SAFETY: AppKit passes a valid event.
        // An event without a window has its location in screen coordinates.
        let location = unsafe { event.as_ref() }.locationInWindow();
        if let Ok(height) = primary_screen_height() {
            report(Point::from_bottom_left(location.x, location.y, height));
        }
    });
    let buttons =
        NSEventMask::LeftMouseDown | NSEventMask::RightMouseDown | NSEventMask::OtherMouseDown;
    let monitor = NSEvent::addGlobalMonitorForEventsMatchingMask_handler(buttons, &handler)
        .ok_or("cannot observe clicks")?;
    mem::forget(monitor);
    Ok(())
}

/// Calls `report` from a thread of its own at every key press, for as long as the process lives.
/// Needs the permission [`missing_permission`] checks for.
pub fn observe_keys(report: impl Fn() + Send + 'static) -> super::Result<()> {
    let (sender, receiver) = mpsc::channel();
    thread::spawn(move || {
        let installed = install_key_tap(Box::new(report));
        let running = installed.is_ok();
        let _ = sender.send(installed);
        if running {
            CFRunLoop::run();
        }
    });
    Ok(receiver.recv()??)
}

struct KeyTap {
    report: Box<dyn Fn()>,
    port: OnceCell<CFRetained<CFMachPort>>,
    modifiers: Cell<CGEventFlags>,
}

fn install_key_tap(report: Box<dyn Fn()>) -> Result<(), &'static str> {
    let tap: &'static KeyTap = Box::leak(Box::new(KeyTap {
        report,
        port: OnceCell::new(),
        modifiers: Cell::new(CGEventSource::flags_state(
            CGEventSourceStateID::CombinedSessionState,
        )),
    }));
    // SAFETY: `key_event` expects a `KeyTap`, and this one is never freed. It is used by this
    // thread only, whose run loop makes the calls.
    let port = unsafe {
        CGEvent::tap_create(
            CGEventTapLocation::SessionEventTap,
            CGEventTapPlacement::HeadInsertEventTap,
            CGEventTapOptions::ListenOnly,
            (1 << CGEventType::KeyDown.0) | (1 << CGEventType::FlagsChanged.0),
            Some(key_event),
            ptr::from_ref(tap).cast_mut().cast(),
        )
    }
    .ok_or("cannot observe key presses")?;
    let port = tap.port.get_or_init(|| port);
    let source = CFMachPort::new_run_loop_source(None, Some(port), 0)
        .ok_or("cannot listen for key presses")?;
    let run_loop = CFRunLoop::current().ok_or("the key thread has no run loop")?;
    // SAFETY: a constant of the system.
    run_loop.add_source(Some(&source), unsafe { kCFRunLoopCommonModes });
    Ok(())
}

unsafe extern "C-unwind" fn key_event(
    _proxy: CGEventTapProxy,
    kind: CGEventType,
    event: NonNull<CGEvent>,
    tap: *mut c_void,
) -> *mut CGEvent {
    // SAFETY: `install_key_tap` passes a leaked `KeyTap`.
    let tap = unsafe { &*tap.cast::<KeyTap>() };
    match kind {
        CGEventType::TapDisabledByTimeout | CGEventType::TapDisabledByUserInput => {
            if let Some(port) = tap.port.get() {
                CGEvent::tap_enable(port, true);
            }
        }
        CGEventType::KeyDown => {
            // SAFETY: the system passes a valid event of this kind.
            let event = Some(unsafe { event.as_ref() });
            if CGEvent::integer_value_field(event, CGEventField::KeyboardEventAutorepeat) == 0 {
                (tap.report)();
            }
        }
        CGEventType::FlagsChanged => {
            // SAFETY: the system passes a valid event of this kind.
            let event = Some(unsafe { event.as_ref() });
            let now = CGEvent::flags(event);
            let before = tap.modifiers.replace(now);
            let caps_lock = CGEvent::integer_value_field(event, CGEventField::KeyboardEventKeycode)
                == CAPS_LOCK;
            if caps_lock || is_press(before, now) {
                (tap.report)();
            }
        }
        _ => {}
    }
    event.as_ptr()
}

/// Caps Lock sends one event per press, and every other press clears its flag.
const CAPS_LOCK: i64 = 57;

/// Whether a modifier went down, as opposed to up. The left and right keys have flags of their own.
fn is_press(before: CGEventFlags, now: CGEventFlags) -> bool {
    !(now - before - CGEventFlags::MaskNonCoalesced).is_empty()
}

#[cfg(test)]
mod tests {
    use super::*;

    const LEFT_SHIFT: CGEventFlags = CGEventFlags::from_bits_retain(0x2_0002);
    const BOTH_SHIFTS: CGEventFlags = CGEventFlags::from_bits_retain(0x2_0006);

    #[test]
    fn a_modifier_going_down_is_a_press() {
        assert!(is_press(CGEventFlags::empty(), LEFT_SHIFT));
        assert!(is_press(LEFT_SHIFT, BOTH_SHIFTS));
    }

    #[test]
    fn a_modifier_going_up_is_not_a_press() {
        assert!(!is_press(LEFT_SHIFT, CGEventFlags::MaskNonCoalesced));
        assert!(!is_press(BOTH_SHIFTS, LEFT_SHIFT));
    }
}
