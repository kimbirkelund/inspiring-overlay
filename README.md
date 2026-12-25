# inspiring-overlay

[![Developed with AI](https://img.shields.io/badge/developed%20with-AI-8A2BE2?logo=claude&logoColor=white)](https://claude.com/claude-code)

A background app that shows one slide of your own markdown notes in a translucent overlay each time
you unlock your session, and fades it away after a while or as soon as you type. See
[`docs/`](docs/_index.md).

## Install

Downloads are on the [releases page](https://github.com/kimbirkelund/inspiring-overlay/releases).

### Windows

Install with [Scoop](https://scoop.sh):

```sh
scoop bucket add kimbirkelund https://github.com/kimbirkelund/scoop-bucket
scoop install inspiring-overlay
```

Prereleases are installed with `scoop install inspiring-overlay-beta`. The app uses the WebView2
runtime that ships with Windows 11.

### macOS

Download `inspiring-overlay-<version>-macos-universal.zip`, unpack it, and remove the quarantine
flag before the first start. The app is not notarized, so macOS refuses to open it otherwise.

```sh
xattr -dr com.apple.quarantine "Inspiring Overlay.app"
```

To hide the overlay when you press a key, the app needs the Input Monitoring permission: enable it
under System Settings > Privacy & Security > Input Monitoring, adding the app with `+` if it is not
listed, then restart the app. Without it, the overlay still appears, and a click on it hides it. The
app only notices that a key was pressed; it never records which one.

## Usage

Start the app and leave it running. It has no window, Dock icon or taskbar button of its own; only
one instance runs at a time. Run the executable again to control it:

| Command                  | Effect                                                         |
| ------------------------ | -------------------------------------------------------------- |
| `inspiring-overlay`      | Starts the app. Does nothing if it is already running          |
| `inspiring-overlay show` | Shows the overlay, starting the app first if it is not running |
| `inspiring-overlay quit` | Stops the running app                                          |

On macOS the executable is inside the app: `Inspiring Overlay.app/Contents/MacOS/inspiring-overlay`.

The log is `inspiring-overlay.log`, in `~/Library/Logs/inspiring-overlay/` on macOS and in
`%LOCALAPPDATA%\inspiring-overlay\logs\` on Windows. Each line is a JSON object with a `timestamp`
and an `event`. The file is rolled over at 5 MB; the 5 most recent rolled files are kept beside it
as `inspiring-overlay.log.1` (newest) to `inspiring-overlay.log.5`.

## Development flow

Requirements are written in **EARS** syntax to guide which feature to work on and to generate
**BDD** acceptance scenarios. Those `.feature` files are made **executable** (cucumber-js, driving
the built app) and used as the basis for coding. See [`docs/`](docs/_index.md).

## Testing

Three tiers (full strategy: [`docs/testing.md`](docs/testing.md)):

- **Unit** — pure logic. Built test-first (TDD) when practical.
- **Integration** — adapters against the real external environment.
- **Acceptance** — cucumber-js runs the `.feature` files under `docs/features/**/acceptance/`
  against the built app as a black box.

`./build.ps1 -DoTest` runs all three; `-Kinds Unit|Integration|Acceptance|All` selects a subset.
`-Kinds Operator` runs the attended scenarios, which need a human at the terminal; `All` excludes
it.

## Build / test / run

Prerequisites:

- Rust, installed with [rustup](https://rustup.rs); the toolchain version is picked up from the
  repository;
- [Node.js](https://nodejs.org) 26;
- [PowerShell 7](https://learn.microsoft.com/powershell/scripting/install/installing-powershell);
- the platform build tools: Xcode Command Line Tools on macOS, Microsoft C++ Build Tools on Windows.

Use [`build.ps1`](build.ps1) (PowerShell) as the entry point. `./build.ps1 -?` lists every switch.

```sh
./build.ps1 -DoInstall         # npm dependencies and the Rust toolchain
./build.ps1 -DoBuild
./build.ps1 -DoRun
./build.ps1 -DoTest
./build.ps1 -DoLint            # check only; add -Fix to format in place
./build.ps1 -DoPackage         # release zip for the current OS, written to dist/
```

## Releasing

Versions come from git state via
[Nerdbank.GitVersioning](https://github.com/dotnet/Nerdbank.GitVersioning) (`version.json` + git
height). `main` carries the next `-alpha` version.

1. `./build.ps1 -DoPrepareRelease` (add `-Major` for a major bump) dispatches the _Prepare release
   candidate_ workflow: it cuts `rc/v<version>` at `<version>-beta`, which publishes a prerelease,
   and bumps `main` to the next `-alpha` through an auto-merge PR.
2. `./build.ps1 -DoFinalizeRelease` dispatches the _Tag release candidate_ workflow on the single
   outstanding `rc/*` branch: it stabilizes the version, tags `release/v<version>`, which publishes
   the final release, merges the stabilization back into `main`, and deletes the RC branch.

Each release carries a zip and its `.sha256` for macOS and for Windows. Publishing also updates the
[Scoop bucket](https://github.com/kimbirkelund/scoop-bucket): `inspiring-overlay` for a final
release, `inspiring-overlay-beta` for a prerelease.

Both commands watch every run they trigger to completion. The workflows need:

- a `PAT_RELEASE` secret (a PAT or GitHub App token with repo + PR scope), because pushes and PRs
  made with the default `GITHUB_TOKEN` don't trigger other workflows. It also needs Contents
  read/write access to the Scoop bucket repository;
- "Allow auto-merge" enabled in the repo settings;
- a branch ruleset on `main` requiring the `ci-success` check.

Release notes are generated from merged PRs, grouped by label (see
[`.github/release.yml`](.github/release.yml)).
