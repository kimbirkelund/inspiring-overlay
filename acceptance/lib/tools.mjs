import { execFile } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { promisify } from 'node:util'

const TIMEOUT_MS = 20_000
const root = fileURLToPath(new URL('../../', import.meta.url))

/** The program and arguments that run a native helper. */
export function toolCommand(name, args, { platform = process.platform, folder = root } = {}) {
  const values = args.map(String)
  if (platform === 'darwin') return [`${folder}build/tools/${name}`, values]
  if (platform !== 'win32') throw new Error(`no native helpers for ${platform}`)
  const script = `${folder}acceptance/tools/windows/${name[0].toUpperCase()}${name.slice(1)}.ps1`
  return ['pwsh', ['-NoProfile', '-NonInteractive', '-File', script, ...values]]
}

/** Runs a helper that prints one JSON object and ends. */
export async function runTool(name, ...args) {
  const [file, argv] = toolCommand(name, args)
  try {
    const { stdout } = await promisify(execFile)(file, argv, {
      timeout: TIMEOUT_MS,
      windowsHide: true
    })
    return JSON.parse(stdout)
  } catch (error) {
    throw new Error(`${name} ${args.join(' ')}: ${error.stderr?.trim() || error.message}`, {
      cause: error
    })
  }
}

/**
 * The main screen and its usable area, in the coordinates of the app's log, and whether the session
 * is locked.
 */
export function readDesktop() {
  return runTool('desktop')
}

/**
 * What the system says about a window of the process, and which process is frontmost. Traits that
 * cannot be observed are null.
 */
export function probe(pid, window) {
  return runTool('probe', pid, ...(window === undefined ? [] : [window]))
}
