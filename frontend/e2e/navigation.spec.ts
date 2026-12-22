import { expect, test } from '@playwright/test';
import { signIn } from './support';

// With every workspace flag off the navigation is exactly that of 0.26 (recorded before phase 1).
test('navigatie met alle werkruimtes uit is ongewijzigd', async ({ page }) => {
  await signIn(page);
  await expect(page.getByRole('navigation', { name: 'Navigatie' })).toMatchAriaSnapshot({ name: 'navigatie.aria.yml' });
});

test('Naar inhoud: de eerste Tab-stop slaat het menu over', async ({ page }) => {
  await signIn(page);
  await page.keyboard.press('Tab');
  await expect(page.getByRole('link', { name: 'Naar inhoud' })).toBeFocused();
  await page.keyboard.press('Enter');
  await page.keyboard.press('Tab');
  await expect(page.getByRole('main').locator(':focus')).toHaveCount(1);
});
