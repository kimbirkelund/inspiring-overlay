import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import {
  createFader,
  createSizeReporter,
  fadeInTimeoutMs,
  fadeOutTimeoutMs,
  fitScale,
  maxOpacities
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
  let opacity: number
  let frames: (() => void)[]
  const done = vi.fn()
  const fadedIn = vi.fn()

  const fader = () =>
    createFader({
      setVisible: (value) => (visible = value),
      opacity: () => opacity,
      onNextFrame: (callback) => frames.push(callback),
      onFadedIn: fadedIn,
      onFadedOut: done
    })

  function frame(value: number) {
    opacity = value
    for (const callback of frames.splice(0)) callback()
  }

  beforeEach(() => {
    vi.useFakeTimers()
    done.mockClear()
    fadedIn.mockClear()
    visible = false
    opacity = 0.5
    frames = []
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

    opacity = 0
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
    opacity = 0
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

    opacity = 1
    subject.transitionEnded()
    subject.transitionEnded()
    vi.advanceTimersByTime(fadeInTimeoutMs)

    expect(fadedIn).toHaveBeenCalledTimes(1)
  })

  it('reports the fade-in done at once when already opaque', () => {
    opacity = 1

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

  it('reports the opacities of a fade-in from start to end', () => {
    opacity = 0
    const subject = fader()
    subject.fadeIn()
    frame(0.25)
    frame(0.87654)
    opacity = 1
    subject.transitionEnded()
    frame(1)

    expect(fadedIn.mock.calls).toEqual([[[0, 0.25, 0.877, 1]]])
    expect(frames).toEqual([])
  })

  it('reports a fade-out from the opacity a cut-short fade-in reached', () => {
    opacity = 0
    const subject = fader()
    subject.fadeIn()
    frame(0.3)
    opacity = 0.4
    subject.fadeOut()
    frame(0.2)
    opacity = 0
    subject.transitionEnded()

    expect(fadedIn).not.toHaveBeenCalled()
    expect(done.mock.calls).toEqual([[[0.4, 0.2, 0]]])
  })

  it('reports the opacity actually reached when no transition ends', () => {
    fader().fadeOut()
    frame(0.45)

    vi.advanceTimersByTime(fadeOutTimeoutMs)

    expect(done.mock.calls).toEqual([[[0.5, 0.45, 0.45]]])
  })

  it('thins out many opacities evenly, keeping the first and the last', () => {
    opacity = 0
    const subject = fader()
    subject.fadeIn()
    for (let i = 1; i < 200; i++) frame(i / 200)
    opacity = 1
    subject.transitionEnded()

    const opacities: number[] = fadedIn.mock.calls[0][0]
    expect(opacities).toHaveLength(maxOpacities)
    expect(opacities[0]).toBe(0)
    expect(opacities.at(-1)).toBe(1)
    expect(opacities).toEqual([...new Set(opacities)].sort((a, b) => a - b))
  })
})
