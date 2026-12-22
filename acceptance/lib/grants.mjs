const PANE = 'System Settings > Privacy & Security'

/** Says what to grant before the acceptance tier can run on macOS, or null if nothing is missing. */
export function describeMissingGrants({ accessibility, events }) {
  const inputMonitoring = !events.some(({ event }) => event === 'permission.missing')
  const missing = [
    !inputMonitoring && 'Input Monitoring (the app cannot see key presses without it)',
    !accessibility && 'Accessibility (the tests cannot send key presses and clicks without it)'
  ].filter(Boolean)
  if (missing.length === 0) return null
  return (
    `the terminal app you started this from lacks ${missing.join(' and ')}. ` +
    `Enable the terminal app, not Inspiring Overlay, under ${PANE}, then restart it.`
  )
}
