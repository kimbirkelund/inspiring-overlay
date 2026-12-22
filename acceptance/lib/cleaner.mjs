// Runs beside a test run and cleans up after it, also when the run was killed: its input ends when
// the run is gone, however that happened.
import { rmSync } from 'node:fs'
import { text } from 'node:stream/consumers'
import { findLeftovers } from './leftovers.mjs'

const { pids, folders } = findLeftovers(await text(process.stdin))
for (const pid of pids) {
  try {
    process.kill(pid, 'SIGKILL')
  } catch (error) {
    if (error.code !== 'ESRCH') console.error(error)
  }
}
for (const folder of folders) {
  rmSync(folder, { recursive: true, force: true, maxRetries: 20, retryDelay: 100 })
}
