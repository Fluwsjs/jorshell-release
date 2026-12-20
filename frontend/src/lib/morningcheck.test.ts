import { describe, expect, it } from 'vitest';
import { acceptsFirstLoad, evidenceOf, newKeys, pickRuns, reportText, runQueue, signalTone } from './morningcheck';
import type { CheckResult, RunRecord } from '../types';

const check = (status: CheckResult['status'], evidence: unknown, summary = 's'): CheckResult => ({
  check: 'morning.forwarding',
  target: 'contoso.example',
  status,
  summary,
  evidence,
  durationMs: 0,
});
const items = (...keys: string[]) => ({ total: keys.length, items: keys.map((key) => ({ key })) });
const run = (runId: string, startedAt: string, status: RunRecord['status'], action = 'monitor.morningcheck') =>
  ({ runId, startedAt, status, action }) as RunRecord;

describe('evidenceOf', () => {
  it('reads missing evidence as nothing', () => {
    expect(evidenceOf(check('Pass', null))).toMatchObject({ total: 0, items: [], notChecked: false });
    expect(evidenceOf(check('Info', { notChecked: true, reason: 'Vraagt Entra ID P2.' })).reason).toBe('Vraagt Entra ID P2.');
  });
});

describe('pickRuns', () => {
  it('takes the newest success, a baseline of an earlier day and a running one', () => {
    const runs = [
      run('a', '2026-12-19T09:00:00', 'success'),
      run('b', '2026-12-19T07:00:00', 'success'),
      run('c', '2026-12-18T08:00:00', 'success'),
      run('d', '2026-12-19T09:30:00', 'running'),
      run('e', '2026-12-19T09:45:00', 'success', 'entra.users.list'),
    ];
    const picked = pickRuns(runs);
    expect(picked.latest?.runId).toBe('a');
    expect(picked.baseline?.runId).toBe('c');
    expect(picked.running?.runId).toBe('d');
  });
  it('has no baseline from the same day', () => {
    expect(pickRuns([run('a', '2026-12-19T09:00:00', 'success'), run('b', '2026-12-19T07:00:00', 'success')]).baseline).toBeNull();
  });
});

describe('newKeys', () => {
  it('is empty without a usable baseline and lists exactly the new keys', () => {
    expect(newKeys(check('Fail', items('a')), null).size).toBe(0);
    expect([...newKeys(check('Fail', items('a', 'b')), check('Fail', items('a')))]).toEqual(['b']);
    expect(newKeys(check('Fail', items('a')), check('Info', { notChecked: true })).size).toBe(0);
    expect(newKeys(check('Fail', items('a')), check('Error', items())).size).toBe(0);
  });
});

describe('signalTone', () => {
  it('gives every status a tone and a label in words', () => {
    expect(signalTone(check('Pass', null))).toEqual({ tone: 'good', label: 'In orde' });
    expect(signalTone(check('Warning', null))).toEqual({ tone: 'warn', label: 'Aandacht' });
    expect(signalTone(check('Fail', null))).toEqual({ tone: 'bad', label: 'Niet in orde' });
    expect(signalTone(check('Info', { notChecked: true }))).toEqual({ tone: 'neutral', label: 'Niet gecontroleerd' });
    expect(signalTone(check('Error', null))).toEqual({ tone: 'info', label: 'Fout' });
  });
});

describe('runQueue', () => {
  it('runs at most 3 at a time, goes on after a failure and starts nothing after abort', async () => {
    let busy = 0;
    let most = 0;
    const started: number[] = [];
    const controller = new AbortController();
    await runQueue(
      [1, 2, 3, 4, 5],
      3,
      async (item) => {
        started.push(item);
        busy++;
        most = Math.max(most, busy);
        await new Promise((resolve) => setTimeout(resolve, 5));
        busy--;
        if (item === 2) throw new Error('kapot');
      },
      controller.signal,
    );
    expect(most).toBe(3);
    expect(started).toEqual([1, 2, 3, 4, 5]);

    const later: number[] = [];
    const abort = new AbortController();
    await runQueue(
      [1, 2, 3, 4],
      1,
      async (item) => {
        later.push(item);
        if (item === 2) abort.abort();
      },
      abort.signal,
    );
    expect(later).toEqual([1, 2]);
  });
});

describe('reportText', () => {
  it('writes the agreed format', () => {
    const text = reportText(
      [
        {
          name: 'Contoso (test)',
          state: 'done',
          checkedAt: new Date(2026, 11, 19, 8, 14).toISOString(),
          checks: [
            { label: 'Doorsturen naar buiten', check: check('Fail', items('a', 'b')), newCount: 1 },
            {
              label: 'Risicovolle gebruikers',
              check: check('Info', { total: 0, items: [], notChecked: true, reason: 'Vraagt Entra ID P2.' }),
              newCount: 0,
            },
            { label: 'Verloopt binnenkort', check: check('Pass', items()), newCount: 0 },
            { label: 'Niet compliant', check: check('Warning', items('1', '2', '3', '4')), newCount: 0 },
            { label: 'Licenties', check: check('Warning', items('x')), newCount: 0 },
          ],
        },
        { name: 'Fabrikam (test)', state: 'not-checked', checks: [] },
      ],
      new Date(2026, 11, 19, 8, 15),
    );
    expect(text).toBe(
      [
        'Ochtendcheck 19-12-2026 08:15',
        '',
        'Contoso (test) (gecontroleerd 19-12-2026 08:14)',
        '- Doorsturen naar buiten: 2 (1 nieuw) - niet in orde',
        '- Risicovolle gebruikers: niet gecontroleerd (Vraagt Entra ID P2.)',
        '- Verloopt binnenkort: 0 - in orde',
        '- Niet compliant: 4 - aandacht',
        '- Licenties: 1 - aandacht',
        '',
        'Fabrikam (test): niet gecontroleerd (niet aangemeld)',
      ].join('\n'),
    );
  });
  it('marks errors, truncated counts, failures and stops', () => {
    const text = reportText(
      [
        {
          name: 'A',
          state: 'done',
          checks: [
            { label: 'Licenties', check: check('Error', null, 'kapot'), newCount: 0 },
            { label: 'Niet compliant', check: check('Warning', { total: 50, items: [], truncated: true }), newCount: 0 },
          ],
        },
        { name: 'B', state: 'failed', reason: 'time-out', checks: [] },
        { name: 'C', state: 'stopped', checks: [] },
      ],
      new Date(2026, 0, 2, 3, 4),
    );
    expect(text).toContain('- Licenties: fout (kapot)');
    expect(text).toContain('- Niet compliant: 50+ - aandacht');
    expect(text).toContain('B: mislukt (time-out)');
    expect(text).toContain('C: gestopt');
  });
});

describe('acceptsFirstLoad', () => {
  it('lets the result read on opening replace only an untouched state', () => {
    expect(acceptsFirstLoad(undefined)).toBe(true);
    expect(acceptsFirstLoad('idle')).toBe(true);
    // Ochtendcheck uitvoeren was clicked before the late result arrived.
    for (const status of ['not-checked', 'waiting', 'running', 'done', 'failed', 'stopped']) expect(acceptsFirstLoad(status)).toBe(false);
  });
});
