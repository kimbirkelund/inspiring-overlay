// Prints what to grant before the acceptance tier can run, or nothing when it can. macOS only.
import { App } from './app.mjs'
import { describeMissingGrants } from './grants.mjs'
import { runTool } from './tools.mjs'

const { accessibility } = await runTool('input', 'access')

const app = new App({ allowMissingPermission: true })
let problems
try {
  await app.start()
} finally {
  problems = await app.stop()
}
// The app handles `quit` only after it has checked its permissions, so the log is complete if the
// app quit by itself.
if (problems.length > 0) throw new Error(problems.join('; '))

const missing = describeMissingGrants({ accessibility, events: app.events })
if (missing) console.log(missing)
