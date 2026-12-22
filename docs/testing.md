# Testing strategy

The app is tested in three tiers. Each tier tests a different **boundary**; together they form a
pyramid (many fast unit tests, fewer integration tests, few acceptance tests). Write tests at the
**lowest tier that can prove the behavior** — push logic down into pure modules so it can be
unit-tested rather than only exercised end-to-end.

## The tiers

| Tier            | Tool                                                           | Environment                       | Owns                                                                 | Lives in                                                               |
| --------------- | -------------------------------------------------------------- | --------------------------------- | -------------------------------------------------------------------- | ---------------------------------------------------------------------- |
| **Unit**        | `cargo test` (Rust), [vitest](https://vitest.dev) (TypeScript) | fast, isolated, no external deps  | Pure logic — parsing, models, rules, formatting                      | Beside the code: Rust test modules, `src/**/*.test.ts`                 |
| **Integration** | TODO                                                           | the real external environment     | The adapters against the real thing they wrap                        | TODO                                                                   |
| **Acceptance**  | [cucumber-js](https://github.com/cucumber/cucumber-js)         | the built app, run as a black box | End-to-end behavior: set up a situation, use the app, assert outcome | `docs/features/**/acceptance/*.feature` + steps in `acceptance/steps/` |

## The boundary, in one line

- **Unit** — is this rule/parse/format correct? (the logic)
- **Integration** — does the adapter read and act on the real environment correctly? (the mechanism)
- **Acceptance** — does the whole app actually do it, end to end? (the real effect)

A rule lives in **one** place: pure logic in a unit-tested module; the adapters are tested only for
reading/acting on the real environment; the acceptance scenario proves the real effect through the
shipped app. Don't re-enumerate unit cases at the integration tier, or integration cases at the
acceptance tier.

## Gating

Tiers that need a real environment are environment-dependent: `build.ps1` preflights what they need
and skips them with a clear message when it is absent, rather than reporting false failures. CI runs
the unit tier only, on Linux and without the app crate's own tests, since the rest does not depend
on the OS. The release build and clippy run on macOS and Windows. Unit tests added to the app crate
need a CI step on those two (`./build.ps1 -DoTest -Kinds Unit -Scope Platform`).

## Attended (@operator) scenarios

**Last resort only, and only after checking with the human.** An attended scenario trades away
unattended/CI execution, so first exhaust the alternatives: push the logic to a tier with an API
(unit/integration), find a programmatic substitute, or leave the requirement uncovered with a note.
Propose an `@operator` scenario to the human and get agreement before writing one.

When a scenario genuinely needs a step with no programmatic API, substitute a human operator rather
than dropping the requirement. Conventions:

- Tag `@operator`; exclude from the default/CI run. cucumber-js ANDs config `tags` with CLI
  `--tags`, so expose a named profile instead of a tag flag: run with
  `./build.ps1 -DoTest -Kinds Operator`, which wraps `npx cucumber-js -p operator`.
- Block for real: read `/dev/tty` synchronously, not `process.stdin` (cucumber detaches it).
- Set `timeout: -1` on the attended step/hook — the human wait exceeds the 5s cap.
- Verify the substituted precondition by ground truth, looping until it agrees. Do not guess the
  environment (`TERM_PROGRAM` / ppid are unreliable under multiplexers and reparenting).
- Always restore what you changed in an `@operator`-scoped `After` (also verify-looped), so a
  timed-out or failed run can't leave the machine altered.

## TDD

Unit-tier logic is developed **test-first (red → green → refactor) whenever practical** — write the
failing test, then the implementation. This is the main reason to push logic into pure functions
over plain model types: it makes test-first cheap and keeps the irreducibly-impure code thin.

## Running

| Command                                      | Runs                                         |
| -------------------------------------------- | -------------------------------------------- |
| `./build.ps1 -DoTest`                        | all three tiers (`-Kinds All`, the default)  |
| `./build.ps1 -DoTest -Kinds Unit`            | unit only                                    |
| `./build.ps1 -DoTest -Kinds Integration`     | integration only                             |
| `./build.ps1 -DoTest -Kinds Acceptance`      | cucumber-js acceptance only                  |
| `./build.ps1 -DoTest -Kinds Unit,Acceptance` | a subset (comma-separated)                   |
| `./build.ps1 -DoTest -Kinds Operator`        | attended `@operator` scenarios (needs human) |

`-Kinds` accepts `All` (default), `Unit`, `Integration`, `Acceptance`, `Operator`. `All` never
includes `Operator`, because it waits for a human at the terminal. `@wip` and `@operator` scenarios
are excluded from the acceptance run via `tags` in `cucumber.mjs`.

To run less than a whole tier, pass `-UnitFilter` or `-IntegrationFilter` (one or more test filter
names) and `-AcceptancePaths` (one or more feature files or directories). Each, when given, replaces
that tier's default suites or feature paths; omitting them runs the defaults.
