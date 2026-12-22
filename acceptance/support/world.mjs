import { World, setWorldConstructor } from '@cucumber/cucumber'
import { App } from '../lib/app.mjs'
import { Target } from '../lib/target.mjs'

class AcceptanceWorld extends World {
  #startedHere = []
  #isDisposed = false

  /** Starts the app. `this.app` is the latest one started. */
  async startApp({ command, ...options } = {}) {
    this.app = this.#own(() => new App(options))
    await this.app.start(command)
    return this.app
  }

  /** Opens a window at the frame that records its input, and waits until it is frontmost. */
  async startTarget(frame) {
    this.target = this.#own(() => new Target(frame))
    await this.target.waitUntilReady()
    return this.target
  }

  /** Stops everything, then fails if that went wrong or, unless told not to, if the app did. */
  async dispose({ ignoreProblems = false } = {}) {
    this.#isDisposed = true
    const results = await Promise.allSettled(this.#startedHere.map((started) => started.stop()))
    const failures = results.flatMap(({ reason, value }) => {
      if (reason) return [`the teardown failed: ${reason.message}`]
      return ignoreProblems ? [] : value
    })
    if (failures.length > 0) throw new Error(failures.join('; '))
  }

  #own(create) {
    // A step that timed out keeps running, and must not start anything after the teardown.
    if (this.#isDisposed) throw new Error('the scenario has ended')
    const started = create()
    this.#startedHere.push(started)
    return started
  }
}

setWorldConstructor(AcceptanceWorld)
