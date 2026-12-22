# inspiring-overlay

[![Developed with AI](https://img.shields.io/badge/developed%20with-AI-8A2BE2?logo=claude&logoColor=white)](https://claude.com/claude-code)

A background app that shows one slide of your own markdown notes in a translucent overlay each time
you unlock your session, and fades it away after a while or as soon as you type. See
[`docs/`](docs/_index.md).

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

Use [`build.ps1`](build.ps1) (PowerShell) as the entry point. `./build.ps1 -?` lists every switch.

```sh
./build.ps1 -DoInstall         # npm dependencies (lint tooling, acceptance harness)
./build.ps1 -DoBuild
./build.ps1 -DoTest
./build.ps1 -DoLint            # check only; add -Fix to format in place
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

Both watch every run they trigger to completion. The workflows need:

- a `PAT_RELEASE` secret (a PAT or GitHub App token with repo + PR scope), because pushes and PRs
  made with the default `GITHUB_TOKEN` don't trigger other workflows;
- "Allow auto-merge" enabled in the repo settings;
- a branch ruleset on `main` requiring the `ci-success` check.

Release notes are generated from merged PRs, grouped by label (see
[`.github/release.yml`](.github/release.yml)).
