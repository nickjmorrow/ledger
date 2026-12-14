import { defineConfig } from 'vitest/config'

// Server tests seed a throwaway database through this checkout's release `ledger` (scripts/check builds it).
// Client test files start with `// @vitest-environment jsdom`.
export default defineConfig({
  test: { globals: true, testTimeout: 30_000, hookTimeout: 60_000, include: ['src/**/*.test.ts', 'src/**/*.test.tsx'] },
})
