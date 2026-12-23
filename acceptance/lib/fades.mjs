import assert from 'node:assert/strict'

function assertSteady(opacities, direction) {
  const sign = { rising: 1, falling: -1 }[direction]
  const turns = opacities.slice(1).some((opacity, index) => sign * (opacity - opacities[index]) < 0)
  assert.ok(!turns, `the opacity is not steadily ${direction}: ${JSON.stringify(opacities)}`)
}

/** Asserts that a fade passed through several opacities between its ends, never turning back. */
export function assertGradual(opacities, direction) {
  assertSteady(opacities, direction)
  const [low, high] = [opacities[0], opacities.at(-1)].sort((a, b) => a - b)
  const between = new Set(opacities.filter((opacity) => opacity > low && opacity < high))
  assert.ok(between.size >= 3, `the opacity jumps instead of fading: ${JSON.stringify(opacities)}`)
}

// A key press is reported a moment after the app has seen it, so one that seems to come right after
// the show can have come before it.
export const CLEARLY_AFTER_SHOW_MS = 100
// The fade-in takes 400 ms, but a stall of the page can hide a part of it.
const CLEARLY_BEFORE_END_MS = 200
// Low enough for a jump to fully visible to stand out, and high enough for several frames to follow:
// a fade that is turned around early takes only a part of its time to go back.
const INTERRUPTED_OPACITY = [0.35, 0.7]

function isPartlyVisible(opacity) {
  const [low, high] = INTERRUPTED_OPACITY
  return opacity >= low && opacity <= high
}

/**
 * Whether a hide came at a useful moment of the fade-in: `lead` is the time from the show to the key
 * press. Throws when the app did not react to a key press that clearly came during the fade-in, or
 * reacted with a jump.
 */
export function isWellTimed({ lead, hasFadedIn, opacities }) {
  if (lead >= CLEARLY_AFTER_SHOW_MS && lead < CLEARLY_BEFORE_END_MS) {
    assert.ok(!hasFadedIn, `the fade-in went on after a key press ${lead} ms into it`)
    assert.ok(opacities[0] < 1, `fully visible only ${lead} ms after the show`)
  }
  const isCutShort = !hasFadedIn && opacities[0] > 0 && opacities[0] < 1
  if (isCutShort) assertTurned(opacities)
  return isCutShort && lead >= CLEARLY_AFTER_SHOW_MS && isPartlyVisible(opacities[0])
}

/** Asserts what holds however little of the fade-in there was to turn around. */
function assertTurned(opacities) {
  const text = JSON.stringify(opacities)
  const [last, turned] = opacities
  assert.equal(opacities.at(-1), 0, `not fully transparent in the end: ${text}`)
  assert.ok(!opacities.includes(1), `the overlay became fully visible first: ${text}`)
  // The first opacity is read before the fade turns around, which can be a frame later.
  assert.ok(Math.abs(turned - last) < 0.2, `the opacity jumps when the fade turns: ${text}`)
  assertSteady(opacities.slice(1), 'falling')
}

/** Asserts that a fade-out took over from a fade-in at the opacity that had reached. */
export function assertInterrupted(opacities) {
  assert.ok(isPartlyVisible(opacities[0]), `not cut short in time: ${JSON.stringify(opacities)}`)
  assertTurned(opacities)
  assertGradual(opacities.slice(1), 'falling')
}
