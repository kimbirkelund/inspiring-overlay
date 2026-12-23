import { After, Before, Status, setDefaultTimeout } from '@cucumber/cucumber'
import { listMissingGrants } from '../lib/grants.mjs'
import { askOperator } from '../lib/operator.mjs'
import { checkGrants } from '../lib/permissions.mjs'

// The native helpers take seconds to start on Windows.
setDefaultTimeout(60_000)

Before({ tags: '@macos' }, () => (process.platform === 'darwin' ? undefined : 'skipped'))

const RESTORE =
  'Under System Settings > Privacy & Security, turn the terminal app back ON in both Input\n' +
  '>>> Monitoring and Accessibility. If macOS offers to quit and reopen it, choose "Later", and\n' +
  '>>> restart it yourself after the run.\n' +
  '>>> Input Monitoring cannot be checked separately while Accessibility is on, so make sure that\n' +
  '>>> both are on.'

// Hooks run in reverse order, so the app of the scenario has been stopped by the next one.
After({ tags: '@operator and @macos', timeout: -1 }, async function () {
  if (!this.hasAskedToRevoke) return
  askOperator(`${RESTORE}\n>>> Press Enter when both are on.`)
  for (;;) {
    const problem = await checkGrants().then(
      (grants) => listMissingGrants(grants).join(' and '),
      (error) => `unknown, because the check failed: ${error.message}`
    )
    if (!problem) return
    const answer = askOperator(
      `Still missing: ${problem}.\n>>> ${RESTORE}\n` +
        '>>> Press Enter to check again, or type "stop" and press Enter to give up.'
    )
    if (answer.toLowerCase() === 'stop') {
      throw new Error(
        `gave up while still missing: ${problem}. Turn on both Input Monitoring and ` +
          'Accessibility for the terminal app, and restart it'
      )
    }
  }
})

After(async function ({ result }) {
  const hasFailed = result?.status === Status.FAILED
  try {
    if (hasFailed) {
      if (this.app) this.log(`app: ${JSON.stringify(this.app.events)}`)
      if (this.target) this.log(`target: ${JSON.stringify(this.target.events)}`)
    }
  } finally {
    await this.dispose({ ignoreProblems: hasFailed })
  }
})
