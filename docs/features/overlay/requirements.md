# Overlay — Requirements

Behavioral requirements for the overlay (feature code `OV`). See [conventions](../../conventions.md)
for the ID scheme and [foundations](../../_index.md#foundations) for `C-*`/`X-*`. Terms are defined
in [definitions](../../definitions.md).

## Showing

- **ROV-1 (event) — Show on unlock.** When an unlock occurs, the system shall show the overlay with
  the next slide ([RSL-8](../slide-library/requirements.md)).
- **ROV-2 (complex) — Show on command.** When the app executable is run with the argument `show`,
  the system shall show the overlay with the next slide; while another instance of the app is
  running, that instance shall show it and the new process shall exit with status `0`.
- **ROV-3 (state) — Trigger while shown.** While the overlay is shown, the system shall ignore show
  triggers.
- **ROV-4 (ubiquitous) — Top-most.** While shown, the overlay shall be above every other application
  window, including full-screen ones.
- **ROV-5 (ubiquitous) — Never takes focus.** Showing, displaying, changing slides on and hiding the
  overlay shall leave the focused application and window unchanged.

## Moving on

- **ROV-6 (event) — Next slide after duration.** When a slide has been shown for the slide duration,
  the system shall cross-fade the overlay to the next slide. The slide duration is configurable and
  defaults to 15 seconds.

## Hiding

- **ROV-7 (event) — Hide on key press.** When the user presses any key while the overlay is shown,
  including a modifier key alone, the system shall hide the overlay, and the key press shall still
  reach the focused application.
- **ROV-8 (complex) — Hide on click, not on pointer.** When the user clicks the overlay, the system
  shall hide it, and the click shall still reach the window beneath. Moving the pointer over the
  overlay shall not hide it.
- **ROV-9 (unwanted) — No input observation.** If the system cannot observe key presses (for example
  because the operating system has not granted the permission it needs), then the system shall still
  show the overlay, and shall report which permission is missing and how to grant it.

## Fading

- **ROV-10 (complex) — Fade in and out.** When the overlay is shown, the system shall fade it in
  from fully transparent; when it is hidden, the system shall fade it out from its current opacity,
  including while it is still fading in. Fade-in and fade-out durations are configurable and default
  to 0.4 and 0.25 seconds.

## Placement and size

- **ROV-11 (ubiquitous) — Default position.** The system shall place the overlay in the bottom-left
  corner of the main screen's usable area.
- **ROV-12 (complex) — Size to content.** The system shall size the overlay to its slide's content,
  up to a maximum height of half the usable area's height and a maximum width of half of the smaller
  of the usable area's width and 16/9 of the screen's full height; where the content does not fit
  within that maximum, the system shall shrink the content until it fits.
- **ROV-13 (optional) — Configured placement.** Where the configuration gives a position or a
  maximum size for the overlay, the system shall use it in place of the default. A position is one
  of the four corners of the usable area, the middle of one of its four edges, or its center.

## Open seeds

- **Resizing between slides.** How the overlay's size changes during a cross-fade between slides of
  different sizes; it stays anchored to its position.
