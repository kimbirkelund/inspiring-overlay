# Definitions

Shared domain vocabulary used across all features. Requirements use these terms exactly as defined
here.

- **Configuration.** The user-editable settings of the app, read from a YAML file (see
  [configuration](configuration.md)).
- **Source pattern.** A glob pattern in the configuration naming files to take slides from, such as
  `~/notes/**/*.md`.
- **Deck.** One file matched by a source pattern. A deck holds one or more slides.
- **Front matter.** A block at the very top of a deck that opens with a line holding only `---` and
  closes with the next such line. It is metadata, not slide content.
- **Slide separator.** A line in a deck, after any front matter, that holds only `---`. It ends one
  slide and starts the next.
- **Slide.** The part of a deck between two slide separators, or between a separator and the start
  (after any front matter) or end of the deck. The slide is the unit the overlay shows.
- **Slide library.** Every slide from every deck. It changes whenever decks or source patterns
  change.
- **Round.** One pass through the slide library in shuffled order. Within a round, no slide is shown
  twice.
- **Overlay.** The translucent window that shows one rendered slide at a time on top of other
  windows.
- **Slide duration.** How long the overlay shows one slide before moving on to the next.
- **Main screen.** The screen the operating system treats as primary: the one with the menu bar on
  macOS, the primary display on Windows.
- **Usable area.** The part of a screen that application windows may occupy: the screen minus the
  menu bar and Dock on macOS, and minus the taskbar on Windows.
- **Unlock.** The moment the user's session goes from locked (lock screen shown) to unlocked.
- **Show trigger.** An event that makes the app show the overlay: an unlock, or running the app
  executable with the argument `show`.
- **Report.** Write an entry to the log ([X-1](cross-cutting.md)). The app runs in the background
  with no window of its own, so the log is where problems surface.
