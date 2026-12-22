# Features

Per-feature requirements and descriptions. Each feature lives in its own directory with an
`_index.md` entry point.

Each feature has a unique **2-character code** used to form its requirement IDs (`RF-N`); see
[conventions](../conventions.md).

| Feature                                  | Code | Status | Description                                                                                      |
| ---------------------------------------- | ---- | ------ | ------------------------------------------------------------------------------------------------ |
| [Slide library](slide-library/_index.md) | `SL` | Draft  | Collect markdown decks from the configured sources, split them into slides, pick the next slide. |
| [Overlay](overlay/_index.md)             | `OV` | Draft  | Show a slide in a translucent, non-focusing, top-most overlay on unlock, and hide it again.      |
| [Styling](styling/_index.md)             | `ST` | Draft  | Render slide markdown with a pleasant default stylesheet the user can replace.                   |

See the [foundations](../_index.md#foundations) for global constraints, cross-cutting requirements,
and definitions that all features must honor.

## Adding a feature

Register it in the table above, then create `docs/features/<name>/` with:

- `_index.md` — declares the feature code and links the files below.
- `description.md` — how it works: prose and mental model.
- `requirements.md` — behavioral requirements (`RF-*`) in EARS syntax, each tagged with its pattern.
- `acceptance/_index.md` — a table of scenarios, the requirements each validates, and their status;
  plus what is deliberately not covered and why.
- `acceptance/<name>.feature` — the Gherkin scenarios cucumber-js runs. Step definitions live in
  `acceptance/steps/`, the world and hooks in `acceptance/support/`.
