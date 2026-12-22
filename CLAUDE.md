# How to behave

Read README.md.

## Docs

Requirements live in `docs/` in EARS syntax. Every directory has an `_index.md` — read it first.
Feature requirements live under `docs/features/<name>/`. The flow is: EARS requirements → BDD
acceptance scenarios (`.feature`) → implementation. Acceptance scenarios are the executable spec;
code exists to make them pass.

Docs explain **what** the app does, not **how**: describe capabilities and external surface — no
`file:line` citations, internal symbol names, or code-structure narration. Architecture and
constraint facts belong in `docs/constraints.md` and feature `description.md`, not in user-facing
prose. Keep code and docs in sync: a change that renames or moves code, or adds a constraint,
updates every doc that references it (README, CLAUDE.md, `docs/`) in the same change.

User-facing docs (README, `docs/configuration.md` and other how-to pages) explain what the app does
and how to use it. They never cite requirement or constraint IDs (`C-*`, `X-*`, `RF-*`), just as
they never cite code. Requirements inform both code and docs and are cited from tests; the
requirement files (`constraints.md`, `cross-cutting.md`, `definitions.md`, and each feature's
`requirements.md` and `description.md`) may cite each other.

## Testing

Three tiers (see [`docs/testing.md`](docs/testing.md)): **unit** (pure logic, fast, isolated;
`cargo test` and vitest), **integration** (adapters against the real external environment),
**acceptance** (cucumber-js driving the built app as a black box). Test at the lowest tier that can
prove the behavior; push logic into pure modules and unit-test it test-first (TDD) whenever
practical. Run with `./build.ps1 -DoTest` (`-Kinds Unit|Integration|Acceptance|All`).

CI runs the **unit tier only**. A green CI therefore does **not** exercise the acceptance harness,
so verify dependency bumps that touch it (e.g. cucumber-js) locally with
`./build.ps1 -DoTest -Kinds Acceptance`.

## Code style

Default to no comments. Reserve them for the genuinely non-obvious, and keep them minimal — a clear
name or structure beats a comment. Don't add comments that restate what the code/test already says.
Don't reference requirement IDs (`RF-*`) in production code comments; citing the req a test
validates is fine in test comments.

## Committing & Pushing

- Before committing, run `./build.ps1 -DoLint` and `./build.ps1 -DoTest` (builds, then runs all test
  tiers) and fix any failures. Never commit code that does not build, lint clean, and pass tests.
  - Exception: a change touching only markdown needs `./build.ps1 -DoLint` alone. Anything touching
    code, scripts, `.feature` files or test support still gets the full run.
- Label every PR so the auto-generated release notes (`.github/release.yml`) categorize it — the
  changelog is label-driven, not commit-title-driven: feature → `enhancement`, bugfix → `bug`, docs
  → `documentation`, CI/chore/tooling → `chore`. Unlabelled PRs land in "Other Changes". `ignore`
  (excluded from the changelog) is for the automated version-bump and merge-back PRs only.
- Only commit if explicitly allowed by the human.
- Only push if explicitly allowed by the human.
- Use [Conventional Commits](https://www.conventionalcommits.org) (`type: subject`, e.g. `feat:`,
  `fix:`, `docs:`, `test:`, `refactor:`, `chore:`, `ci:`, `build:`), single-line.
- Never include yourself as co-author.
- `main` is protected by a repo ruleset (required status checks, strict up-to-date). Land work by
  rebasing onto `origin/main`, pushing, then arming squash auto-merge
  (`gh pr merge --squash --auto`) — it merges once checks go green. Never `--admin`-bypass the
  ruleset without an explicit instruction.
