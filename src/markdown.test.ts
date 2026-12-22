import { describe, expect, it } from 'vitest'
import { renderMarkdown } from './markdown'

describe('renderMarkdown', () => {
  it('renders markdown as HTML', () => {
    expect(renderMarkdown('# Title')).toBe('<h1>Title</h1>\n')
  })

  it('escapes raw HTML', () => {
    expect(renderMarkdown('<script>alert(1)</script>')).not.toContain('<script>')
  })
})
