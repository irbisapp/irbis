import { defineConfig } from '@playwright/test'
export default defineConfig({ testDir: 'tests/e2e', timeout: 40_000, expect: { timeout: 8_000 }, use: { actionTimeout: 8_000 }, fullyParallel: true, workers: 6, reporter: 'line', outputDir: 'test-results' })
