const PANE = 'System Settings > Privacy & Security'

const PURPOSES = {
  'Input Monitoring': 'the app cannot see key presses without it',
  Accessibility: 'the tests cannot send key presses and clicks without it'
}

/** The names of the permissions that are missing, given what the app logged about its own. */
export function listMissingGrants({ accessibility, events }) {
  const missing = []
  if (events.some(({ event }) => event === 'permission.missing')) missing.push('Input Monitoring')
  if (!accessibility) missing.push('Accessibility')
  return missing
}

/** Says what to grant before the acceptance tier can run on macOS, or null if nothing is missing. */
export function describeMissingGrants(grants) {
  const missing = listMissingGrants(grants).map((name) => `${name} (${PURPOSES[name]})`)
  if (missing.length === 0) return null
  return (
    `the terminal app you started this from lacks ${missing.join(' and ')}. ` +
    `Enable the terminal app, not Inspiring Overlay, under ${PANE}, then restart it.`
  )
}
