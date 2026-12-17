import { randomBytes } from 'node:crypto';
import { defineConfig } from '@playwright/test';

// One token per test run; the workers inherit it through the environment.
process.env.JORSHELL_E2E_TOKEN ??= randomBytes(24).toString('hex');
const port = Number(process.env.JORSHELL_E2E_PORT ?? 18990);

/**
 * The core flows against the real JorShell server (tests/support/Start-JorE2EServer.ps1) on a fresh
 * seeded environment, in the installed Edge, the browser the JorShell window uses. Run
 * `npm run build` first: the server serves frontend/dist.
 */
export default defineConfig({
  testDir: 'e2e',
  // The tests share one server and its data.
  workers: 1,
  fullyParallel: false,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 1 : 0,
  reporter: process.env.CI ? [['list'], ['html', { open: 'never' }]] : 'list',
  use: {
    baseURL: `http://127.0.0.1:${port}`,
    channel: 'msedge',
    locale: 'nl-NL',
    timezoneId: 'Europe/Amsterdam',
    trace: 'retain-on-failure',
  },
  webServer: {
    command: `pwsh -NoLogo -NoProfile -NonInteractive -File ../tests/support/Start-JorE2EServer.ps1 -Port ${port} -Token ${process.env.JORSHELL_E2E_TOKEN}`,
    url: `http://127.0.0.1:${port}/api/health`,
    reuseExistingServer: false,
    timeout: 120_000,
  },
});
