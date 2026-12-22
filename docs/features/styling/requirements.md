# Styling — Requirements

Behavioral requirements for styling (feature code `ST`). See [conventions](../../conventions.md) for
the ID scheme and [foundations](../../_index.md#foundations) for `C-*`/`X-*`. Terms are defined in
[definitions](../../definitions.md).

- **RST-1 (ubiquitous) — Rendered markdown.** The system shall show a slide's markdown rendered as
  formatted content, not as markdown source. _Draft: the supported markdown dialect is open._
- **RST-2 (ubiquitous) — Images.** The system shall show the images a slide references, resolving a
  relative image path against the folder of the slide's deck.
- **RST-3 (unwanted) — Missing image.** If a referenced image cannot be loaded, then the system
  shall show the image's alt text in its place and report the image.
- **RST-4 (ubiquitous) — Translucent default.** The default stylesheet shall give the overlay a
  translucent background through which the windows beneath are visible.
- **RST-5 (optional) — User stylesheet.** Where the configuration names a CSS stylesheet, the system
  shall style slides with it in place of the default stylesheet.
- **RST-6 (unwanted) — Unreadable stylesheet.** If the configured stylesheet does not exist or
  cannot be read, then the system shall style slides with the default stylesheet and report the
  problem.

## Open seeds

- **Links.** Whether links in a slide do anything, given the overlay never takes focus and a click
  hides it.
