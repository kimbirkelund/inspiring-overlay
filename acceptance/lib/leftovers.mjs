/** What a run left behind, given the lines it wrote about its processes and folders. */
export function findLeftovers(text) {
  const pids = new Set()
  const folders = new Set()
  for (const line of text.split('\n').slice(0, -1)) {
    const { started, ended, folder } = JSON.parse(line)
    if (started) pids.add(started)
    if (ended) pids.delete(ended)
    if (folder) folders.add(folder)
  }
  return { pids: [...pids], folders: [...folders] }
}
