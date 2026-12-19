import { expect, test, type Page, type Route } from '@playwright/test';
import { signIn } from './support';

// The morning check with the fixture action of the test environment (five fixed signals).
// contoso-test gets a fake sign-in; fabrikam-test stays signed out.
async function fakeSession(page: Page, only?: string) {
  const now = new Date().toISOString();
  await page.route('**/api/tenants', async (route: Route) => {
    if (route.request().method() !== 'GET') return route.fallback();
    const response = await route.fetch();
    const body = (await response.json()) as { tenants: Record<string, unknown>[] };
    if (only) body.tenants = body.tenants.filter((tenant) => tenant.id === only);
    for (const tenant of body.tenants) {
      if (tenant.id !== 'contoso-test') continue;
      tenant.session = {
        tenant: tenant.id,
        state: 'signed-in',
        account: 'anna@contoso.example',
        access: 'read',
        services: ['graph', 'exchange'],
        signedInAt: now,
        startedAt: now,
        expiresOn: new Date(Date.now() + 3_600_000).toISOString(),
      };
    }
    await route.fulfill({ response, json: body });
  });
}

test('ochtendcheck in Alle tenants: uitvoeren, signalen, openklappen, kopiëren en doorklikken', async ({ page }) => {
  await signIn(page);
  await page.context().grantPermissions(['clipboard-read', 'clipboard-write']);
  await fakeSession(page);
  await page.reload();
  await page.getByRole('navigation', { name: 'Navigatie' }).getByRole('button', { name: 'Alle tenants' }).click();
  const block = page.getByRole('region', { name: 'Ochtendcheck' });
  await expect(block).toBeVisible();

  await block.getByRole('button', { name: 'Ochtendcheck uitvoeren' }).click();
  const forwarding = block.getByRole('button', { name: /^Doorsturen naar buiten: 1, niet in orde$/ });
  await expect(forwarding).toBeVisible({ timeout: 30_000 });
  await expect(block.getByRole('button', { name: /^Risicovolle gebruikers: niet gecontroleerd/ })).toBeVisible();
  await expect(block.getByRole('button', { name: /^Verloopt binnenkort: 0, in orde$/ })).toBeVisible();
  await expect(block.getByRole('button', { name: /^Licenties: 0, in orde$/ })).toBeVisible();
  // The tenant that is not signed in is not checked and can sign in from here.
  const fabrikam = block.getByRole('listitem').filter({ hasText: 'Fabrikam (test)' });
  await expect(fabrikam.getByText(/^Niet gecontroleerd/)).toBeVisible();
  await expect(fabrikam.getByRole('button', { name: 'Aanmelden' })).toBeVisible();

  const devices = block.getByRole('button', { name: /^Niet compliant: 51, aandacht$/ });
  await devices.click();
  await expect(devices).toHaveAttribute('aria-expanded', 'true');
  await expect(block.getByText('en 1 meer')).toBeVisible();

  await block.getByRole('button', { name: 'Kopieer als rapport' }).click();
  const text = await page.evaluate(() => navigator.clipboard.readText());
  expect(text).toContain('Contoso (test)');
  expect(text).toContain('Fabrikam (test): niet gecontroleerd');

  await forwarding.click();
  await block.getByRole('button', { name: /Piet \(piet@contoso\.example\) stuurt door/ }).click();
  await expect(page.getByRole('region', { name: 'Gebruiker 360°' })).toBeVisible();
});

test('ochtendcheck staat op Start bij één tenant, en niet bij twee', async ({ page }) => {
  await signIn(page);
  await expect(page.getByRole('region', { name: 'Ochtendcheck' })).toHaveCount(0);
  await fakeSession(page, 'contoso-test');
  await page.reload();
  await expect(page.getByRole('region', { name: 'Ochtendcheck' })).toBeVisible();
});
