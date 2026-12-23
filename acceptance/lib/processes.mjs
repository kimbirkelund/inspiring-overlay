import { spawn } from 'node:child_process'
import { mkdtempSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { setTimeout as sleep } from 'node:timers/promises'
import { fileURLToPath } from 'node:url'

const POLL_MS = 20

let cleaner

function tellCleaner(note) {
  if (!cleaner) {
    const script = fileURLToPath(new URL('cleaner.mjs', import.meta.url))
    // Detached, so that Ctrl+C in the terminal does not end it too.
    cleaner = spawn(process.execPath, [script], {
      detached: true,
      windowsHide: true,
      stdio: ['pipe', 'ignore', 'ignore']
    })
    cleaner.unref()
    cleaner.stdin.unref()
  }
  cleaner.stdin.write(`${JSON.stringify(note)}\n`)
}

/** A new folder, deleted at the latest when this process ends. */
export function makeTemporaryFolder() {
  const folder = mkdtempSync(join(tmpdir(), 'inspiring-overlay-acceptance-'))
  tellCleaner({ folder })
  return folder
}

/** Starts a process that is stopped at the latest when this process ends. */
export function start(file, args, options) {
  const child = spawn(file, args, { windowsHide: true, ...options })
  if (child.pid) tellCleaner({ started: child.pid })
  child.ended = new Promise((resolve) => {
    child.once('error', (error) => resolve(error.message))
    child.once('close', (code, signal) => {
      tellCleaner({ ended: child.pid })
      resolve(signal ?? code)
    })
  })
  child.ended.then(() => (child.hasEnded = true))
  return child
}

/** Whether the process ended by itself in time. It has ended in any case afterwards. */
export async function endWithin(child, milliseconds) {
  const timeout = new AbortController()
  const inTime = await Promise.race([
    child.ended.then(() => true),
    sleep(milliseconds, false, { signal: timeout.signal }).catch(() => false)
  ])
  timeout.abort()
  if (!inTime) {
    child.kill('SIGKILL')
    await child.ended
  }
  return inTime
}

/** Repeats `check` until it returns something truthy, and returns that. */
export async function eventually(check, { timeout = 10_000, orElse }) {
  const deadline = Date.now() + timeout
  for (;;) {
    const result = await check()
    if (result) return result
    if (Date.now() > deadline) throw new Error(`${orElse()} within ${timeout} ms`)
    await sleep(POLL_MS)
  }
}
