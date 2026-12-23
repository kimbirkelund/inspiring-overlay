import { StringDecoder } from 'node:string_decoder'

/** Collects events, one JSON object per line, from output that arrives in arbitrary chunks. */
export class EventLog {
  events = []
  #decoder = new StringDecoder('utf8')
  #partialLine = ''

  append(chunk) {
    const lines = (this.#partialLine + this.#decoder.write(chunk)).split('\n')
    this.#partialLine = lines.pop()
    for (const line of lines.filter((line) => line.trim())) this.events.push(parse(line))
  }

  /** The first event of this name, after the event `after` if given, that `where` accepts. */
  find(name, { after, where = () => true } = {}) {
    const previous = after ? this.events.indexOf(after) : -1
    if (after && previous < 0) throw new Error('`after` is not an event of this log')
    return this.events.slice(previous + 1).find((event) => event.event === name && where(event))
  }
}

/** An event that means the app does not work as it should. */
export function findProblem(events, { allowMissingPermission = false } = {}) {
  return events.find(
    ({ event }) => event === 'error' || (event === 'permission.missing' && !allowMissingPermission)
  )
}

function parse(line) {
  try {
    return JSON.parse(line)
  } catch {
    throw new Error(`not a JSON line: ${line}`)
  }
}
