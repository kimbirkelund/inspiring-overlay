import { expect, test } from 'vitest'
import { assertWithinMaximumSize, isInBottomLeftCorner } from './placement.mjs'

const area = { x: 80, y: 25, width: 1600, height: 900 }

test('the bottom-left corner is that of the usable area', () => {
  expect(isInBottomLeftCorner({ x: 80, y: 725, width: 300, height: 200 }, area)).toBe(true)
  expect(isInBottomLeftCorner({ x: 81, y: 725, width: 300, height: 200 }, area)).toBe(false)
  expect(isInBottomLeftCorner({ x: 80, y: 726, width: 300, height: 200 }, area)).toBe(false)
  expect(isInBottomLeftCorner({ x: 80, y: 25, width: 300, height: 200 }, area)).toBe(false)
})

const within = (width, height, desktop) => () =>
  assertWithinMaximumSize({ x: 0, y: 0, width, height }, desktop)

test('the maximum is half the usable area', () => {
  const desktop = { screen: { height: 1000 }, usableArea: area }
  expect(within(800, 450, desktop)).not.toThrow()
  expect(within(801, 450, desktop)).toThrow('larger')
  expect(within(800, 451, desktop)).toThrow('larger')
  expect(within(0, 100, desktop)).toThrow('empty')
})

test('on a wide screen, the maximum width follows the full height of the screen', () => {
  const desktop = { screen: { height: 1440 }, usableArea: { width: 5120, height: 1400 } }
  expect(within(1280, 700, desktop)).not.toThrow()
  expect(within(1281, 700, desktop)).toThrow('larger')
})
