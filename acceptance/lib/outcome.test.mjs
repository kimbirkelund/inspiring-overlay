import { expect, test } from 'vitest'
import { describeProblems } from './outcome.mjs'

const clean = { wasKilled: false, ended: 0, events: [{ event: 'app.started' }] }
const missing = { event: 'permission.missing' }

test('an app that quit and logged no problem is fine', () => {
  expect(describeProblems(clean)).toEqual([])
})

test('an app that had to be killed is reported once', () => {
  expect(describeProblems({ ...clean, wasKilled: true, ended: 'SIGKILL' })).toEqual([
    'the app did not quit and had to be killed'
  ])
})

test('a crash is reported with its exit code or signal', () => {
  expect(describeProblems({ ...clean, ended: 101 })).toEqual(['the app ended with 101'])
  expect(describeProblems({ ...clean, ended: 'SIGSEGV' })).toEqual(['the app ended with SIGSEGV'])
})

test('a problem in the log is reported, unless the permission may be missing', () => {
  const error = { event: 'error', message: 'oops' }
  expect(describeProblems({ ...clean, events: [error] })[0]).toContain('oops')
  expect(describeProblems({ ...clean, events: [missing] })).toHaveLength(1)
  expect(describeProblems({ ...clean, events: [missing], allowMissingPermission: true })).toEqual(
    []
  )
})
