import { expect, test } from '@playwright/test';
import { signIn } from './support';

// The opening (components/Intro.tsx): once per window, skippable, never with less motion.
const greeting = /^Goede(morgen|middag|navond), /;
const introGreeting = (page: import('@playwright/test').Page) => page.locator('.intro-greeting');

test('de opening speelt één keer: groet, logo naar de zijbalk, daarna de app', async ({ page }) => {
  await page.goto(`/auth?token=${process.env.JORSHELL_E2E_TOKEN}`);
  await expect(introGreeting(page)).toHaveText(greeting);
  await expect(page.getByRole('heading', { name: 'Start', exact: true })).toBeVisible();
  await expect(introGreeting(page)).toHaveCount(0, { timeout: 5000 });
  await expect(page.getByRole('button', { name: 'JorShell, naar Start' })).toBeVisible();

  // A reload of the same window does not play it again.
  await page.reload();
  await expect(page.getByRole('heading', { name: 'Start', exact: true })).toBeVisible();
  await expect(page.locator('.intro-logo')).toHaveCount(0);
});

test('Esc slaat de opening over', async ({ page }) => {
  await page.goto(`/auth?token=${process.env.JORSHELL_E2E_TOKEN}`);
  await expect(page.locator('.intro-logo')).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(page.getByRole('heading', { name: 'Start', exact: true })).toBeVisible();
  await expect(page.locator('.intro-logo')).toHaveCount(0, { timeout: 1500 });
});

test('zonder opening bij minder beweging', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await signIn(page, { intro: true });
  await expect(page.locator('.intro-logo')).toHaveCount(0);
});
