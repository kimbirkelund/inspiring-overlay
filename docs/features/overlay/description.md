# Overlay — Description

The app runs in the background. When the user unlocks their session, or runs the app executable with
the argument `show`, it fades the overlay in on the main screen with the next slide from the
[slide library](../slide-library/_index.md) rendered on it. A show trigger while the overlay is
already up is ignored.

While up, the overlay moves on to the next slide every slide duration (15 seconds by default),
cross-fading inside the overlay. It stays until the user presses any key or clicks it (moving the
pointer over it does nothing); then it fades out. The key press or click still reaches whatever it
was meant for.

The overlay sits above every other window but never takes focus: the app the user was working in
keeps the keyboard, so nothing flickers when the overlay goes away.

By default the overlay sits in the bottom-left corner of the main screen's usable area and is only
as big as its slide needs. Its height is at most half the usable area's height. Its width is at most
half the width the screen would have at a 16:9 aspect ratio, so it keeps a sensible shape on an
ultrawide screen. A slide too big for that is shrunk to fit. Its position (any corner, the middle of
any edge, or the center) and maximum size can be configured.
