import { expect, test } from '@playwright/test';
import { signIn } from './support';

// Server with the flags toolbox and cases on (project 'werkruimtes').
test('werkruimtes verschijnen in de navigatie en openen hun scherm', async ({ page }) => {
  await signIn(page);
  const navigation = page.getByRole('navigation', { name: 'Navigatie' });
  const workspaces = navigation.getByRole('list', { name: 'Werkruimtes' });
  await expect(workspaces.getByRole('button')).toHaveText(['Toolbox', 'Dossiers']);

  await workspaces.getByRole('button', { name: 'Toolbox' }).click();
  await expect(page.getByRole('region', { name: 'Toolbox' }).getByRole('heading', { name: 'Netwerk' })).toBeVisible();
  await workspaces.getByRole('button', { name: 'Dossiers' }).click();
  await expect(page.getByRole('region', { name: 'Dossiers' })).toBeVisible();

  // The choice is kept: after a reload the workspace opens again.
  await page.reload();
  await expect(page.getByRole('region', { name: 'Dossiers' })).toBeVisible();
});

test('toolbox: een tool kiezen, invullen, het resultaat zien en kopiëren voor een ticket', async ({ page }) => {
  await page.context().grantPermissions(['clipboard-read', 'clipboard-write']);
  await signIn(page);
  await page.getByRole('list', { name: 'Werkruimtes' }).getByRole('button', { name: 'Toolbox' }).click();
  const toolbox = page.getByRole('region', { name: 'Toolbox' });

  await toolbox.getByRole('searchbox', { name: 'Zoek tools' }).fill('bereik');
  const favorite = toolbox.getByRole('button', { name: 'Bereikbaarheid als favoriet' });
  await favorite.click();
  await expect(favorite).toHaveAttribute('aria-pressed', 'true');
  await toolbox.getByRole('button', { name: /^Bereikbaarheid (?!als favoriet)/ }).click();
  await expect(toolbox.getByRole('heading', { name: 'Bereikbaarheid' })).toBeVisible();

  // The browser checks a target as the server does.
  const target = toolbox.getByRole('textbox', { name: /Doel/ });
  await target.fill('contoso.nl; calc');
  await toolbox.getByRole('button', { name: 'Starten' }).click();
  await expect(toolbox.getByText('Doel bevat spaties of ongeldige tekens.')).toBeVisible();

  await target.fill('Mail.Contoso.nl');
  await toolbox.getByRole('button', { name: 'Starten' }).click();
  const checks = toolbox.getByRole('list', { name: 'Checks' });
  await expect(checks).toContainText('mail.contoso.nl is bekend.');
  await expect(checks.getByText('Goed')).toBeVisible();

  await toolbox.getByRole('button', { name: 'Kopieer voor ticket' }).click();
  await expect(toolbox.getByRole('button', { name: 'Gekopieerd' })).toBeVisible();
  const text = await page.evaluate(() => navigator.clipboard.readText());
  expect(text).toContain('JorShell Toolbox: Bereikbaarheid');
  expect(text).toContain('Doel: mail.contoso.nl');
  expect(text).toContain('[Goed] mail.contoso.nl is bekend.');
  expect(text).not.toContain('"host"');

  // The target is remembered in this browser for the next time.
  await toolbox.getByRole('button', { name: 'Alle tools' }).click();
  await toolbox.getByRole('button', { name: /^Bereikbaarheid (?!als favoriet)/ }).click();
  await expect(toolbox.locator('datalist option')).toHaveAttribute('value', 'Mail.Contoso.nl');
});

test('toolbox: de Generators werken in de browser, zonder run op de server', async ({ page }) => {
  const posts: string[] = [];
  page.on('request', (request) => {
    if (request.method() === 'POST' && request.url().includes('/api/')) posts.push(request.url());
  });
  await signIn(page);
  await page.getByRole('list', { name: 'Werkruimtes' }).getByRole('button', { name: 'Toolbox' }).click();
  const toolbox = page.getByRole('region', { name: 'Toolbox' });
  await expect(toolbox.getByRole('heading', { name: 'Hulpmiddelen' })).toBeVisible();
  await toolbox.getByRole('button', { name: /^Generators (?!als favoriet)/ }).click();
  await expect(toolbox.getByRole('heading', { name: 'Generators' })).toBeVisible();

  const password = toolbox.getByRole('textbox', { name: 'Wachtwoord', exact: true });
  await expect(password).toHaveValue(/^.{20}$/);
  await toolbox.getByRole('spinbutton', { name: /Lengte/ }).fill('7');
  await expect(toolbox.getByText('De lengte is 8 tot 128 tekens.')).toBeVisible();

  await toolbox.getByRole('button', { name: 'Base64 decoderen' }).click();
  await toolbox.getByRole('textbox', { name: 'Invoer' }).fill('eyJhbGciOiJIUzI1NiJ9');
  await expect(toolbox.getByRole('textbox', { name: 'Uitvoer' })).toHaveValue('{"alg":"HS256"}');

  await toolbox.getByRole('textbox', { name: 'Tijd', exact: true }).fill('133444736000000000');
  await expect(toolbox.getByRole('textbox', { name: 'UTC (ISO 8601)' })).toHaveValue('2023-11-14T22:13:20.000Z');

  await toolbox.getByRole('button', { name: 'Alle tools' }).click();
  await expect(toolbox.getByRole('button', { name: /^Generators (?!als favoriet)/ })).toBeFocused();
  expect(posts).toEqual([]);
});
