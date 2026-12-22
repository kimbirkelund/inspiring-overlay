# Constraints

Non-functional constraints that inform architecture and mechanism selection. Constraints have no
direct acceptance test.

- **C-1 — macOS and Windows first, Linux later.** The system shall run on macOS and Windows. Linux
  is deferred: platform-specific behavior (unlock detection, the non-activating top-most window,
  global key and click observation, the usable area) shall sit behind a platform boundary, so a
  Linux implementation can be added without changing the rest. Rationale: on Wayland, apps cannot
  observe global input or keep a window above all others, so Linux needs its own requirements when
  targeted.

- **C-2 — Pleasant default look.** The default stylesheet shall be colorful without being chaotic: a
  small, harmonious palette, generous spacing and readable type at overlay size. Rationale: the
  overlay appears unasked at every unlock, so it must be pleasant to glance at. This is a design
  goal, judged by eye; it has no acceptance test.

- **C-3 — Built on Tauri.** The system shall be built with Tauri: a native core with the overlay
  rendered in the operating system's web view (WebKit on macOS, WebView2 on Windows). Slides are
  therefore rendered as HTML and styled with CSS. Rationale: one codebase for both platforms, CSS
  for styling, and a far smaller footprint than bundling a browser engine — fitting an app that
  mostly sits idle in the background. The non-activating overlay window, unlock detection and global
  input observation need platform code of their own ([C-1](#constraints)).
