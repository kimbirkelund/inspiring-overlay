mod platform;

use tauri::Manager;

pub fn run() {
    let show = std::env::args().skip(1).any(|arg| arg == "show");

    let mut app = platform::configure_builder(tauri::Builder::default())
        .setup(move |app| {
            let window = app
                .get_webview_window("main")
                .ok_or("the overlay window is missing")?;
            window.set_title(overlay_core::window_title())?;
            platform::prepare_overlay(&window)?;
            if show {
                platform::show_overlay(&window)?;
            }
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("failed to build the application");
    platform::configure_app(&mut app);
    app.run(|_, _| {});
}
