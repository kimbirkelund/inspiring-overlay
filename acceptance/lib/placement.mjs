import assert from 'node:assert/strict'

// The app rounds the size of its window up to whole pixels.
const ROUNDING = 1

export function isInBottomLeftCorner(frame, area) {
  return frame.x === area.x && frame.y + frame.height === area.y + area.height
}

/** Asserts the default maximum size, given the main screen and its usable area. */
export function assertWithinMaximumSize(frame, { screen, usableArea }) {
  const width = Math.min(usableArea.width, (screen.height * 16) / 9) / 2
  const height = usableArea.height / 2
  assert.ok(frame.width > 0 && frame.height > 0, `the overlay is empty: ${JSON.stringify(frame)}`)
  assert.ok(
    frame.width < width + ROUNDING && frame.height < height + ROUNDING,
    `the overlay is larger than ${width} x ${height}: ${JSON.stringify(frame)}`
  )
}
