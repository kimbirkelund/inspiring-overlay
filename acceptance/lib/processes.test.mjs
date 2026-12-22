import { expect, test, vi } from 'vitest'
import { endWithin, eventually } from './processes.mjs'

function fakeProcess() {
  const child = { kill: vi.fn(() => child.end()) }
  child.ended = new Promise((resolve) => (child.end = resolve))
  return child
}

test('a process that ends in time is not killed', async () => {
  const child = fakeProcess()
  child.end()
  expect(await endWithin(child, 1_000)).toBe(true)
  expect(child.kill).not.toHaveBeenCalled()
})

test('a process that does not end in time is killed', async () => {
  const child = fakeProcess()
  expect(await endWithin(child, 1)).toBe(false)
  expect(child.kill).toHaveBeenCalledWith('SIGKILL')
})

test('eventually returns the first truthy result', async () => {
  const results = [undefined, false, 'found', 'later']
  expect(await eventually(() => results.shift(), { orElse: () => 'nothing' })).toBe('found')
})

test('eventually fails with the description once the time is up', async () => {
  const waiting = eventually(() => false, { timeout: 1, orElse: () => 'nothing came' })
  await expect(waiting).rejects.toThrow('nothing came within 1 ms')
})

test('eventually passes on an error at once', async () => {
  const check = vi.fn(() => {
    throw new Error('broken')
  })
  await expect(eventually(check, { orElse: () => 'nothing' })).rejects.toThrow('broken')
  expect(check).toHaveBeenCalledTimes(1)
})
