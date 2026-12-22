import { expect, test } from 'vitest'
import { EventLog, findProblem } from './events.mjs'

function logOf(...events) {
  const log = new EventLog()
  for (const event of events) log.append(Buffer.from(`${JSON.stringify(event)}\n`))
  return log
}

test('a line counts once it is complete, even when split inside a character', () => {
  const log = new EventLog()
  const bytes = Buffer.from('{"event":"error","message":"\u00e6"}\n')
  const middle = bytes.indexOf(0xc3) + 1

  log.append(bytes.subarray(0, middle))
  log.append(bytes.subarray(middle, -1))
  expect(log.events).toEqual([])

  log.append(bytes.subarray(-1))
  expect(log.events).toEqual([{ event: 'error', message: '\u00e6' }])
})

test('a chunk can hold several lines, with Windows line ends and blank lines', () => {
  const log = new EventLog()
  log.append(Buffer.from('{"event":"a"}\r\n\r\n{"event":"b"}\r\n'))
  expect(log.events).toEqual([{ event: 'a' }, { event: 'b' }])
})

test('a line that is not JSON is reported with its text', () => {
  expect(() => new EventLog().append(Buffer.from('oops\n'))).toThrow('oops')
})

test('find returns the first event that matches', () => {
  const log = logOf({ event: 'key', key: 'a' }, { event: 'click' }, { event: 'key', key: 'shift' })

  expect(log.find('key')).toBe(log.events[0])
  expect(log.find('key', { where: ({ key }) => key === 'shift' })).toBe(log.events[2])
  expect(log.find('ready')).toBeUndefined()
})

test('find can start after an earlier event, even an equal one', () => {
  const log = logOf({ event: 'shown' }, { event: 'hidden' }, { event: 'shown' })
  const [first, , second] = log.events

  expect(log.find('shown', { after: first })).toBe(second)
  expect(log.find('shown', { after: second })).toBeUndefined()
  expect(() => log.find('shown', { after: { event: 'shown' } })).toThrow('after')
})

test('errors and missing permissions are problems, unless the permission may be missing', () => {
  const started = { event: 'app.started' }
  const missing = { event: 'permission.missing' }
  const error = { event: 'error' }

  expect(findProblem([started])).toBeUndefined()
  expect(findProblem([started, missing])).toBe(missing)
  expect(findProblem([started, missing], { allowMissingPermission: true })).toBeUndefined()
  expect(findProblem([missing, error], { allowMissingPermission: true })).toBe(error)
})
