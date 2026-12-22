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

export function createFader(view: {
  setVisible(visible: boolean): void
  isOpaque(): boolean
  isTransparent(): boolean
  onFadedIn(): void
  onFadedOut(): void
}) {
  let pending: { visible: boolean; timer: ReturnType<typeof setTimeout> } | undefined

  function cancel() {
    clearTimeout(pending?.timer)
    pending = undefined
  }

  function finish(visible: boolean) {
    cancel()
    if (visible) view.onFadedIn()
    else view.onFadedOut()
  }

  const reached = (visible: boolean) => (visible ? view.isOpaque() : view.isTransparent())

  function fade(visible: boolean) {
    if (pending?.visible === visible) return
    cancel()
    view.setVisible(visible)
    if (reached(visible)) finish(visible)
    else {
      const timeout = visible ? fadeInTimeoutMs : fadeOutTimeoutMs
      pending = { visible, timer: setTimeout(finish, timeout, visible) }
    }
  }

  return {
    fadeIn: () => fade(true),
    fadeOut: () => fade(false),
    transitionEnded() {
      if (pending && reached(pending.visible)) finish(pending.visible)
    }
  }
}
