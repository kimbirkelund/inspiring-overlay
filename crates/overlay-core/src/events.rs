use serde::Serialize;

use crate::geometry::Rect;
use crate::state::{HideReason, Trigger};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Permission {
    InputMonitoring,
}

impl Permission {
    pub fn how_to_grant(self) -> &'static str {
        match self {
            Self::InputMonitoring => {
                "Enable Inspiring Overlay in System Settings > Privacy & Security > Input Monitoring, adding it with + if it is not listed, then restart it."
            }
        }
    }
}

/// One log line. Event and field names are stable: tools read them.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(tag = "event")]
pub enum Event {
    #[serde(rename = "app.started")]
    AppStarted,
    #[serde(rename = "overlay.shown")]
    OverlayShown { window: u64, frame: Rect },
    /// Sampled during the fade, from its start to its end. Not logged for a fade-in cut short by a
    /// hide.
    #[serde(rename = "overlay.faded_in")]
    OverlayFadedIn { opacities: Vec<f64> },
    #[serde(rename = "overlay.faded_out")]
    OverlayFadedOut { opacities: Vec<f64> },
    #[serde(rename = "overlay.hidden")]
    OverlayHidden { reason: HideReason },
    #[serde(rename = "trigger.ignored")]
    TriggerIgnored { trigger: Trigger },
    #[serde(rename = "permission.missing")]
    PermissionMissing {
        permission: Permission,
        how_to_grant: &'static str,
    },
    #[serde(rename = "error")]
    Error { message: String },
}

impl Event {
    pub fn permission_missing(permission: Permission) -> Self {
        Self::PermissionMissing {
            permission,
            how_to_grant: permission.how_to_grant(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{json, to_value};

    #[test]
    fn events_serialize_with_stable_names_and_fields() {
        let frame = Rect {
            x: 0.0,
            y: 1.0,
            width: 2.0,
            height: 3.0,
        };
        let cases = [
            (Event::AppStarted, json!({"event": "app.started"})),
            (
                Event::OverlayShown { window: 42, frame },
                json!({"event": "overlay.shown", "window": 42,
                    "frame": {"x": 0.0, "y": 1.0, "width": 2.0, "height": 3.0}}),
            ),
            (
                Event::OverlayFadedIn {
                    opacities: vec![0.0, 0.5, 1.0],
                },
                json!({"event": "overlay.faded_in", "opacities": [0.0, 0.5, 1.0]}),
            ),
            (
                Event::OverlayFadedOut {
                    opacities: vec![0.5, 0.0],
                },
                json!({"event": "overlay.faded_out", "opacities": [0.5, 0.0]}),
            ),
            (
                Event::OverlayHidden {
                    reason: HideReason::Key,
                },
                json!({"event": "overlay.hidden", "reason": "key"}),
            ),
            (
                Event::OverlayHidden {
                    reason: HideReason::Click,
                },
                json!({"event": "overlay.hidden", "reason": "click"}),
            ),
            (
                Event::TriggerIgnored {
                    trigger: Trigger::Unlock,
                },
                json!({"event": "trigger.ignored", "trigger": "unlock"}),
            ),
            (
                Event::TriggerIgnored {
                    trigger: Trigger::Show,
                },
                json!({"event": "trigger.ignored", "trigger": "show"}),
            ),
            (
                Event::Error {
                    message: "no window".into(),
                },
                json!({"event": "error", "message": "no window"}),
            ),
        ];
        for (event, expected) in cases {
            assert_eq!(to_value(&event).unwrap(), expected);
        }
    }

    // ROV-9
    #[test]
    fn missing_permission_says_which_and_how_to_grant_it() {
        let line = to_value(Event::permission_missing(Permission::InputMonitoring)).unwrap();

        assert_eq!(line["event"], "permission.missing");
        assert_eq!(line["permission"], "input_monitoring");
        assert!(
            line["how_to_grant"]
                .as_str()
                .unwrap()
                .contains("Input Monitoring")
        );
    }
}
