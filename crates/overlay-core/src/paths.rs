use std::ffi::OsStr;
use std::path::PathBuf;

const APP: &str = "inspiring-overlay";

pub const ROOT_VAR: &str = "INSPIRING_OVERLAY_ROOT";

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum BaseDirs {
    MacOs {
        home: PathBuf,
    },
    Windows {
        home: PathBuf,
        local_app_data: PathBuf,
    },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AppDirs {
    pub config: PathBuf,
    pub logs: PathBuf,
    pub state: PathBuf,
}

/// `root` is the value of [`ROOT_VAR`]; unset or empty means the real paths.
pub fn resolve(root: Option<&OsStr>, base: &BaseDirs) -> AppDirs {
    if let Some(root) = root.filter(|root| !root.is_empty()) {
        let root = PathBuf::from(root);
        return AppDirs {
            config: root.join("config"),
            logs: root.join("logs"),
            state: root.join("state"),
        };
    }
    let (home, logs, state) = match base {
        BaseDirs::MacOs { home } => {
            let library = home.join("Library");
            (
                home,
                library.join("Logs").join(APP),
                library.join("Application Support").join(APP),
            )
        }
        BaseDirs::Windows {
            home,
            local_app_data,
        } => {
            let app = local_app_data.join(APP);
            (home, app.join("logs"), app.join("state"))
        }
    };
    AppDirs {
        config: home.join(".config").join(APP),
        logs,
        state,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn mac() -> BaseDirs {
        BaseDirs::MacOs {
            home: PathBuf::from("home"),
        }
    }

    #[test]
    fn root_relocates_config_logs_and_state() {
        let dirs = resolve(Some(OsStr::new("root")), &mac());

        let root = PathBuf::from("root");
        assert_eq!(dirs.config, root.join("config"));
        assert_eq!(dirs.logs, root.join("logs"));
        assert_eq!(dirs.state, root.join("state"));
    }

    // X-1, X-2
    #[test]
    fn real_paths_on_macos() {
        let dirs = resolve(None, &mac());

        let home = PathBuf::from("home");
        assert_eq!(dirs.config, home.join(".config/inspiring-overlay"));
        assert_eq!(dirs.logs, home.join("Library/Logs/inspiring-overlay"));
        assert_eq!(
            dirs.state,
            home.join("Library/Application Support/inspiring-overlay")
        );
    }

    // X-1, X-2
    #[test]
    fn real_paths_on_windows() {
        let base = BaseDirs::Windows {
            home: PathBuf::from("home"),
            local_app_data: PathBuf::from("local"),
        };

        let dirs = resolve(None, &base);

        let app = PathBuf::from("local").join("inspiring-overlay");
        assert_eq!(
            dirs.config,
            PathBuf::from("home").join(".config/inspiring-overlay")
        );
        assert_eq!(dirs.logs, app.join("logs"));
        assert_eq!(dirs.state, app.join("state"));
    }

    #[test]
    fn empty_root_counts_as_unset() {
        assert_eq!(resolve(Some(OsStr::new("")), &mac()), resolve(None, &mac()));
    }
}
