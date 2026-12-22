import { defineConfig } from 'vitest/config'

export default defineConfig({
  clearScreen: false,
  build: {
    outDir: 'build/web',
    emptyOutDir: true
  },
  test: {
    include: ['src/**/*.test.ts', 'acceptance/lib/**/*.test.mjs']
  }
})
