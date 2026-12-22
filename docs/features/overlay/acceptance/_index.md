# Overlay — Acceptance scenarios

BDD scenarios (Gherkin) specifying the overlay, in [`overlay.feature`](overlay.feature). Each
scenario is tagged with the requirements it validates. The attended ones are tagged `@operator` and
need a human at the terminal; see [testing](../../../testing.md#attended-operator-scenarios).

| Scenario                                                                                                    | Validates                                               | Status                                  |
| ----------------------------------------------------------------------------------------------------------- | ------------------------------------------------------- | --------------------------------------- |
| The show command shows the overlay of the running app                                                       | [ROV-2](../requirements.md#showing)                     | Passes on macOS, not yet run on Windows |
| The show command starts the app when it is not running                                                      | [ROV-2](../requirements.md#showing)                     | Passes on macOS, not yet run on Windows |
| A show trigger is ignored while the overlay is shown                                                        | [ROV-3](../requirements.md#showing)                     | Passes on macOS, not yet run on Windows |
| The overlay is above an app that covers the whole screen                                                    | [ROV-4](../requirements.md#showing)                     | Passes on macOS, not yet run on Windows |
| The app in use keeps the focus while the overlay comes and goes                                             | [ROV-5](../requirements.md#showing)                     | Passes on macOS, not yet run on Windows |
| Pressing a key hides the overlay and reaches the app in use (a letter, Shift, Ctrl)                         | [ROV-7](../requirements.md#hiding)                      | Passes on macOS, not yet run on Windows |
| Clicking the overlay hides it and reaches the window beneath                                                | [ROV-8](../requirements.md#hiding)                      | Passes on macOS, not yet run on Windows |
| Moving the pointer over the overlay does not hide it                                                        | [ROV-8](../requirements.md#hiding)                      | Passes on macOS, not yet run on Windows |
| The overlay fades in and out                                                                                | [ROV-10](../requirements.md#fading)                     | Passes on macOS, not yet run on Windows |
| Hiding the overlay while it fades in fades it out from where it was                                         | [ROV-10](../requirements.md#fading)                     | Passes on macOS, not yet run on Windows |
| The overlay sits in the bottom-left corner and leaves most of the screen free                               | [ROV-11, ROV-12](../requirements.md#placement-and-size) | Passes on macOS, not yet run on Windows |
| Unlocking the session shows the overlay (`@operator`)                                                       | [ROV-1](../requirements.md#showing)                     | **Not run yet**                         |
| Without permission to observe key presses, the overlay still works with the mouse (`@operator`, macOS only) | [ROV-9](../requirements.md#hiding)                      | **Not run yet**                         |

## If the attended permission scenario dies

It has the operator turn off Input Monitoring and Accessibility for the terminal app, and asks to
turn them back on at the end. If macOS offers to quit and reopen the terminal app during the run,
choose "Later", and restart it after the run. If the run ends before both are back on, for example
because macOS closed the terminal, turn both back on for the terminal app under System Settings >
Privacy & Security, then restart the terminal app. Until then, the acceptance tier is skipped and
says what is missing.

## Limits

- **ROV-1, ROV-2: the _next_ slide** is not checked, because the slide library does not exist yet.
- **ROV-4: full-screen apps.** The scenario uses a window that covers the whole screen, not an app
  in a macOS full-screen space.
- **ROV-5: short focus changes.** The scenario asks for the app in the foreground over and over, one
  process per question, so it can miss a change that lasts less than the time between two answers:
  about 0.05 seconds on macOS, and longer on Windows. It compares apps, not windows. The integration
  tier asks about every 0.02 seconds, and compares windows too on Windows, but only while the
  overlay is being shown, not while it hides.
- **ROV-6 and ROV-13** have no scenario: the overlay does not change slides yet and its placement
  cannot be configured yet.
- **ROV-10: evidence and durations.** The opacities come from the app's own log, because the fade
  happens inside the window, where the system cannot see it. How long the fades take is not checked.
- **ROV-12: shrinking.** The app shows one built-in slide, which is smaller than the maximum on
  common screens, so only the maximum is checked, not that the overlay fits its content or that a
  large slide shrinks. The size calculation is unit-tested.
