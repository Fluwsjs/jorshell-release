import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { expect, test, type Page } from '@playwright/test';
import { environment, signIn } from './support';

// Typed input survives leaving the screen: action forms, role templates and the tenant form.
test.beforeEach(async ({ page }) => signIn(page));

const go = (page: Page, name: string) => page.getByRole('navigation', { name: 'Navigatie' }).getByRole('button', { name }).click();

// Not the star next to it, which has the name of the action too.
const openAction = (page: Page, name: string) =>
  page
    .getByRole('region', { name: 'Acties', exact: true })
    .getByRole('button', { name: new RegExp(`^${name}(?!.*favorieten)`) })
    .click();

test('een actieformulier houdt zijn invoer bij een ander scherm, een andere actie en een andere tenant', async ({ page }) => {
  const details = page.getByRole('complementary', { name: 'Actiedetails' });
  const firstName = details.locator('#param-FirstName');
  const manager = details.locator('#param-Manager');
  await go(page, 'Alle acties');
  await openAction(page, 'Onboarding nieuwe medewerker');
  await expect(details.getByRole('button', { name: 'Velden leegmaken' })).toHaveCount(0);
  await firstName.fill('Piet');
  await manager.fill('jan@contoso.example');

  await go(page, 'Start');
  await go(page, 'Alle acties');
  await expect(firstName).toHaveValue('Piet');

  await openAction(page, 'Bestanden wissen');
  await expect(details.getByRole('heading', { name: 'Bestanden wissen' })).toBeVisible();
  await openAction(page, 'Onboarding nieuwe medewerker');
  await expect(firstName).toHaveValue('Piet');
  await expect(manager).toHaveValue('jan@contoso.example');

  // Another tenant has its own, empty form.
  const switchTo = async (name: RegExp) => {
    await page.getByRole('button', { name: /^Actieve tenant:/ }).click();
    await page.getByRole('option', { name }).click();
  };
  await switchTo(/Fabrikam/);
  await expect(firstName).toHaveValue('');
  await switchTo(/Contoso/);
  await expect(firstName).toHaveValue('Piet');

  await details.getByRole('button', { name: 'Velden leegmaken' }).click();
  await expect(firstName).toHaveValue('');
  await expect(manager).toHaveValue('');
  await go(page, 'Start');
  await go(page, 'Alle acties');
  await expect(firstName).toHaveValue('');
});

test('na uitvoeren begint een wijziging de volgende keer leeg', async ({ page }) => {
  const box = path.join(environment, 'box');
  writeFileSync(path.join(box, 'e2e-draft.txt'), 'x');
  const names = page.getByLabel('Namen');
  await go(page, 'Alle acties');
  await openAction(page, 'Bestanden wissen');
  await names.fill('e2e-draft.txt');
  await page.getByLabel('Map').fill(box);
  await page.getByRole('button', { name: 'Bekijk wat er verandert' }).click();
  await expect(page.getByText(/Preview klaar: 1 wijziging/)).toBeVisible();
  await page.getByPlaceholder('Contoso (test)').fill('Contoso (test)');
  await page
    .getByRole('button', { name: /uitvoeren/i })
    .last()
    .click();
  await expect(page.getByPlaceholder('Contoso (test)')).toHaveCount(0);
  await go(page, 'Start');
  await go(page, 'Alle acties');
  await expect(names).toHaveValue('');
});

test('functieprofielen houden niet-opgeslagen wijzigingen, tot je ze ongedaan maakt', async ({ page }) => {
  await go(page, 'Functieprofielen');
  const department = page.getByLabel('Afdeling', { exact: true });
  const before = await department.inputValue();
  await department.fill('Proefafdeling');
  await go(page, 'Start');
  await go(page, 'Functieprofielen');
  await expect(department).toHaveValue('Proefafdeling');
  await expect(page.getByText('Niet opgeslagen', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Wijzigingen ongedaan maken' }).click();
  await expect(department).toHaveValue(before);
  await go(page, 'Start');
  await go(page, 'Functieprofielen');
  await expect(department).toHaveValue(before);
});

test('het tenantformulier houdt zijn invoer, tot je annuleert', async ({ page }) => {
  await go(page, 'Tenantbeheer');
  const main = page.locator('main');
  const name = main.locator('#displayName');
  await main.getByRole('button', { name: 'Tenant toevoegen' }).first().click();
  await name.fill('Nieuwe klant');
  await go(page, 'Start');
  await go(page, 'Tenantbeheer');
  await main.getByRole('button', { name: 'Tenant toevoegen' }).first().click();
  await expect(name).toHaveValue('Nieuwe klant');
  await expect(main.locator('#id')).toHaveValue('nieuwe-klant');
  await main.getByRole('button', { name: 'Annuleren' }).click();
  await main.getByRole('button', { name: 'Tenant toevoegen' }).first().click();
  await expect(name).toHaveValue('');
});
