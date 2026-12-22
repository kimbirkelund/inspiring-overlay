import { expect, test } from 'vitest'
import { assertGradual, assertInterrupted, isWellTimed } from './fades.mjs'

test('a steady fade with several steps passes, also when neighbours repeat', () => {
  expect(() => assertGradual([0, 0, 0.2, 0.5, 0.5, 0.9, 1], 'rising')).not.toThrow()
  expect(() => assertGradual([0.6, 0.4, 0.2, 0.1, 0], 'falling')).not.toThrow()
})

test('a fade that turns back or runs the other way fails', () => {
  expect(() => assertGradual([0, 0.2, 0.6, 0.5, 0.9, 1], 'rising')).toThrow('steadily rising')
  expect(() => assertGradual([0, 0.2, 0.5, 0.9, 1], 'falling')).toThrow('steadily falling')
})

test('a jump fails', () => {
  expect(() => assertGradual([0, 1], 'rising')).toThrow('jumps')
  expect(() => assertGradual([1, 0.5, 0.5, 0.5, 0], 'falling')).toThrow('jumps')
  expect(() => assertGradual([0], 'falling')).toThrow('jumps')
})

test('an interrupted fade-in falls from where it was, give or take the frame it turns in', () => {
  expect(() => assertInterrupted([0.5, 0.45, 0.3, 0.1, 0.02, 0])).not.toThrow()
  expect(() => assertInterrupted([0.5, 0.56, 0.5, 0.3, 0.1, 0])).not.toThrow()
})

test('an interrupted fade-in that jumps first fails', () => {
  expect(() => assertInterrupted([0.82, 1, 0.9, 0.5, 0.2, 0])).toThrow('in time')
  expect(() => assertInterrupted([0.5, 1, 0.9, 0.5, 0.2, 0])).toThrow('fully visible')
  expect(() => assertInterrupted([0.5, 0.9, 0.6, 0.3, 0.1, 0])).toThrow('jumps when')
  expect(() => assertInterrupted([0.5, 0.1, 0.05, 0.02, 0.01, 0])).toThrow('jumps when')
  expect(() => assertInterrupted([0.5, 0.45, 0.6, 0.3, 0.1, 0])).toThrow('steadily')
  expect(() => assertInterrupted([0.5, 0.45, 0.3, 0.2, 0.1])).toThrow('transparent')
})

const during = { lead: 150, hasFadedIn: false, opacities: [0.5, 0.45, 0.2, 0] }

test('only a hide in the middle of the fade-in is well timed', () => {
  expect(isWellTimed(during)).toBe(true)
  expect(isWellTimed({ ...during, lead: 99 })).toBe(false)
  expect(isWellTimed({ ...during, opacities: [0] })).toBe(false)
  expect(isWellTimed({ ...during, opacities: [0.8, 0.75, 0.3, 0] })).toBe(false)
  expect(isWellTimed({ ...during, opacities: [0.137, 0.027, 0, 0] })).toBe(false)
  expect(isWellTimed({ lead: 450, hasFadedIn: true, opacities: [1, 0.5, 0] })).toBe(false)
})

test('a fade-in that completes although the key press came just before its end is bad timing', () => {
  expect(isWellTimed({ lead: 290, hasFadedIn: true, opacities: [1, 0.5, 0] })).toBe(false)
})

test('a jump or a missed key press during the fade-in is a failure, not bad timing', () => {
  expect(() => isWellTimed({ ...during, opacities: [1, 0.5, 0] })).toThrow('fully visible')
  expect(() => isWellTimed({ ...during, hasFadedIn: true })).toThrow('went on')
})

test('a badly timed hide still has to turn the fade around without a jump', () => {
  const failing = (opacities) => expect(() => isWellTimed({ ...during, lead: 60, opacities }))
  failing([0.2, 0.9, 0.5, 0.1, 0]).toThrow('jumps when')
  failing([0.82, 1, 0.9, 0.5, 0]).toThrow('fully visible')
  failing([0.9, 0.85, 0.95, 0.3, 0]).toThrow('steadily')
  failing([0.2, 0.15, 0.1]).toThrow('transparent')
})
