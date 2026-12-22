import { EventLog } from './events.mjs'
import { requireSafeInput } from './input.mjs'
import { endWithin, eventually, start } from './processes.mjs'
import { runTool, toolCommand } from './tools.mjs'

const READY_TIMEOUT_MS = 20_000
const STOP_TIMEOUT_MS = 5_000

/**
 * A window that records the key presses and clicks it receives. Input can only be sent through it,
 * because input goes to whichever app is frontmost, which could be one the user works in.
 * Whoever creates one must `stop` it.
 */
export class Target {
  #log = new EventLog()
  #failure
  #errors = ''
  #process
  #ready

  constructor({ x, y, width, height }) {
    const [file, args] = toolCommand('target', [x, y, width, height])
    // It runs until its input ends, so the pipe has to stay open.
    this.#process = start(file, args, { stdio: ['pipe', 'pipe', 'pipe'] })
    this.#process.stdin.on('error', () => {})
    this.#process.stderr.on('data', (chunk) => (this.#errors += chunk))
    this.#process.stdout.on('data', (chunk) => {
      try {
        this.#log.append(chunk)
        for (const event of this.events) event.receivedAt ??= Date.now()
      } catch (error) {
        this.#failure ??= error
      }
    })
  }

  get pid() {
    return this.#ready?.pid
  }

  get frame() {
    return this.#ready?.frame
  }

  /** Everything the window has received so far. */
  get events() {
    return this.#log.events
  }

  /** Waits until the window is frontmost. */
  async waitUntilReady() {
    this.#ready = await this.waitFor('ready', { timeout: READY_TIMEOUT_MS })
  }

  /** Waits for a `key` or `click` event and returns it. Takes the same options as the app's. */
  waitFor(name, { after, where, timeout } = {}) {
    return eventually(
      () => {
        if (this.#failure) throw this.#failure
        const { hasEnded } = this.#process
        const found = this.#log.find(name, { after, where })
        if (!found && hasEnded) throw new Error(`the target ended: ${this.#errors.trim()}`)
        return found
      },
      {
        timeout,
        orElse: () => `the target got no matching ${name}: ${JSON.stringify(this.events)}`
      }
    )
  }

  pressKey(key) {
    return this.#send(['key', key])
  }

  click(x, y) {
    return this.#send(['click', x, y], { x, y })
  }

  movePointer(x, y) {
    return this.#send(['move', x, y], { x, y })
  }

  async stop() {
    this.#process.stdin.end()
    await endWithin(this.#process, STOP_TIMEOUT_MS)
    return []
  }

  async #send(input, point) {
    requireSafeInput({ isReady: Boolean(this.#ready), frame: this.frame, point })
    // Given the process, the helper sends nothing unless that process is frontmost.
    return runTool('input', ...input, this.pid)
  }
}
