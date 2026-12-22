# Cross-cutting requirements

Behavioral requirements that apply to every feature, not just one. These drive acceptance tests at
the feature level.

## Logging

- **X-1 (ubiquitous) — Log file with rollover.** The system shall write its log to a file in the
  platform's usual place for application logs — `~/Library/Logs/inspiring-overlay/` on macOS and
  `%LOCALAPPDATA%\inspiring-overlay\logs\` on Windows — and shall roll the file over when it reaches
  5 MB, keeping the 5 most recent files.

## Configuration

- **X-2 (ubiquitous) — Configuration file.** The system shall read its configuration from
  `~/.config/inspiring-overlay/config.yaml`, where `~` is the user's home folder on every platform.
- **X-3 (event) — Live configuration.** When the configuration file changes, the system shall apply
  the new configuration without a restart.
- **X-4 (unwanted) — Missing configuration.** If the configuration file does not exist, then the
  system shall run with the default configuration, which has no source patterns, and report where it
  looked for the file.
- **X-5 (unwanted) — Invalid configuration.** If the configuration file is not valid YAML or holds
  an invalid setting, then the system shall keep the last valid configuration (the default
  configuration if there was none) and report the file, the problem and, where known, its line.

## Open seeds

- **Starting with the session.** How the app gets started at login, so it is running to see the
  first unlock.
