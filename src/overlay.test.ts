import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import {
  createFader,
  createSizeReporter,
  fadeInTimeoutMs,
  fadeOutTimeoutMs,
  fitScale
} from './overlay'

describe('fitScale', () => {
  const natural = { width: 400, height: 200 }

  // ROV-12
  it('shrinks uniformly by the tighter dimension', () => {
    expect(fitScale(natural, { width: 200, height: 200 })).toBe(0.5)
    expect(fitScale(natural, { width: 400, height: 50 })).toBe(0.25)
  })

  it('never enlarges', () => {
    expect(fitScale(natural, { width: 800, height: 600 })).toBe(1)
  })

  it('leaves the content unscaled when a size is empty', () => {
    expect(fitScale({ width: 0, height: 0 }, natural)).toBe(1)
    expect(fitScale(natural, { width: 0, height: 0 })).toBe(1)
  })
})

describe('createSizeReporter', () => {
  it('reports whole pixels, rounded up, only when they change', () => {
    const report = vi.fn()
    const send = createSizeReporter(report)

    send({ width: 100.2, height: 50 })
    send({ width: 100.9, height: 50 })
    send({ width: 120, height: 50 })

    expect(report.mock.calls).toEqual([[{ width: 101, height: 50 }], [{ width: 120, height: 50 }]])
  })
})

// ROV-10
describe('createFader', () => {
  let visible: boolean
  let transparent: boolean
  let opaque: boolean
  const done = vi.fn()
  const fadedIn = vi.fn()

  const fader = () =>
    createFader({
      setVisible: (value) => (visible = value),
      isOpaque: () => opaque,
      isTransparent: () => transparent,
      onFadedIn: fadedIn,
      onFadedOut: done
    })

  beforeEach(() => {
    vi.useFakeTimers()
    done.mockClear()
    fadedIn.mockClear()
    opaque = false
    visible = false
    transparent = false
  })

  afterEach(() => {
    vi.useRealTimers()
  })

  it('reports done once, when the transition ends transparent', () => {
    const subject = fader()
    subject.fadeIn()
    expect(visible).toBe(true)

    subject.fadeOut()
    expect(visible).toBe(false)
    expect(done).not.toHaveBeenCalled()

    transparent = true
    subject.transitionEnded()
    subject.transitionEnded()
    vi.advanceTimersByTime(fadeOutTimeoutMs)

    expect(done).toHaveBeenCalledTimes(1)
  })

  it('ignores a late transition end of the fade-in', () => {
    const subject = fader()
    subject.fadeIn()
    subject.fadeOut()
    subject.transitionEnded()

    expect(done).not.toHaveBeenCalled()
  })

  it('is done at once when already transparent', () => {
    transparent = true
    const subject = fader()

    subject.fadeOut()
    vi.advanceTimersByTime(fadeOutTimeoutMs)

    expect(done).toHaveBeenCalledTimes(1)
  })

  it('is done after a timeout when no transition ends', () => {
    fader().fadeOut()

    vi.advanceTimersByTime(fadeOutTimeoutMs)

    expect(done).toHaveBeenCalledTimes(1)
  })

  it('reports once for a repeated fade-out', () => {
    const subject = fader()
    subject.fadeOut()
    subject.fadeOut()

    vi.advanceTimersByTime(fadeOutTimeoutMs * 2)

    expect(done).toHaveBeenCalledTimes(1)
  })

  it('drops a pending fade-out on fade-in', () => {
    const subject = fader()
    subject.fadeOut()
    subject.fadeIn()

    vi.advanceTimersByTime(fadeOutTimeoutMs)

    expect(done).not.toHaveBeenCalled()
    expect(visible).toBe(true)
  })

  it('reports the fade-in done once, when the transition ends opaque', () => {
    const subject = fader()
    subject.fadeIn()
    subject.transitionEnded()
    expect(fadedIn).not.toHaveBeenCalled()

    opaque = true
    subject.transitionEnded()
    subject.transitionEnded()
    vi.advanceTimersByTime(fadeInTimeoutMs)

    expect(fadedIn).toHaveBeenCalledTimes(1)
  })

  it('reports the fade-in done at once when already opaque', () => {
    opaque = true

    fader().fadeIn()

    expect(fadedIn).toHaveBeenCalledTimes(1)
  })

  it('reports the fade-in done after a timeout when no transition ends', () => {
    const subject = fader()
    subject.fadeIn()
    subject.fadeIn()

    vi.advanceTimersByTime(fadeInTimeoutMs * 2)

    expect(fadedIn).toHaveBeenCalledTimes(1)
  })

  it('does not report a fade-in that a fade-out cut short', () => {
    const subject = fader()
    subject.fadeIn()
    subject.fadeOut()

    vi.advanceTimersByTime(fadeInTimeoutMs)

    expect(fadedIn).not.toHaveBeenCalled()
    expect(done).toHaveBeenCalledTimes(1)
  })
})
