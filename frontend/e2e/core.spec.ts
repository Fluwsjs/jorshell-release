import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { expect, test, type Page, type Route } from '@playwright/test';
import { environment, expectContract, expectEventContract, repoRoot, signIn } from './support';

const tenantButton = (page: Page, name: string) => page.getByRole('button', { name: new RegExp(`^Actieve tenant: ${name}`) });

async function openAction(page: Page, name: string) {
  await page.getByRole('navigation', { name: 'Navigatie' }).getByRole('button', { name: 'Alle acties' }).click();
  await page.getByRole('region', { name: 'Acties' }).getByText(name, { exact: true }).click();
}

test.beforeEach(async ({ page }) => {
  await signIn(page);
});

test('tenant kiezen: wisselen, Start toont de tenant, de keuze blijft na herladen', async ({ page }) => {
  await tenantButton(page, 'Contoso \\(test\\)').click();
  await page
    .getByRole('listbox', { name: 'Tenants' })
    .getByRole('option', { name: /Fabrikam \(test\)/ })
    .click();
  await expect(tenantButton(page, 'Fabrikam \\(test\\)')).toBeVisible();
  const start = page.getByRole('region', { name: 'Start' });
  await expect(start.getByText('fabrikam.example')).toBeVisible();
  await page.reload();
  await expect(tenantButton(page, 'Fabrikam \\(test\\)')).toBeVisible();
});

test('leesactie en export: live log, tabel met 3 rijen, CSV met de juiste inhoud', async ({ page }) => {
  await openAction(page, 'Test test.demo.rows');
  await page.getByRole('button', { name: 'Uitvoeren', exact: true }).click();
  const result = page.getByRole('region', { name: 'Resultaat en log' });
  // The run starts its own pwsh process; on a CI runner that alone can take longer than the default 5 s.
  await expect(result.getByRole('cell', { name: 'Rij 3', exact: true })).toBeVisible({ timeout: 30_000 });
  await expect(result.getByRole('row')).toHaveCount(4);
  await result.getByRole('tab', { name: /^Log/ }).click();
  await expect(result.getByText('Test test.demo.rows voor Contoso (test) (contoso.example).', { exact: true })).toBeVisible();
  await result.getByRole('tab', { name: /^Resultaat/ }).click();

  const download = page.waitForEvent('download');
  await result.getByRole('button', { name: 'CSV', exact: true }).click();
  const file = await download;
  expect(file.suggestedFilename()).toMatch(/\.csv$/);
  const csv = readFileSync(await file.path(), 'utf8').replace(/^\uFEFF/, '');
  const lines = csv.trim().split(/\r?\n/);
  expect(lines).toHaveLength(4);
  expect(lines[0]).toMatch(/Name.*Number/);
  expect(lines.slice(1).join('\n')).toContain('Rij 3');
});

test('wijzigende actie: preview, tenantnaam typen, uitvoeren, en het auditlog', async ({ page }) => {
  const box = path.join(environment, 'box');
  await openAction(page, 'Bestanden wissen');
  await page.getByLabel('Namen').fill('e2e-a.txt,e2e-b.txt');
  await page.getByLabel('Map').fill(box);
  await page.getByRole('button', { name: 'Bekijk wat er verandert' }).click();
  await expect(page.getByText(/Preview klaar: 2 wijzigingen gepland/)).toBeVisible();
  expect(existsSync(path.join(box, 'e2e-a.txt'))).toBe(false);

  const execute = page.getByRole('button', { name: 'Definitief uitvoeren (2 wijzigingen)' });
  await expect(execute).toBeDisabled();
  await page.getByLabel('Typ Contoso (test) om te bevestigen').fill('Contoso (test)');
  await execute.click();
  await expect.poll(() => existsSync(path.join(box, 'e2e-b.txt'))).toBe(true);
  expect(existsSync(path.join(box, 'e2e-a.txt'))).toBe(true);

  // The run writes its audit record when it ends, just after the files change: wait for it. In the
  // full suite the run process can take longer than the default 5 s to end.
  const wipes = async () => {
    const audit = await page.request.get('/api/audit?tenant=contoso-test');
    expect(audit.ok()).toBe(true);
    return ((await audit.json()) as { entries: { action: string; whatIf: boolean; result: string }[] }).entries.filter(
      (entry) => entry.action === 'test.files.wipe',
    );
  };
  await expect
    .poll(async () => (await wipes()).filter((entry) => !entry.whatIf && entry.result === 'Success').length, { timeout: 20_000 })
    .toBe(1);
  expect((await wipes()).filter((entry) => entry.whatIf)).toHaveLength(1);
});

test('assessment openen: score, belangrijkste bevindingen, een bevinding openen', async ({ page }) => {
  const assessment = JSON.parse(
    readFileSync(
      path.join(repoRoot, 'tests', 'fixtures', '0.26', 'data', 'contoso-test', 'assessments', '2026-12-13_154453', 'assessment.json'),
      'utf8',
    ).replace(/^\uFEFF/, ''),
  ) as { summary: { score: number }; findings: { title: string; recommendation: string }[] };
  await page.getByRole('navigation', { name: 'Navigatie' }).getByRole('button', { name: 'Assessments' }).click();
  const view = page.getByRole('region', { name: 'Assessments' });
  await expect(view.getByRole('img', { name: `Totaalscore: ${assessment.summary.score} van 100` })).toBeVisible();
  // The PDF comes first among the reports.
  await view.getByRole('button', { name: 'Exporteren' }).click();
  await expect(view.getByRole('menuitem')).toHaveText(['PDF', 'HTML', 'Excel', 'JSON']);
  await page.keyboard.press('Escape');
  const first = view.getByRole('heading', { name: "Top 10 risico's" }).locator('..').getByRole('button').first();
  const title = await first.locator('span.truncate').first().innerText();
  await first.click();
  const finding = assessment.findings.find((item) => item.title === title);
  expect(finding, `bevinding '${title}' staat in het assessment`).toBeDefined();
  await expect(view.getByText(finding!.recommendation).first()).toBeVisible();
});

test('assessment verwijderen: het nieuwste volledige blijft, een ouder kan weg', async ({ page }) => {
  const view = page.getByRole('region', { name: 'Assessments' });
  await page.getByRole('navigation', { name: 'Navigatie' }).getByRole('button', { name: 'Assessments' }).click();
  // The only assessment of the fixture is the newest complete one: the dialog explains, nothing is removed.
  await view.getByRole('button', { name: 'Verwijderen' }).click();
  await expect(page.getByRole('dialog', { name: 'Dit assessment blijft bewaard' })).toBeVisible();
  await page.getByRole('dialog').getByRole('button', { name: 'Begrepen' }).click();
  await expect(page.getByRole('dialog')).toHaveCount(0);

  // An older copy in the list (mocked), which may go.
  const older = '2026-12-01_090000';
  const removed: string[] = [];
  await page.route('**/api/tenants/*/assessments', async (route) => {
    const response = await route.fetch();
    const body = (await response.json()) as { assessments: { id: string; startedAt: string }[] };
    body.assessments.push({ ...body.assessments[0], id: older, startedAt: '2026-12-01T08:00:00Z' });
    await route.fulfill({ response, json: body });
  });
  await page.route(`**/api/tenants/*/assessments/${older}`, async (route) => {
    if (route.request().method() === 'DELETE') {
      removed.push(older);
      await route.fulfill({ status: 204 });
      return;
    }
    const response = await route.fetch({ url: route.request().url().replace(older, '2026-12-13_154453') });
    const body = (await response.json()) as { id: string; startedAt: string };
    await route.fulfill({ response, json: { ...body, id: older, startedAt: '2026-12-01T08:00:00Z' } });
  });
  await view.getByRole('button', { name: 'Vernieuwen' }).click();
  await view.getByRole('button', { name: /1 dec 2026/ }).click();
  await view.getByRole('button', { name: 'Verwijderen' }).click();
  const dialog = page.getByRole('alertdialog', { name: 'Assessment verwijderen?' });
  await expect(dialog).toContainText('kan niet ongedaan worden gemaakt');
  await dialog.getByRole('button', { name: 'Verwijderen' }).click();
  await expect(dialog).toHaveCount(0);
  expect(removed).toEqual([older]);
  await expect(view.getByRole('button', { name: /1 dec 2026/ })).toHaveCount(0);
});

test('uitzondering bij een bevinding toevoegen en weer verwijderen', async ({ page }) => {
  await page.getByRole('navigation', { name: 'Navigatie' }).getByRole('button', { name: 'Assessments' }).click();
  const view = page.getByRole('region', { name: 'Assessments' });
  await view.getByRole('heading', { name: "Top 10 risico's" }).locator('..').getByRole('button').first().click();
  await view.getByRole('button', { name: 'Uitzondering', exact: true }).first().click();

  const dialog = page.getByRole('dialog');
  const checkId = ((await dialog.getByRole('heading').innerText()).match(/[A-Z]{2,4}-\d{2,3}/) ?? [''])[0];
  expect(checkId).not.toBe('');
  await dialog.getByRole('checkbox', { name: 'Risico accepteren' }).check();
  await dialog.getByRole('button', { name: 'Opslaan' }).click();
  // The reason is required: the field says so and nothing is saved.
  await expect(dialog.getByText('Geef een reden van 3 tot 500 tekens.')).toBeVisible();
  await dialog.getByLabel('Reden').fill('Wordt in het tweede kwartaal vervangen');
  await dialog.getByRole('button', { name: 'Opslaan' }).click();
  await expect(view.getByRole('status')).toContainText(`Uitzondering voor ${checkId} opgeslagen`);

  await view.getByRole('radio', { name: /Uitzonderingen/ }).click();
  await expect(view.getByRole('cell', { name: checkId, exact: true })).toBeVisible();
  await view.getByRole('button', { name: `Uitzondering voor ${checkId} verwijderen` }).click();
  await page.getByRole('alertdialog').getByRole('button', { name: 'Verwijderen' }).click();
  await expect(view.getByText('Geen uitzonderingen', { exact: true })).toBeVisible();
});

test('onboarding-preview: formulier invullen, preview starten, de geplande stappen zien', async ({ page }) => {
  const now = new Date().toISOString();
  const runId = '20261213-120000-0nb0a1';
  const runPath = `/api/tenants/contoso-test/runs/${runId}`;
  const parameters = { FirstName: 'Jan', LastName: 'de Vries', RoleTemplate: 'verkoop', SignInMethod: 'password' };
  const record = (status: 'running' | 'success') => ({
    runId,
    tenant: 'contoso-test',
    tenantName: 'Contoso (test)',
    tenantDomain: 'contoso.example',
    tenantGuid: '11111111-2222-3333-4444-555555555555',
    action: 'workflow.onboarding',
    actionName: 'Onboarding nieuwe medewerker',
    product: 'Workflows',
    category: 'On- en offboarding',
    risk: 'change',
    parameters,
    parametersHash: 'a'.repeat(64),
    whatIf: true,
    previewRunId: null,
    changes: status === 'success' ? { planned: 2, done: 0, skipped: 0, failed: 0, declined: 0 } : null,
    source: 'web',
    authMode: 'delegated',
    account: 'anna@contoso.example',
    user: 'PC01\\beheerder',
    computer: 'PC01',
    status,
    startedAt: now,
    finishedAt: status === 'success' ? now : null,
    durationMs: status === 'success' ? 1200 : null,
    rowCount: status === 'success' ? 2 : null,
    truncated: false,
    columns: status === 'success' ? ['Stap', 'Onderdeel', 'Status', 'Details'] : [],
    defaultColumns: [],
    files: [],
    error: null,
    active: status === 'running',
    secrets: 0,
  });
  const log = (seq: number, target: string, operation: string) => ({
    seq,
    timestamp: now,
    level: 'Info',
    message: `Gepland: ${operation} ${target}`,
    change: { target, operation, status: 'planned', error: null },
  });
  // Reading a run back gives it without parametersHash, as the real API does.
  const { parametersHash: _hash, ...finished } = record('success');
  const events = [log(1, 'jan.devries@contoso.example', 'Account maken'), log(2, 'Verkoop', 'Lid maken van groep')];
  const end = { runId, status: 'success', whatIf: true, durationMs: 1200, rowCount: 2, error: null, changes: record('success').changes };
  const result = {
    columns: ['Stap', 'Onderdeel', 'Status', 'Details'],
    rows: [
      { Stap: 1, Onderdeel: 'Account', Status: 'Gepland', Details: 'jan.devries@contoso.example' },
      { Stap: 2, Onderdeel: 'Groepen', Status: 'Gepland', Details: 'Verkoop' },
    ],
  };

  // Every mock first matches what the real API gave in the contract tests.
  expectContract('POST /api/tenants/:id/runs', '202 preview', { run: record('running') });
  events.forEach((event) => expectEventContract('GET /api/tenants/:id/runs/:runId/events', '200 preview', 'log', event));
  expectEventContract('GET /api/tenants/:id/runs/:runId/events', '200 preview', 'end', end);
  expectContract('GET /api/tenants/:id/runs/:runId', '200 preview klaar', { run: finished, events });
  expectContract('GET /api/tenants/:id/runs/:runId/result', '200 tabel', result);

  // Signed in to the tenant: the real tenant list with a session, as after a sign-in.
  await page.route('**/api/tenants', async (route: Route) => {
    if (route.request().method() !== 'GET') return route.fallback();
    const response = await route.fetch();
    const body = (await response.json()) as { tenants: Record<string, unknown>[] };
    for (const tenant of body.tenants) {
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
  let started: unknown = null;
  await page.route('**/api/tenants/contoso-test/runs', async (route: Route) => {
    if (route.request().method() !== 'POST') return route.fallback();
    started = route.request().postDataJSON();
    await route.fulfill({ status: 202, json: { run: record('running') } });
  });
  await page.route(`**${runPath}/events`, (route: Route) =>
    route.fulfill({
      contentType: 'text/event-stream',
      body: [
        ...events.map((event) => `event: log\ndata: ${JSON.stringify(event)}\n\n`),
        `event: end\ndata: ${JSON.stringify(end)}\n\n`,
      ].join(''),
    }),
  );
  await page.route(`**${runPath}`, (route: Route) => route.fulfill({ json: { run: finished, events } }));
  await page.route(`**${runPath}/result`, (route: Route) => route.fulfill({ json: result }));
  await page.reload();

  await openAction(page, 'Onboarding nieuwe medewerker');
  await page.getByLabel('Voornaam').fill('Jan');
  await page.getByLabel('Achternaam').fill('de Vries');
  await page.getByLabel('Functieprofiel').selectOption({ label: 'Verkoop' });
  await page.getByRole('button', { name: 'Bekijk wat er verandert' }).click();

  await expect(page.getByRole('list', { name: 'Stappen' }).getByText('Groepen')).toBeVisible();
  await expect(page.getByText(/Preview klaar: 2 wijzigingen gepland/)).toBeVisible();
  expect(started).toMatchObject({
    action: 'workflow.onboarding',
    preview: true,
    parameters: { FirstName: 'Jan', LastName: 'de Vries', RoleTemplate: 'verkoop' },
  });
});

test('splitter: met de pijltjes de breedte van het detailpaneel aanpassen', async ({ page }) => {
  await openAction(page, 'Test test.demo.rows');
  const splitter = page.getByRole('separator', { name: 'Breedte van het detailpaneel aanpassen' });
  const before = Number(await splitter.getAttribute('aria-valuenow'));
  await splitter.focus();
  // Left widens the panel on the right; Shift moves four steps.
  await page.keyboard.press('ArrowLeft');
  await expect(splitter).toHaveAttribute('aria-valuenow', String(before + 16));
  await page.keyboard.press('Shift+ArrowRight');
  await expect(splitter).toHaveAttribute('aria-valuenow', String(Math.max(320, before + 16 - 64)));
});
