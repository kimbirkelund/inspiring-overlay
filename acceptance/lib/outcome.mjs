import { findProblem } from './events.mjs'

/** What went wrong in an app that has been stopped: `ended` is its exit code or signal. */
export function describeProblems({ wasKilled, ended, events, allowMissingPermission }) {
  const problem = findProblem(events, { allowMissingPermission })
  return [
    wasKilled && 'the app did not quit and had to be killed',
    !wasKilled && ended !== 0 && `the app ended with ${ended}`,
    problem && `the app reports a problem: ${JSON.stringify(problem)}`
  ].filter(Boolean)
}
