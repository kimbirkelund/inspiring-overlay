pub mod driver;
pub mod logging;
pub mod platform;

use std::process;

use overlay_core::cli::{self, Command};
use overlay_core::events::Event;
use overlay_core::geometry::Size;
use overlay_core::paths;
use overlay_core::state::{HideReason, Input, Trigger};
use tauri::{AppHandle, Manager, State};

use driver::Driver;
use logging::Log;

pub fn run() {
    let args = std::env::args_os().skip(1);
    let command = cli::parse(args.map(|arg| arg.to_string_lossy().into_owned()));
    if let Command::Unknown(args) = &command {
        eprintln!("unknown arguments: {}", args.join(" "));
        eprintln!("usage: inspiring-overlay [show|quit]");
        process::exit(2);
    }

    let (driver, messages) = Driver::new();
    if command == Command::Show {
        driver.input(Input::Show(Trigger::Show));
    }

    let builder = tauri::Builder::default().plugin(tauri_plugin_single_instance::init(
        |app, args, _directory| handle_second_launch(app, args),
    ));
    let mut app = platform::configure_builder(builder)
        .manage(driver)
        .invoke_handler(tauri::generate_handler![
            report_content_size,
            fade_in_done,
            fade_out_done
        ])
        .setup(move |app| {
            let dirs = paths::resolve(
                std::env::var_os(paths::ROOT_VAR).as_deref(),
                &platform::base_dirs(app)?,
            );
            let log = Log::open(&dirs.logs, logging::MAX_BYTES)?;
            log.write(&Event::AppStarted);
            app.manage(log.clone());

            let window = app
                .get_webview_window("main")
                .ok_or("the overlay window is missing")?;
            window.set_title(overlay_core::window_title())?;
            platform::prepare_overlay(&window)?;
            driver::start(messages, window, log.clone());
            observe(&app.state::<Driver>(), &log);
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("failed to build the application");

    // A running instance would have taken the command and ended this process in `build`.
    if command == Command::Quit {
        app.cleanup_before_exit();
        return;
    }
    platform::configure_app(&mut app);
    app.run(|_, _| {});
}

/// What cannot be observed is logged, and the overlay still shows.
fn observe(driver: &Driver, log: &Log) {
    let on_unlock = driver.clone();
    let on_click = driver.clone();
    let on_key = driver.clone();
    let keys = match platform::missing_permission() {
        Some(permission) => {
            log.write(&Event::permission_missing(permission));
            Ok(())
        }
        None => platform::observe_keys(move || on_key.input(Input::Hide(HideReason::Key))),
    };
    let observed = [
        platform::observe_unlocks(move || on_unlock.input(Input::Show(Trigger::Unlock))),
        platform::observe_clicks(move |point| on_click.click(point)),
        keys,
    ];
    for error in observed.into_iter().filter_map(Result::err) {
        log.write(&Event::Error {
            message: error.to_string(),
        });
    }
}

fn handle_second_launch(app: &AppHandle, args: Vec<String>) {
    match cli::parse(args.into_iter().skip(1)) {
        Command::Show => app.state::<Driver>().input(Input::Show(Trigger::Show)),
        Command::Quit => app.exit(0),
        Command::Start | Command::Unknown(_) => {}
    }
}

#[tauri::command]
fn report_content_size(width: f64, height: f64, driver: State<Driver>) -> Result<(), String> {
    let valid = |length: f64| length.is_finite() && length > 0.0;
    if !valid(width) || !valid(height) {
        return Err(format!("invalid content size: {width} x {height}"));
    }
    driver.content_size(Size { width, height });
    Ok(())
}

#[tauri::command]
fn fade_in_done(opacities: Vec<f64>, driver: State<Driver>, log: State<Log>) {
    log.write(&Event::OverlayFadedIn { opacities });
    driver.input(Input::FadeInDone);
}

#[tauri::command]
fn fade_out_done(opacities: Vec<f64>, driver: State<Driver>, log: State<Log>) {
    // Before the driver hears of it, because it then logs the hide.
    log.write(&Event::OverlayFadedOut { opacities });
    driver.input(Input::FadeOutDone);
}
