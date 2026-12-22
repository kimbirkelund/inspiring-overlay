# Testing strategy

The app is tested in three tiers. Each tier tests a different **boundary**; together they form a
pyramid (many fast unit tests, fewer integration tests, few acceptance tests). Write tests at the
**lowest tier that can prove the behavior** — push logic down into pure modules so it can be
unit-tested rather than only exercised end-to-end.

## The tiers

| Tier            | Tool                                                           | Environment                       | Owns                                                                 | Lives in                                                                               |
| --------------- | -------------------------------------------------------------- | --------------------------------- | -------------------------------------------------------------------- | -------------------------------------------------------------------------------------- |
| **Unit**        | `cargo test` (Rust), [vitest](https://vitest.dev) (TypeScript) | fast, isolated, no external deps  | Pure logic — parsing, models, rules, formatting                      | Beside the code: Rust test modules, `src/**/*.test.ts`, `acceptance/lib/**/*.test.mjs` |
| **Integration** | `cargo test -- --ignored` (Rust)                               | the real desktop session          | The adapters against the real thing they wrap                        | `src-tauri/tests/`, marked `#[ignore = "integration"]`                                 |
| **Acceptance**  | [cucumber-js](https://github.com/cucumber/cucumber-js)         | the built app, run as a black box | End-to-end behavior: set up a situation, use the app, assert outcome | `docs/features/**/acceptance/*.feature` + steps in `acceptance/steps/`                 |

## The boundary, in one line

- **Unit** — is this rule/parse/format correct? (the logic)
- **Integration** — does the adapter read and act on the real environment correctly? (the mechanism)
- **Acceptance** — does the whole app actually do it, end to end? (the real effect)

A rule lives in **one** place: pure logic in a unit-tested module; the adapters are tested only for
reading/acting on the real environment; the acceptance scenario proves the real effect through the
shipped app. Don't re-enumerate unit cases at the integration tier, or integration cases at the
acceptance tier.

## Gating

Tiers that need a real environment are environment-dependent. An integration test that cannot run
fails and says what it needs; it never skips or passes. CI requires the unit tier only: the app
crate's own tests on macOS and Windows, next to the release build and clippy, and everything else on
Linux, since it does not depend on the OS. It also runs the acceptance tier on Windows, but a
failure there does not block a merge. The tier does not run on macOS in CI, because hosted runners
cannot grant the permissions it needs. The integration tier runs locally only.

## Integration tests

They need an unlocked desktop session, and no other running instance of the app: quit your own
first. On macOS, the terminal they run from needs the Input Monitoring permission (System Settings >
Privacy & Security). They start the app with its files in a temporary folder, stop only the instance
they started, and send no key presses or clicks.

You can keep working while they run, but your input can hide the overlay or switch apps in the
middle of a test. A test that sees this happen together with input starts over, up to five times,
then fails. The app itself coming to the foreground is always a failure.

On macOS, the tests do not read the overlay window's own non-activating style, because another
process cannot see it. Two checks stand in for it: that the app as a whole is one that stays in the
background, and that showing the overlay keeps the foreground app. On Windows, the window's style is
read directly.

## Acceptance tests

Each scenario starts the built app with its files in a temporary folder of its own and stops it
afterwards, also when the run fails or is interrupted. The app is observed through its log and
through what the system says about its window. A scenario that needs input opens a window of its
own, which records the key presses and clicks it receives. Input is only sent while that window is
frontmost, so leave the desktop alone during a run: a scenario fails rather than type into your app.

The tier needs an unlocked desktop session. It refuses to run while another instance of the app is
running: quit your own first.

### Permissions on macOS

Two permissions are needed under System Settings > Privacy & Security, both for the **terminal app**
that you start the run from:

- **Input Monitoring**, for the app to notice key presses;
- **Accessibility**, for the tests to send key presses and clicks.

macOS holds the terminal responsible for the programs started from it, so granting them to the app
or to a test helper has no effect on a run. Under a terminal multiplexer, it is the terminal app
that the multiplexer was first started from. When one is missing, the tier is skipped with a message
that names it. Nothing ever prompts for a permission. Restart the terminal app after granting one;
during the attended scenario that turns both off and on, do so once the run has ended.

### Signing development builds

The tests do not need this, because they use the terminal's permissions. It matters when you run a
development build that macOS holds responsible for itself, such as one started at login. The
permission is then the app's own and tied to its signature. An unsigned build has a new signature
after every change, so it loses the permission. Signing every build with the same certificate keeps
it.

To create a certificate once:

1. In Keychain Access, choose Keychain Access > Certificate Assistant > Create a Certificate.
2. Enter a name, such as `Inspiring Overlay Dev`, and choose the identity type Self Signed Root and
   the certificate type Code Signing.

Then name it in the environment when you build:

```sh
INSPIRING_OVERLAY_SIGN_IDENTITY="Inspiring Overlay Dev" ./build.ps1 -DoBuild
```

macOS may ask to let `codesign` use the key. The build fails if the certificate cannot be used.
Without the variable, builds are not signed with a certificate.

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
- Block for real: read `/dev/tty` (`CONIN$` on Windows) synchronously, not `process.stdin` (cucumber
  detaches it).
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
that tier's default suites or feature paths; omitting them runs the defaults. A test filter that
matches nothing fails.
