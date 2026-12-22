import { closeSync, openSync, readSync, writeSync } from 'node:fs'

const [consoleInput, consoleOutput] =
  process.platform === 'win32' ? ['\\\\.\\CONIN$', '\\\\.\\CONOUT$'] : ['/dev/tty', '/dev/tty']

/** Shows a message to the human at the terminal. */
export function tellOperator(message) {
  const output = openSync(consoleOutput, 'r+')
  try {
    writeSync(output, `\n>>> ${message}\n`)
  } finally {
    closeSync(output)
  }
}

/** Shows a message, blocks until the human presses Enter, and returns what they typed. */
export function askOperator(message) {
  tellOperator(message)
  // Read directly, because cucumber detaches process.stdin.
  const input = openSync(consoleInput, 'r+')
  const buffer = Buffer.alloc(1024)
  let typed = ''
  try {
    for (;;) {
      const length = readSync(input, buffer)
      if (length === 0) throw new Error('the terminal has no more input')
      typed += buffer.toString('utf8', 0, length)
      if (typed.includes('\n')) return typed.trim()
    }
  } finally {
    closeSync(input)
  }
}
