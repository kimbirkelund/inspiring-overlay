# Slide library — Description

The configuration lists **source patterns**: globs such as `~/notes/**/*.md`. Every file they match
is a **deck**. Front matter at the top of a deck is skipped, and the rest is split into **slides**
at each line that holds only `---`, the convention most markdown slideshow tools use. A slide with
no content, such as the one before a leading separator, is dropped.

The library is live: when a matching file appears, changes or disappears, or the patterns change,
the library follows without a restart.

Slides are handed out in **rounds**: a shuffled pass through every slide. No slide repeats until
every slide has been shown once; then a new round starts in a fresh order. Slides that appear
mid-round join the current round; slides that disappear leave it. The round survives restarts of the
app, so restarting does not bring back slides seen recently.

A file that cannot be read, or a pattern that matches nothing, does not stop the rest: it is
reported and the other slides are used.
