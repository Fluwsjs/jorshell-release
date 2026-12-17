import { expect, test } from '@playwright/test';
import { signIn } from './support';

// Server with the flags toolbox and cases on (project 'werkruimtes').
test('werkruimtes verschijnen in de navigatie en openen hun scherm', async ({ page }) => {
  await signIn(page);
  const navigation = page.getByRole('navigation', { name: 'Navigatie' });
  const workspaces = navigation.getByRole('list', { name: 'Werkruimtes' });
  await expect(workspaces.getByRole('button')).toHaveText(['Toolbox', 'Dossiers']);

  await workspaces.getByRole('button', { name: 'Toolbox' }).click();
  await expect(page.getByRole('region', { name: 'Toolbox' })).toContainText('komt in een volgende versie');
  await workspaces.getByRole('button', { name: 'Dossiers' }).click();
  await expect(page.getByRole('region', { name: 'Dossiers' })).toBeVisible();

  // The choice is kept: after a reload the workspace opens again.
  await page.reload();
  await expect(page.getByRole('region', { name: 'Dossiers' })).toBeVisible();
});
