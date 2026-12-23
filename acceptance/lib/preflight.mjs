// Prints what to grant before the acceptance tier can run, or nothing when it can. macOS only.
import { findMissingGrants } from './permissions.mjs'

const missing = await findMissingGrants()
if (missing) console.log(missing)
