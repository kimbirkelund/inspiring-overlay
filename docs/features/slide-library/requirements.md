# Slide library — Requirements

Behavioral requirements for the slide library (feature code `SL`). See
[conventions](../../conventions.md) for the ID scheme and [foundations](../../_index.md#foundations)
for `C-*`/`X-*`. Terms are defined in [definitions](../../definitions.md).

## Building the library

- **RSL-1 (ubiquitous) — Source patterns.** The system shall take as decks every file matched by any
  source pattern in the configuration, where `~` expands to the user's home folder, a relative
  pattern resolves against the configuration file's folder, and `**` matches any number of folders.
- **RSL-2 (ubiquitous) — Front matter.** The system shall leave a deck's front matter out of its
  slides.
- **RSL-3 (ubiquitous) — Splitting.** The system shall split each deck into slides at every slide
  separator, and no separator line shall be part of a slide.
- **RSL-4 (unwanted) — Empty slides.** If a slide holds only whitespace, then the system shall leave
  it out of the slide library.
- **RSL-5 (unwanted) — Unreadable deck.** If a matched file cannot be read, then the system shall
  leave it out, report which file and why, and keep the slides of every other deck.
- **RSL-6 (unwanted) — Pattern matches nothing.** If a source pattern matches no files, then the
  system shall report the pattern.
- **RSL-7 (event) — Live library.** When a matched file is added, changed or removed, or the source
  patterns change, the system shall update the slide library without a restart.

## Picking a slide

- **RSL-8 (complex) — Shuffled rounds.** When the overlay needs a slide, the system shall pick the
  next slide of the current round; when every slide of the round has been shown, the system shall
  start a new round in a freshly shuffled order. Slides added to the library mid-round shall join
  the current round, and slides removed from it shall leave it. The current round shall survive a
  restart of the app.
- **RSL-9 (unwanted) — Empty library.** If the slide library holds no slides when a show trigger
  occurs, then the system shall not show the overlay, and shall report that no slides were found.

## Deliberately not specified

- A deck that changes or disappears while one of its slides is being shown, or is about to be: the
  slide already picked may be shown as it was.
