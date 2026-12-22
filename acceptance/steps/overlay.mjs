import assert from 'node:assert/strict'
import { setTimeout as sleep } from 'node:timers/promises'
import { Given, Then, When } from '@cucumber/cucumber'
import {
  CLEARLY_AFTER_SHOW_MS,
  assertGradual,
  assertInterrupted,
  isWellTimed
} from '../lib/fades.mjs'
import { assertWithinMaximumSize, isInBottomLeftCorner } from '../lib/placement.mjs'
import { eventually } from '../lib/processes.mjs'
import { readDesktop } from '../lib/tools.mjs'

// Much longer than a fade, so that a hide or a second show would have been logged by then.
const LONG_ENOUGH_TO_REACT_MS = 1_500
const AIM_AFTER_SHOW_MS = 150
const HIDE_ATTEMPTS = 8
// Each attempt starts several native helpers, which take seconds on Windows.
const HIDE_TIMEOUT_MS = 240_000

/** Waits until the system agrees that the overlay, or what `accept` asks of it, is on screen. */
async function seeOverlay(world, accept = () => true) {
  let seen
  return eventually(
    async () => {
      seen = await world.app.probe(world.shown.window)
      return seen.visible && accept(seen) && seen
    },
    { orElse: () => `the overlay is not on screen as expected: ${JSON.stringify(seen)}` }
  )
}

async function waitUntilGone(world) {
  const { window } = world.shown
  await eventually(async () => !(await world.app.probe(window)).visible, {
    orElse: () => 'the overlay is still on screen'
  })
}

async function show(world) {
  const after = world.app.events.at(-1)
  world.exitCode = await world.app.run('show')
  world.shown = await world.app.waitFor('overlay.shown', { after })
}

async function showFully(world) {
  await show(world)
  await world.app.waitFor('overlay.faded_in', { after: world.shown })
  world.seen = await seeOverlay(world)
}

/** Covers at least the largest overlay, wherever the app thinks that is. */
async function useAnotherApp(world) {
  const { usableArea } = await readDesktop()
  const width = Math.floor(usableArea.width / 2)
  const height = Math.floor(usableArea.height / 2) + 1
  await world.startTarget({
    x: usableArea.x,
    y: usableArea.y + usableArea.height - height,
    width,
    height
  })
}

async function pressAndReceive(target, key) {
  const after = target.events.at(-1)
  await target.pressKey(key)
  return target.waitFor('key', { after, where: (event) => event.key === key })
}

/** Hides the overlay during its fade-in, which is shorter than it can take to send a key press. */
async function hideDuringFadeIn(world) {
  const { app, target } = world
  let keyDelay = 0
  let showDelay = 0
  const attempts = []
  // The first key press can take longer to arrive. The overlay is hidden, so it hides nothing.
  await pressAndReceive(target, 'space')
  while (attempts.length < HIDE_ATTEMPTS) {
    const after = app.events.at(-1)
    const [{ receivedAt }] = await Promise.all([
      sleep(keyDelay).then(() => pressAndReceive(target, 'a')),
      sleep(showDelay).then(() => app.run('show'))
    ])
    world.shown = await app.waitFor('overlay.shown', { after })
    const lead = receivedAt - Date.parse(world.shown.timestamp)

    const sinceShown = (name) =>
      app.events.slice(app.events.indexOf(world.shown)).find(({ event }) => event === name)

    // The key press may have come before the show, and then hides nothing.
    if (lead < CLEARLY_AFTER_SHOW_MS) {
      await eventually(() => sinceShown('overlay.faded_in') || sinceShown('overlay.hidden'), {
        orElse: () => `the overlay neither faded in nor went away: ${JSON.stringify(app.events)}`
      })
      if (!sinceShown('overlay.hidden')) await pressAndReceive(target, 'a')
    }
    world.hidden = await app.waitFor('overlay.hidden', { after: world.shown })
    await waitUntilGone(world)
    const { opacities } = fade(world, 'overlay.faded_out')
    if (isWellTimed({ lead, hasFadedIn: Boolean(sinceShown('overlay.faded_in')), opacities }))
      return
    attempts.push({ lead, opacity: opacities[0] })

    const balance = keyDelay - showDelay + (AIM_AFTER_SHOW_MS - lead)
    keyDelay = Math.max(0, balance)
    showDelay = Math.max(0, -balance)
  }
  throw new Error(`no hide came early in the fade-in: ${JSON.stringify(attempts)}`)
}

Given('the app is running', async function () {
  await this.startApp()
})

Given('another app is in use', async function () {
  await useAnotherApp(this)
})

Given('another app in use covers the whole screen', async function () {
  const { screen } = await readDesktop()
  await this.startTarget(screen)
  assert.deepEqual(this.target.frame, screen)
})

Given('the overlay is shown', async function () {
  await showFully(this)
})

When('the user runs the show command', async function () {
  this.before = this.app.events.at(-1)
  this.exitCode = await this.app.run('show')
})

When('the user starts the app with the show command', async function () {
  await this.startApp({ command: 'show' })
  this.before = this.app.events[0]
})

When('the user presses {word}', async function (key) {
  await this.target.pressKey(key)
})

When('the user clicks the overlay', async function () {
  // The probe cannot tell where a click goes while windows change.
  this.seen = await seeOverlay(this, ({ clickThrough }) => clickThrough !== null)
  const { x, y, width, height } = this.seen.frame
  this.clicked = { x: Math.floor(x + width / 2), y: Math.floor(y + height / 2) }
  await this.target.click(this.clicked.x, this.clicked.y)
})

When('the user moves the pointer over the overlay', async function () {
  const { x, y, width, height } = this.seen.frame
  for (const part of [0.25, 0.5, 0.75]) {
    await this.target.movePointer(x + width * part, y + height * part)
  }
})

When('the overlay is shown and hidden again', async function () {
  const foreground = []
  let isDone = false
  const watch = async () => {
    do foreground.push((await this.app.probe()).frontmostPid)
    while (!isDone)
  }
  const watching = watch()
  try {
    await showFully(this)
    await this.target.pressKey('a')
    this.hidden = await this.app.waitFor('overlay.hidden', { after: this.shown })
    await waitUntilGone(this)
  } finally {
    isDone = true
    await watching
  }
  foreground.push((await this.app.probe()).frontmostPid)
  this.foreground = foreground
})

const slow = { timeout: HIDE_TIMEOUT_MS }

When('the overlay is hidden while it is still fading in', slow, async function () {
  await hideDuringFadeIn(this)
})

Then('the running app shows the overlay', async function () {
  this.shown = await this.app.waitFor('overlay.shown', { after: this.before })
  await seeOverlay(this)
})

Then('the command has ended successfully', function () {
  assert.equal(this.exitCode, 0)
})

Then('the trigger is ignored', async function () {
  await this.app.waitFor('trigger.ignored', {
    after: this.shown,
    where: ({ trigger }) => trigger === 'show'
  })
})

Then('the overlay stays on screen', async function () {
  await sleep(LONG_ENOUGH_TO_REACT_MS)
  const { events } = this.app
  const reactions = events
    .slice(events.indexOf(this.shown) + 1)
    .filter(({ event }) => event !== 'overlay.faded_in' && event !== 'trigger.ignored')
  assert.deepEqual(reactions, [])
  assert.equal((await this.app.probe(this.shown.window)).visible, true)
})

Then('the overlay is above every other window', async function () {
  this.shown = await this.app.waitFor('overlay.shown', { after: this.before })
  const { frontmostPid } = await seeOverlay(this, ({ topmost }) => topmost)
  assert.equal(frontmostPid, this.target.pid, 'the app that covers the screen is not in use')
})

Then('the other app was in the foreground all the time', function () {
  // Null where the system does not tell.
  assert.notEqual(this.seen.noActivate, false, 'the overlay would take focus when activated')
  assert.deepEqual([...new Set(this.foreground)], [this.target.pid])
})

Then('the other app receives key presses both while it is shown and afterwards', async function () {
  // The key press that hid the overlay.
  const after = await this.target.waitFor('key', { where: ({ key }) => key === 'a' })
  await this.target.pressKey('space')
  await this.target.waitFor('key', { after, where: ({ key }) => key === 'space' })
})

Then('the overlay goes away because of a key press', async function () {
  await assertHidden(this, 'key')
})

Then('the overlay goes away because of a click', async function () {
  await assertHidden(this, 'click')
})

async function assertHidden(world, reason) {
  const hidden = await world.app.waitFor('overlay.hidden', { after: world.shown })
  assert.equal(hidden.reason, reason)
  await waitUntilGone(world)
}

Then('the other app receives {word}', async function (key) {
  await this.target.waitFor('key', { where: (event) => event.key === key })
})

Then('the other app receives the click', async function () {
  assert.equal(this.seen.clickThrough, true, 'the system would give the overlay the click')
  const { x, y } = await this.target.waitFor('click')
  const isThere = Math.abs(x - this.clicked.x) <= 1 && Math.abs(y - this.clicked.y) <= 1
  assert.ok(isThere, `the click arrived at (${x}, ${y}), not ${JSON.stringify(this.clicked)}`)
})

Then('it faded in from fully transparent to fully visible', function () {
  const { opacities } = fade(this, 'overlay.faded_in')
  assert.deepEqual([opacities[0], opacities.at(-1)], [0, 1])
  assertGradual(opacities, 'rising')
})

Then('it faded out from fully visible to fully transparent', function () {
  const { opacities } = fade(this, 'overlay.faded_out')
  assert.deepEqual([opacities[0], opacities.at(-1)], [1, 0])
  assertGradual(opacities, 'falling')
})

Then('it faded out from partly visible to fully transparent', function () {
  assertInterrupted(fade(this, 'overlay.faded_out').opacities)
})

function fade(world, name) {
  const { events } = world.app
  const found = events
    .slice(events.indexOf(world.shown), events.indexOf(world.hidden))
    .filter(({ event }) => event === name)
  assert.equal(found.length, 1, `expected one ${name}: ${JSON.stringify(events)}`)
  return found[0]
}

Then(
  "the overlay is in the bottom-left corner of the main screen's usable area",
  async function () {
    this.shown = await this.app.waitFor('overlay.shown', { after: this.before })
    this.desktop = await readDesktop()
    // The system can report a frame that still grows for a moment after the show.
    this.seen = await seeOverlay(this, ({ frame }) =>
      isInBottomLeftCorner(frame, this.desktop.usableArea)
    )
  }
)

Then('the overlay is no larger than the default maximum size', function () {
  assertWithinMaximumSize(this.seen.frame, this.desktop)
})
