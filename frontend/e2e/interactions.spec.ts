import { expect, test } from '@playwright/test';
import { signIn } from './support';

// The interactions of UI 4.0: the security overview filters the findings below it, rows open on a
// click anywhere, the score trend, tooltips on hover and keyboard focus, and the notices.
test.beforeEach(async ({ page }) => signIn(page));

test('Start: een status en een categorie filteren de belangrijkste bevindingen', async ({ page }) => {
  const findings = page.locator('#top-findings');
  const attention = page.getByRole('button', { name: /^18\s*Aandacht/ });
  await attention.click();
  await expect(attention).toHaveAttribute('aria-pressed', 'true');
  await expect(findings.getByText('Gefilterd vanuit de beveiligingsstatus')).toBeVisible();
  // Every row shown is a finding that asks for attention, none that is not in order.
  await expect(findings.locator('tbody tr').first()).toContainText('Aandacht');
  await expect(findings.locator('tbody')).not.toContainText('Niet in orde');

  // A category narrows further; a second click on the status takes that part away again.
  await page.getByRole('button', { name: /^Identiteit\s*47/ }).click();
  await expect(findings.getByRole('button', { name: 'Filter Aandachtspunt · Identiteit weghalen' })).toBeVisible();
  await attention.click();
  await expect(findings.getByRole('button', { name: 'Filter Identiteit weghalen' })).toBeVisible();
  await findings.getByRole('button', { name: 'Filter Identiteit weghalen' }).click();
  await expect(findings.getByText('Open bevindingen, zwaarste eerst')).toBeVisible();
});

test('Start: een klik ergens op een rij opent de bevinding', async ({ page }) => {
  const row = page.locator('#top-findings tbody tr').first();
  const title = (await row.getByRole('button').textContent())?.trim() ?? '';
  // On the category under the title: not the button itself.
  await row.locator('td').nth(1).locator('span').last().click();
  const view = page.getByRole('region', { name: 'Assessments' });
  await expect(view).toBeVisible();
  await expect(view.getByText(title).first()).toBeVisible();
});

test('Start: het scoreverloop toont de laatste assessments', async ({ page }) => {
  await page.route('**/api/tenants/*/assessments', async (route) => {
    const response = await route.fetch();
    const body = (await response.json()) as { assessments: { id: string; finishedAt: string; summary: { score: number } }[] };
    const latest = body.assessments[0];
    // Older ones after the newest, newest first like the API: 1 dec, 1 nov, 1 okt.
    for (const [month, score] of [
      ['12', 50],
      ['11', 47],
      ['10', 41],
    ] as const) {
      body.assessments.push({
        ...latest,
        id: `2026-${month}-01_090000`,
        finishedAt: `2026-${month}-01T08:00:00Z`,
        summary: { ...latest.summary, score },
      });
    }
    await route.fulfill({ response, json: body });
  });
  await page.reload();
  const trend = page.getByRole('img', { name: /^Scoreverloop:/ });
  await expect(trend).toBeVisible();
  await expect(trend).toHaveAttribute('aria-label', /41, .*47, .*50, .*53$/);
  await expect(page.getByText('laatste 4 assessments')).toBeVisible();
});

test('tooltips verschijnen bij hover en bij toetsenbordfocus, en Escape sluit ze', async ({ page }) => {
  const toggle = page.getByRole('button', { name: 'Zijbalk inklappen' });
  await toggle.hover();
  await expect(page.getByRole('tooltip')).toHaveText('Zijbalk inklappen');
  await page.mouse.move(700, 600);
  await expect(page.getByRole('tooltip')).toHaveCount(0);

  // With the keyboard: Tab onto the button (the tip only repeats its name, so it is not a description).
  await toggle.focus();
  await page.keyboard.press('Shift+Tab');
  await page.keyboard.press('Tab');
  await expect(toggle).toBeFocused();
  await expect(page.getByRole('tooltip')).toHaveText('Zijbalk inklappen');
  await page.keyboard.press('Escape');
  await expect(page.getByRole('tooltip')).toHaveCount(0);
});

test('kopiëren meldt zich in de hoek, en de melding is te sluiten', async ({ page }) => {
  await page.context().grantPermissions(['clipboard-read', 'clipboard-write']);
  await page.getByRole('navigation', { name: 'Navigatie' }).getByRole('button', { name: 'Tenantbeheer' }).click();
  await page.getByRole('button', { name: 'Tenant-ID kopiëren' }).click();
  const notices = page.getByRole('status', { name: 'Meldingen' });
  await expect(notices).toContainText('Gekopieerd naar het klembord');
  await notices.getByRole('button', { name: 'Melding sluiten' }).click();
  await expect(notices).not.toContainText('Gekopieerd');
});
