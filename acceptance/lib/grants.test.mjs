import { expect, test } from 'vitest'
import { describeMissingGrants } from './grants.mjs'

const started = { event: 'app.started' }
const missing = { event: 'permission.missing', permission: 'input_monitoring' }

test('nothing to say when both permissions are granted', () => {
  expect(describeMissingGrants({ accessibility: true, events: [started] })).toBeNull()
})

test('names only the permission that is missing, and who needs it', () => {
  const noKeys = describeMissingGrants({ accessibility: true, events: [started, missing] })
  expect(noKeys).toContain('Input Monitoring')
  expect(noKeys).not.toContain('Accessibility')
  expect(noKeys).toContain('terminal app')

  const noInput = describeMissingGrants({ accessibility: false, events: [started] })
  expect(noInput).toContain('Accessibility')
  expect(noInput).not.toContain('Input Monitoring')
})

test('names both when both are missing', () => {
  const both = describeMissingGrants({ accessibility: false, events: [started, missing] })
  expect(both).toContain('Input Monitoring')
  expect(both).toContain('Accessibility')
})
