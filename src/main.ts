import { renderMarkdown } from './markdown'

const source = `# Inspiring Overlay

One slide of your own **markdown** notes.

- Write it
- See it again
`

document.querySelector('#slide')!.innerHTML = renderMarkdown(source)
