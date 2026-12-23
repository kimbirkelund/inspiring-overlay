import { expect, test } from 'vitest'
import { toolCommand } from './tools.mjs'

const folder = '/repo/'

test('macOS runs the compiled helper', () => {
  expect(toolCommand('input', ['click', 1, -2.5], { platform: 'darwin', folder })).toEqual([
    '/repo/build/tools/input',
    ['click', '1', '-2.5']
  ])
})

test('Windows runs the script', () => {
  const [file, args] = toolCommand('probe', [42], { platform: 'win32', folder })
  expect(file).toBe('pwsh')
  expect(args.slice(-3)).toEqual(['-File', '/repo/acceptance/tools/windows/Probe.ps1', '42'])
})

test('other systems have no helpers', () => {
  expect(() => toolCommand('probe', [42], { platform: 'linux', folder })).toThrow('linux')
})
