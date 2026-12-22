import { expect, test } from 'vitest'
import { requireSafeInput } from './input.mjs'

const frame = { x: -10, y: 20, width: 100, height: 50 }
const at = (x, y) => () => requireSafeInput({ isReady: true, frame, point: { x, y } })

test('nothing is sent before the target is ready', () => {
  expect(() => requireSafeInput({ isReady: false })).toThrow('before the target is ready')
  expect(() => requireSafeInput({ isReady: false, frame, point: { x: 0, y: 30 } })).toThrow('ready')
})

test('a key needs no point', () => {
  expect(() => requireSafeInput({ isReady: true, frame })).not.toThrow()
})

test('the first and last points inside the frame are accepted', () => {
  expect(at(-10, 20)).not.toThrow()
  expect(at(89.9, 69.9)).not.toThrow()
})

test('points beyond any edge are refused', () => {
  for (const [x, y] of [
    [-10.1, 30],
    [90, 30],
    [0, 19.9],
    [0, 70]
  ]) {
    expect(at(x, y)).toThrow('outside the target')
  }
})

test('a point that is not a number is refused', () => {
  expect(at(undefined, 30)).toThrow('outside the target')
  expect(at(0, NaN)).toThrow('outside the target')
})
