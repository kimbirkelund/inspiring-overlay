import { invoke } from '@tauri-apps/api/core'
import { listen } from '@tauri-apps/api/event'
import { renderMarkdown } from './markdown'
import { createFader, createSizeReporter, fitScale } from './overlay'

const source = `# Inspiring Overlay

One slide of your own **markdown** notes.

- Write it
- See it again
`

const slide = document.querySelector<HTMLElement>('#slide')!
slide.innerHTML = renderMarkdown(source)

const fader = createFader({
  setVisible: (visible) => slide.classList.toggle('visible', visible),
  opacity: () => Number(getComputedStyle(slide).opacity),
  onNextFrame: (callback) => void requestAnimationFrame(callback),
  onFadedIn: (opacities) => void invoke('fade_in_done', { opacities }),
  onFadedOut: (opacities) => void invoke('fade_out_done', { opacities })
})
slide.addEventListener('transitionend', (event) => {
  if (event.target === slide && event.propertyName === 'opacity') fader.transitionEnded()
})

const reportSize = createSizeReporter((size) => void invoke('report_content_size', { ...size }))

// Layout sizes are unaffected by the scale transform.
const naturalSize = () => ({
  width: Math.max(slide.offsetWidth, slide.scrollWidth),
  height: Math.max(slide.offsetHeight, slide.scrollHeight)
})

function fit() {
  const viewport = { width: window.innerWidth, height: window.innerHeight }
  slide.style.transform = `scale(${fitScale(naturalSize(), viewport)})`
}

await Promise.all([
  listen('overlay:fade-in', () => fader.fadeIn()),
  listen('overlay:fade-out', () => fader.fadeOut())
])

function measure() {
  reportSize(naturalSize())
  fit()
}

new ResizeObserver(measure).observe(slide)
window.addEventListener('resize', fit)
measure()
