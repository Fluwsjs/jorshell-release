import { expect, test } from '@playwright/test';
import { signIn } from './support';

// With every workspace flag off the navigation is exactly that of 0.26 (recorded before phase 1).
test('navigatie met alle werkruimtes uit is ongewijzigd', async ({ page }) => {
  await signIn(page);
  await expect(page.getByRole('navigation', { name: 'Navigatie' })).toMatchAriaSnapshot({ name: 'navigatie.aria.yml' });
});
