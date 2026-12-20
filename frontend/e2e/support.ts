import { readFileSync } from 'node:fs';
import path from 'node:path';
import { expect, type Page } from '@playwright/test';

export const repoRoot = path.resolve(import.meta.dirname, '..', '..');
/** The environment Start-JorE2EServer.ps1 builds (the default of its -Path). */
export const environment = path.join(repoRoot, 'tests', 'out', 'e2e');

/**
 * Signs in the way the JorShell window does: the one-time link with the session token. Without
 * the opening (components/Intro.tsx), so tests start at once; intro.spec.ts tests the opening.
 */
export async function signIn(page: Page, { intro = false }: { intro?: boolean } = {}) {
  if (!intro) await page.addInitScript(() => sessionStorage.setItem('jorshell.intro.played', '1'));
  await page.goto(`/auth?token=${process.env.JORSHELL_E2E_TOKEN}`);
  await expect(page.getByRole('heading', { name: 'Start', exact: true })).toBeVisible();
}

type Shape = string | { [key: string]: Shape };
const contracts = JSON.parse(readFileSync(path.join(repoRoot, 'tests', 'contracts', 'api.json'), 'utf8').replace(/^\uFEFF/, '')) as Record<
  string,
  Record<string, { response?: Shape; events?: Record<string, Shape> }>
>;

// Maps whose keys depend on the action (its parameters, its columns), not on the API.
const FREE_FORM = new Set(['parameters', 'values', '$.rows[]']);

function kindOf(value: unknown): string {
  if (value === null) return 'null';
  if (Array.isArray(value)) return 'array';
  return typeof value;
}

/**
 * The differences between a mocked body and the shape the real API gave in tests/contracts/api.json.
 * Stricter about keys than about values: the contract saw the values of the fixture runs, so null
 * there (or in the mock) and an empty array accept any value; but the mock may not drop or invent a field.
 */
function compare(shape: Shape, value: unknown, at: string): string[] {
  const kind = kindOf(value);
  if (typeof shape === 'string') {
    const allowed = shape.split('|');
    if (kind === 'null' || allowed.includes('null') || (kind === 'array' && allowed.includes('[]'))) return [];
    return allowed.includes(kind) ? [] : [`${at}: ${kind}, het contract zegt '${shape}'`];
  }
  if (kind === 'null' && (shape['@or'] ?? '').toString().split('|').includes('null')) return [];
  if ('[]' in shape) {
    return kind === 'array' ? (value as unknown[]).flatMap((item) => compare(shape['[]'], item, `${at}[]`)) : [`${at}: geen lijst`];
  }
  if (kind !== 'object') return [`${at}: ${kind}, het contract zegt object`];
  const name = at.split('.').at(-1) ?? at;
  if (FREE_FORM.has(name) || FREE_FORM.has(at)) return [];
  const record = value as Record<string, unknown>;
  const keys = Object.keys(shape).filter((key) => key !== '@or');
  const problems = keys.filter((key) => !key.endsWith('?') && !(key in record)).map((key) => `${at}.${key} ontbreekt`);
  for (const key of Object.keys(record)) {
    const contractKey = keys.find((k) => k === key || k === `${key}?`);
    problems.push(
      ...(contractKey ? compare(shape[contractKey], record[key], `${at}.${key}`) : [`${at}.${key} staat niet in het contract`]),
    );
  }
  return problems;
}

/** Fails the test when a mocked response does not match the contract of its route. */
export function expectContract(route: string, scenario: string, body: unknown) {
  const shape = contracts[route]?.[scenario]?.response;
  expect(shape, `${route} ${scenario} staat niet in api.json`).toBeDefined();
  expect(compare(shape as Shape, body, '$'), `${route} ${scenario}`).toEqual([]);
}

/** The same for one event of a server-sent event stream. */
export function expectEventContract(route: string, scenario: string, event: string, data: unknown) {
  const shape = contracts[route]?.[scenario]?.events?.[event];
  expect(shape, `${route} ${scenario} ${event} staat niet in api.json`).toBeDefined();
  expect(compare(shape as Shape, data, '$'), `${route} ${scenario} ${event}`).toEqual([]);
}
