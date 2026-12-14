import { defineConfig } from '@playwright/test'

// Browser checks against a local server on a throwaway database (e2e/serve.ts). Run `pnpm build` first.
// One worker, in order: the checks share the database and the signed-in page.
export default defineConfig({
  testDir: 'e2e',
  timeout: 60_000,
  workers: 1,
  use: { baseURL: 'http://localhost:18799', browserName: 'chromium', viewport: { width: 1280, height: 820 } },
  webServer: { command: 'node e2e/serve.ts', url: 'http://localhost:18799/api/auth/session', timeout: 120_000, reuseExistingServer: false },
})
