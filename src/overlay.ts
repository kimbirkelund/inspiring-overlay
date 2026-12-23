export interface Size {
  width: number
  height: number
}

export function fitScale(natural: Size, viewport: Size): number {
  const scale = Math.min(viewport.width / natural.width, viewport.height / natural.height)
  return scale > 0 && scale < 1 ? scale : 1
}

export function createSizeReporter(report: (size: Size) => void): (natural: Size) => void {
  let last: Size | undefined
  return (natural) => {
    const size = { width: Math.ceil(natural.width), height: Math.ceil(natural.height) }
    if (size.width === last?.width && size.height === last.height) return
    last = size
    report(size)
  }
}

// Longer than the CSS fades, for when no transition event arrives.
export const fadeInTimeoutMs = 600
export const fadeOutTimeoutMs = 400

export const maxOpacities = 32

function summarize(opacities: number[]): number[] {
  const count = Math.min(opacities.length, maxOpacities)
  const step = count > 1 ? (opacities.length - 1) / (count - 1) : 0
  return Array.from({ length: count }, (_, index) => {
    const opacity = opacities[Math.round(index * step)]
    return Math.round(opacity * 1000) / 1000
  })
}

export function createFader(view: {
  setVisible(visible: boolean): void
  opacity(): number
  onNextFrame(callback: () => void): void
  onFadedIn(opacities: number[]): void
  onFadedOut(opacities: number[]): void
}) {
  interface Fade {
    visible: boolean
    opacities: number[]
    timer?: ReturnType<typeof setTimeout>
  }
  let pending: Fade | undefined

  function cancel() {
    clearTimeout(pending?.timer)
    pending = undefined
  }

  function finish({ visible, opacities }: Fade) {
    cancel()
    const samples = summarize([...opacities, view.opacity()])
    if (visible) view.onFadedIn(samples)
    else view.onFadedOut(samples)
  }

  const reached = (visible: boolean) => view.opacity() === (visible ? 1 : 0)

  function sampleEachFrame(fade: Fade) {
    view.onNextFrame(() => {
      if (pending !== fade) return
      fade.opacities.push(view.opacity())
      sampleEachFrame(fade)
    })
  }

  function fade(visible: boolean) {
    if (pending?.visible === visible) return
    cancel()
    const fade: Fade = { visible, opacities: [view.opacity()] }
    view.setVisible(visible)
    if (reached(visible)) finish(fade)
    else {
      const timeout = visible ? fadeInTimeoutMs : fadeOutTimeoutMs
      fade.timer = setTimeout(finish, timeout, fade)
      pending = fade
      sampleEachFrame(fade)
    }
  }

  return {
    fadeIn: () => fade(true),
    fadeOut: () => fade(false),
    transitionEnded() {
      if (pending && reached(pending.visible)) finish(pending)
    }
  }
}
