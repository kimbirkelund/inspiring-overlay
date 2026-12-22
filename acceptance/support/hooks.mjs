import { After, Status, setDefaultTimeout } from '@cucumber/cucumber'

// The native helpers take seconds to start on Windows.
setDefaultTimeout(60_000)

After(async function ({ result }) {
  const hasFailed = result?.status === Status.FAILED
  try {
    if (hasFailed) {
      if (this.app) this.log(`app: ${JSON.stringify(this.app.events)}`)
      if (this.target) this.log(`target: ${JSON.stringify(this.target.events)}`)
    }
  } finally {
    await this.dispose({ ignoreProblems: hasFailed })
  }
})
