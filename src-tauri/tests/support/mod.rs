use std::fs;
use std::path::PathBuf;
use std::process::{self, Child, Command, ExitStatus, Stdio};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex, PoisonError};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use inspiring_overlay_lib::logging::FILE_NAME;
use overlay_core::paths::ROOT_VAR;
use serde_json::Value;

#[cfg_attr(target_os = "macos", path = "macos.rs")]
#[cfg_attr(target_os = "windows", path = "windows.rs")]
pub mod platform;

const DEADLINE: Duration = Duration::from_secs(10);
const POLL: Duration = Duration::from_millis(20);
const ATTEMPTS: usize = 5;

pub enum Attempt {
    Passed,
    /// Someone using the desktop got in the way, so the attempt proves nothing.
    Disturbed(String),
}

/// Runs one test at a time, since only one instance of the app can run, and starts over when the
/// attempt was disturbed.
pub fn exclusively(attempt: impl Fn() -> Attempt) {
    static DESKTOP: Mutex<()> = Mutex::new(());
    let _desktop = DESKTOP.lock().unwrap_or_else(PoisonError::into_inner);
    let mut disturbances = Vec::new();
    while disturbances.len() < ATTEMPTS {
        match attempt() {
            Attempt::Passed => return,
            Attempt::Disturbed(what) => {
                eprintln!("starting over: {what}");
                disturbances.push(what);
            }
        }
    }
    panic!("disturbed {ATTEMPTS} times, leave the desktop alone and rerun: {disturbances:#?}");
}

/// The app, running with its files in a folder of its own. Stopped on drop.
pub struct Instance {
    child: Child,
    root: PathBuf,
    launched: Vec<u32>,
}

impl Instance {
    pub fn start() -> Self {
        static COUNT: AtomicUsize = AtomicUsize::new(0);
        let name = format!(
            "overlay-{}-{}",
            process::id(),
            COUNT.fetch_add(1, Ordering::Relaxed)
        );
        let root = PathBuf::from(env!("CARGO_TARGET_TMPDIR")).join(name);
        let child = launch(&root, None);
        let mut app = Self {
            launched: vec![child.id()],
            child,
            root,
        };
        // An instance that is running already takes over this launch, which then ends well.
        poll(|| {
            if let Some(status) = app.child.try_wait().unwrap() {
                assert!(
                    !status.success(),
                    "another instance of inspiring-overlay is running: quit it and rerun"
                );
                panic!("the app ended at start: {status}");
            }
            app.events()
                .iter()
                .any(|event| event["event"] == "app.started")
        })
        .unwrap_or_else(|| panic!("the app did not start within {DEADLINE:?}"));
        app
    }

    pub fn pid(&self) -> u32 {
        self.child.id()
    }

    /// The app's own process and those that passed it a command.
    pub fn launched(&self) -> &[u32] {
        &self.launched
    }

    /// Returns the `overlay.shown` event.
    pub fn show(&mut self) -> Value {
        let mut command = launch(&self.root, Some("show"));
        self.launched.push(command.id());
        let status = wait_or_kill(&mut command);
        assert!(
            status.is_some_and(|status| status.success()),
            "`show` did not end well: {status:?}"
        );
        self.wait_for("overlay.shown", || {}, |_| true)
    }

    /// Waits for an event of this name that matches, calling `nudge` now and then until it comes.
    pub fn wait_for(
        &self,
        name: &str,
        nudge: impl Fn(),
        matches: impl Fn(&Value) -> bool,
    ) -> Value {
        let mut nudged: Option<Instant> = None;
        let mut found = None;
        poll(|| {
            if nudged.is_none_or(|at| at.elapsed() > Duration::from_millis(500)) {
                nudge();
                nudged = Some(Instant::now());
            }
            let events = self.events();
            // Every observer has to work, or the tests run against a crippled app.
            if let Some(problem) = events
                .iter()
                .find(|event| event["event"] == "permission.missing" || event["event"] == "error")
            {
                panic!("the app reports a problem: {problem}");
            }
            found = events
                .into_iter()
                .find(|event| event["event"] == name && matches(event));
            found.is_some()
        });
        found.unwrap_or_else(|| {
            panic!(
                "no matching {name} within {DEADLINE:?}, only {:#?}",
                self.events()
            )
        })
    }

    /// Whether the overlay is hidden again by now, or about to be.
    pub fn was_hidden(&self) -> bool {
        let fade_out = Duration::from_secs(2);
        poll_for(fade_out, || {
            self.events()
                .iter()
                .any(|event| event["event"] == "overlay.hidden")
        })
        .is_some()
    }

    fn events(&self) -> Vec<Value> {
        let log = fs::read_to_string(self.root.join("logs").join(FILE_NAME)).unwrap_or_default();
        log.split_inclusive('\n')
            .filter(|line| line.ends_with('\n'))
            .map(|line| serde_json::from_str(line).unwrap())
            .collect()
    }
}

impl Drop for Instance {
    fn drop(&mut self) {
        // Not `quit`, which would reach whichever instance is running.
        let _ = self.child.kill();
        let _ = self.child.wait();
        let _ = fs::remove_dir_all(&self.root);
    }
}

fn launch(root: &PathBuf, argument: Option<&str>) -> Child {
    Command::new(env!("CARGO_BIN_EXE_inspiring-overlay"))
        .args(argument)
        .env(ROOT_VAR, root)
        .stdin(Stdio::null())
        .spawn()
        .unwrap()
}

fn wait_or_kill(child: &mut Child) -> Option<ExitStatus> {
    let mut status = None;
    poll(|| {
        status = child.try_wait().unwrap();
        status.is_some()
    });
    if status.is_none() {
        let _ = child.kill();
        let _ = child.wait();
    }
    status
}

fn poll(done: impl FnMut() -> bool) -> Option<()> {
    poll_for(DEADLINE, done)
}

fn poll_for(limit: Duration, mut done: impl FnMut() -> bool) -> Option<()> {
    let start = Instant::now();
    while !done() {
        if start.elapsed() > limit {
            return None;
        }
        thread::sleep(POLL);
    }
    Some(())
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Foreground {
    pub pid: u32,
    /// Zero where the platform does not tell.
    pub window: u64,
}

/// Records what is in the foreground, from before the app starts.
pub struct ForegroundWatch {
    stop: Arc<AtomicBool>,
    seen: JoinHandle<Vec<Foreground>>,
}

impl ForegroundWatch {
    pub fn start() -> Self {
        let first = platform::foreground().expect("no app is in the foreground");
        let stop = Arc::new(AtomicBool::new(false));
        let stopped = stop.clone();
        let seen = thread::spawn(move || {
            let mut seen = vec![first];
            while !stopped.load(Ordering::Relaxed) {
                if let Some(front) = platform::foreground()
                    && seen.last() != Some(&front)
                {
                    seen.push(front);
                }
                thread::sleep(POLL);
            }
            seen
        });
        Self { stop, seen }
    }

    /// Returns every change, starting with what was in the foreground at first.
    pub fn stop_after(self, time: Duration) -> Vec<Foreground> {
        thread::sleep(time);
        self.stop.store(true, Ordering::Relaxed);
        let seen = self.seen.join().unwrap();
        assert!(
            platform::foreground().is_some(),
            "cannot tell what is in the foreground"
        );
        seen
    }
}
