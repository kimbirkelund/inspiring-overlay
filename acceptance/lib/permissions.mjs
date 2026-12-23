import { App } from './app.mjs'
import { describeMissingGrants } from './grants.mjs'
import { runTool } from './tools.mjs'

/** Says which permissions macOS withholds, or returns null when none is missing. */
export async function findMissingGrants() {
  return describeMissingGrants(await checkGrants())
}

/**
 * Whether the harness may send input, and what the app logs about its permissions. Starts the app
 * briefly to find out, so no other instance can be running.
 */
export async function checkGrants() {
  const { accessibility } = await runTool('input', 'access')

  const app = new App({ allowMissingPermission: true })
  let problems
  try {
    await app.start()
  } finally {
    problems = await app.stop()
  }
  // The app handles `quit` only after it has checked its permissions, so the log is complete if
  // the app quit by itself.
  if (problems.length > 0) throw new Error(problems.join('; '))

  return { accessibility, events: app.events }
}
