import assert from 'node:assert/strict'
import { setTimeout as sleep } from 'node:timers/promises'
import { Given, Then, When } from '@cucumber/cucumber'
import { askOperator, tellOperator } from '../lib/operator.mjs'
import { checkGrants } from '../lib/permissions.mjs'
import { eventually } from '../lib/processes.mjs'
import { readDesktop } from '../lib/tools.mjs'

const attended = { timeout: -1 }
const LOCKED_FOR_MS = 5_000
const REVOKE_ATTEMPTS = 3

const lockIs = (locked) =>
  eventually(async () => (await readDesktop()).locked === locked, { timeout: Infinity })

Given('the operator has locked the session', attended, async function () {
  for (;;) {
    askOperator(
      'After pressing Enter, lock the session, wait at least 10 seconds, then unlock it as\n' +
        '>>> usual. After that, leave the keyboard and mouse alone until the result is printed.\n' +
        '>>> Press Enter to begin.'
    )
    await lockIs(true)
    await sleep(LOCKED_FOR_MS)
    if ((await readDesktop()).locked) return
    tellOperator('That was too short.')
  }
})

Given('the overlay has not been shown', function () {
  assert.deepEqual(
    this.app.events.filter(({ event }) => event === 'overlay.shown'),
    []
  )
})

When('the operator unlocks the session', attended, async function () {
  this.before = this.app.events.at(-1)
  await lockIs(false)
})

const revoked =
  'the operator has turned off Input Monitoring and Accessibility for the terminal app'

Given(revoked, attended, async function () {
  this.hasAskedToRevoke = true
  for (let attempt = 1; attempt <= REVOKE_ATTEMPTS; attempt++) {
    askOperator(
      'Under System Settings > Privacy & Security, turn OFF the terminal app you started this\n' +
        '>>> from, in both Input Monitoring and Accessibility (each lets the app see key presses).\n' +
        '>>> If macOS offers to quit and reopen the terminal app, choose "Later".\n' +
        '>>> You are asked to turn both back on at the end. If the run dies before that, turn them\n' +
        '>>> back on in the same two places and restart the terminal app.\n' +
        '>>> Press Enter when both are off.'
    )
    const { accessibility, events } = await checkGrants()
    if (accessibility) {
      tellOperator('Accessibility is still on for the terminal app.')
      continue
    }
    assert.ok(
      events.some(({ event }) => event === 'permission.missing'),
      'Accessibility is off, but the app logs no permission.missing: either Input Monitoring is ' +
        'still on for the terminal app, or the app does not notice that it is off'
    )
    return
  }
  throw new Error(
    `after ${REVOKE_ATTEMPTS} attempts, the terminal app and the app started from it still have ` +
      'Accessibility: either it is still on, or macOS applies the change only once the terminal ' +
      'app is restarted'
  )
})

When('the app is started without those permissions', async function () {
  await this.startApp({ allowMissingPermission: true })
})

Then('the app reports which permission is missing and how to grant it', async function () {
  const missing = await this.app.waitFor('permission.missing')
  assert.equal(missing.permission, 'input_monitoring')
  assert.match(missing.how_to_grant, /System Settings.*Input Monitoring/)
})

When('the operator clicks the overlay', attended, async function () {
  tellOperator('Click the overlay in the bottom-left corner of the main screen.')
  await this.app.waitFor('overlay.hidden', { after: this.shown, timeout: Infinity })
})
