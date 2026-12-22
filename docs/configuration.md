# Configuration

The app reads its settings from `~/.config/inspiring-overlay/config.yaml` and applies changes as
soon as the file is saved, without a restart. Every setting is optional.

```yaml
# Glob patterns naming the decks to take slides from. `~` is the home folder; a relative pattern
# is resolved against the folder this file is in; `**` matches any number of folders.
sources:
  - ~/notes/**/*.md # every .md file under ~/notes, at any depth
  - ~/Documents/quotes/*.md # .md files directly in ~/Documents/quotes
  - ~/Documents/motivation.md # a single file
  - slides/*.md # .md files in ~/.config/inspiring-overlay/slides

slideDuration: 15 # seconds each slide is shown before moving on to the next
fadeIn: 0.4 # seconds the overlay takes to fade in
fadeOut: 0.25 # seconds the overlay takes to fade out

overlay:
  # top-left | top | top-right | left | center | right | bottom-left | bottom | bottom-right
  position: bottom-left
  maxWidth: 800 # pixels
  maxHeight: 600 # pixels

# A CSS stylesheet that replaces the default one. A relative path is resolved against the folder
# this file is in.
stylesheet: theme.css
```

The overlay grows to fit its slide, up to `maxWidth` and `maxHeight`; a slide too big for that is
shrunk to fit. By default the maximum height is half the screen's height (not counting the menu bar,
Dock or taskbar), and the maximum width is half the width the screen would have at 16:9, so the
overlay keeps a sensible shape on an ultrawide screen.

To match more than one extension, use a brace pattern: `~/notes/**/*.{md,markdown}`.

## Moving the app's files

Set the environment variable `INSPIRING_OVERLAY_ROOT` to a folder before starting the app to keep
its files there instead of in their usual places: configuration in `config`, logs in `logs` and
saved state in `state` under that folder. This is useful for trying the app out without touching
your own files.
