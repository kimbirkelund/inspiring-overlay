import { expect, test } from 'vitest'
import { findLeftovers } from './leftovers.mjs'

const text = (...notes) => notes.map((note) => `${JSON.stringify(note)}\n`).join('')

test('processes that have ended are not left over', () => {
  const notes = text({ started: 1 }, { started: 2 }, { ended: 1 }, { folder: '/tmp/a' })
  expect(findLeftovers(notes)).toEqual({ pids: [2], folders: ['/tmp/a'] })
})

test('a process id that is used again counts again', () => {
  const notes = text({ started: 1 }, { ended: 1 }, { started: 1 })
  expect(findLeftovers(notes).pids).toEqual([1])
})

test('a line cut off by the end of the run is ignored', () => {
  expect(findLeftovers(`${text({ started: 1 })}{"ended":`)).toEqual({ pids: [1], folders: [] })
})

test('a run that wrote nothing left nothing', () => {
  expect(findLeftovers('')).toEqual({ pids: [], folders: [] })
})
