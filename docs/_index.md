# inspiring-overlay — Documentation

A background app that, whenever the user unlocks their session, shows one slide of their own
markdown notes in a translucent overlay on top of everything, without taking focus, and fades it
away after a while or as soon as they type. Requirements are written in EARS syntax to guide which
feature to work on and to generate BDD-style acceptance tests, which are made executable and used as
the basis for coding (see [README](../README.md)).

## Documentation convention

Every documentation directory has an `_index.md` that introduces the section and links its contents.
Leaf content lives in sibling files. **To understand a section, read its `_index.md` first.**

## Foundations

Global rules that apply across all features:

- [Conventions](conventions.md) — requirement ID scheme (`C-*`, `X-*`, `R-*`, `RF-*`) and feature
  codes. **Read before adding requirements.**
- [Testing strategy](testing.md) — the three test tiers (unit / integration / acceptance), what each
  owns, and how to run them.
- [Constraints](constraints.md) — non-functional constraints (`C-*`) that inform architecture and
  mechanism selection.
- [Cross-cutting requirements](cross-cutting.md) — behavioral requirements (`X-*`) that apply to
  every feature.
- [Definitions](definitions.md) — shared domain vocabulary.
- [Configuration](configuration.md) — the configuration file: where it lives and what it holds.

## Features

See [features](features/_index.md) for the feature catalogue and per-feature requirements.

## Conventions

See [conventions](conventions.md) for the full requirement ID scheme and feature codes. In brief:
every requirement has a stable ID; behavioral requirements (`R-*`, `X-*`, `RF-*`) drive acceptance
tests, constraints (`C-*`) have no direct acceptance test; feature-specific requirements live under
`docs/features/<name>/`.
