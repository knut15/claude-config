// Strict settings for the design matrix. Merge into the project's existing Playwright config.
import { defineConfig, devices } from '@playwright/test';

export default defineConfig({
  testDir: 'tests/design',
  forbidOnly: true,          // test.only fails the run
  retries: 0,                // a pass after retry is not a pass
  failOnFlakyTests: true,
  updateSnapshots: 'none',   // baselines change only by an explicit, reviewed --update-snapshots run
  reporter: [['list'], ['json', { outputFile: 'test-results/design-report.json' }]],
  expect: { toHaveScreenshot: { maxDiffPixels: 0 } },
  use: { baseURL: 'http://127.0.0.1:4173', ...devices['Desktop Chrome'] },
  // Start the built app; replace with the project's real preview/start command.
  webServer: { command: 'npm run preview -- --port 4173 --strictPort', url: 'http://127.0.0.1:4173', reuseExistingServer: !process.env.CI },
});
