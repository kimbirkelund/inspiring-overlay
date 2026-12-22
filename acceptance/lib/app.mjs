import { readFileSync, rmSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { EventLog, findProblem } from './events.mjs'
import { describeProblems } from './outcome.mjs'
import { endWithin, eventually, makeTemporaryFolder, start } from './processes.mjs'
import { probe } from './tools.mjs'

const COMMAND_TIMEOUT_MS = 10_000
const QUIT_TIMEOUT_MS = 5_000

const debugBuild = `target/debug/inspiring-overlay${process.platform === 'win32' ? '.exe' : ''}`
const binary =
  process.env.ACCEPTANCE_APP || fileURLToPath(new URL(`../../${debugBuild}`, import.meta.url))

/** The built app, with its files in a temporary folder. Whoever creates one must `stop` it. */
export class App {
  #root = makeTemporaryFolder()
  #log = new EventLog()
  #bytesRead = 0
  #allowMissingPermission
  #process
  #hasStarted = false
  #isStopped = false

  constructor({ allowMissingPermission = false } = {}) {
    this.#allowMissingPermission = allowMissingPermission
  }

  get pid() {
    return this.#process?.pid
  }

  /** Everything the app has logged so far. */
  get events() {
    this.#readLog()
    return this.#log.events
  }

  /** Starts the app, with a command if given. */
  async start(command) {
    this.#process = this.#launch(command ? [command] : [])
    const started = await this.waitFor('app.started').catch((error) => {
      if (this.#process.exitCode !== 0) throw error
      // A running instance takes over the launch, which then ends well.
      throw new Error('another instance of inspiring-overlay is running: quit it and rerun')
    })
    this.#hasStarted = true
    return started
  }

  /** Runs a second process that passes the command on, and returns its exit code. */
  async run(command) {
    if (!this.#process || this.#process.hasEnded) throw new Error('the app is not running')
    const sender = this.#launch([command])
    if (!(await endWithin(sender, COMMAND_TIMEOUT_MS))) {
      throw new Error(`\`${command}\` did not end within ${COMMAND_TIMEOUT_MS} ms`)
    }
    return sender.exitCode
  }

  /**
   * Waits for an event in the app's log and returns it. Pass an event returned earlier as `after`
   * to wait for a later one, and `where` to check its fields. Fails at once when the app ends or
   * reports a problem.
   */
  waitFor(name, { after, where, timeout } = {}) {
    return eventually(
      async () => {
        const { hasEnded, ended } = this.#process
        const { events } = this
        const problem = findProblem(events, {
          allowMissingPermission: this.#allowMissingPermission
        })
        if (problem && name !== problem.event) {
          throw new Error(`the app reports a problem: ${JSON.stringify(problem)}`)
        }
        const found = this.#log.find(name, { after, where })
        if (!found && hasEnded) {
          throw new Error(`the app ended (${await ended}) without logging ${name}`)
        }
        return found
      },
      { timeout, orElse: () => `no matching ${name} in ${JSON.stringify(this.events)}` }
    )
  }

  /** Pass the `window` of the `overlay.shown` event once it is known. */
  probe(window) {
    return probe(this.pid, window)
  }

  /** Stops only this instance, and returns what went wrong in it, if anything. */
  async stop() {
    this.#isStopped = true
    let wasKilled = false
    if (this.#process && !this.#process.hasEnded) {
      // An instance that has not started yet might not be the one that `quit` reaches.
      if (this.#hasStarted) {
        await endWithin(this.#spawn(['quit']), QUIT_TIMEOUT_MS)
        wasKilled = !(await endWithin(this.#process, QUIT_TIMEOUT_MS))
      } else {
        wasKilled = !(await endWithin(this.#process, 0))
      }
    }
    try {
      this.#readLog()
    } finally {
      rmSync(this.#root, { recursive: true, force: true, maxRetries: 20, retryDelay: 100 })
    }
    if (!this.#process) return []
    return describeProblems({
      wasKilled,
      ended: await this.#process.ended,
      events: this.#log.events,
      allowMissingPermission: this.#allowMissingPermission
    })
  }

  #launch(args) {
    // A step that timed out keeps running, and must not start anything after the teardown.
    if (this.#isStopped) throw new Error('the app was stopped')
    return this.#spawn(args)
  }

  #spawn(args) {
    return start(binary, args, {
      env: { ...process.env, INSPIRING_OVERLAY_ROOT: this.#root },
      stdio: ['ignore', 'ignore', 'inherit']
    })
  }

  #readLog() {
    let content
    try {
      content = readFileSync(join(this.#root, 'logs', 'inspiring-overlay.log'))
    } catch (error) {
      if (error.code === 'ENOENT') return
      throw error
    }
    this.#log.append(content.subarray(this.#bytesRead))
    this.#bytesRead = content.length
  }
}
