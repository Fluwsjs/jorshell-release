import type { CheckResult, RunRecord } from '../types';

export const MORNING_ACTION = 'monitor.morningcheck';

export interface MorningItem {
  key: string;
  [field: string]: unknown;
}

export interface MorningEvidence {
  total: number;
  items: MorningItem[];
  truncated?: boolean;
  notChecked?: boolean;
  reason?: string | null;
  problems?: string[];
}

export type SignalTone = 'good' | 'warn' | 'bad' | 'neutral' | 'info';

/** The five checks, in the order of the action, with their label. */
export const MORNING_CHECKS: { check: string; label: string }[] = [
  { check: 'morning.forwarding', label: 'Doorsturen naar buiten' },
  { check: 'morning.riskyusers', label: 'Risicovolle gebruikers' },
  { check: 'morning.expiring', label: 'Verloopt binnenkort' },
  { check: 'morning.noncompliant', label: 'Niet compliant' },
  { check: 'morning.licenses', label: 'Licenties' },
];

const isRecord = (value: unknown): value is Record<string, unknown> => typeof value === 'object' && value !== null && !Array.isArray(value);

/** The evidence of a check, safely: missing fields give total 0 and no items. */
export function evidenceOf(check: CheckResult): MorningEvidence {
  const evidence = isRecord(check.evidence) ? check.evidence : {};
  const items = Array.isArray(evidence.items)
    ? evidence.items.filter((item): item is MorningItem => isRecord(item) && typeof item.key === 'string')
    : [];
  return {
    total: typeof evidence.total === 'number' ? evidence.total : 0,
    items,
    truncated: evidence.truncated === true,
    notChecked: evidence.notChecked === true,
    reason: typeof evidence.reason === 'string' ? evidence.reason : null,
    problems: Array.isArray(evidence.problems) ? evidence.problems.filter((p): p is string => typeof p === 'string') : [],
  };
}

const localDay = (iso: string) => new Date(iso).toLocaleDateString('sv-SE');

/**
 * The morning check runs of one tenant: the newest successful one, the newest successful one of an
 * earlier local day (the baseline for "Nieuw") and one that is running.
 */
export function pickRuns(runs: RunRecord[]): { latest: RunRecord | null; baseline: RunRecord | null; running: RunRecord | null } {
  const own = runs.filter((run) => run.action === MORNING_ACTION).sort((a, b) => b.startedAt.localeCompare(a.startedAt));
  const latest = own.find((run) => run.status === 'success') ?? null;
  const baseline = latest
    ? (own.find((run) => run.status === 'success' && localDay(run.startedAt) < localDay(latest.startedAt)) ?? null)
    : null;
  return { latest, baseline, running: own.find((run) => run.status === 'running') ?? null };
}

/**
 * Whether the result read on opening may replace the state of a tenant: only while nothing else
 * happened. A check started meanwhile, or "not checked" from Ochtendcheck uitvoeren, stays.
 */
export function acceptsFirstLoad(status: string | undefined): boolean {
  return status === undefined || status === 'idle';
}

/** Keys of the current check that the baseline did not have; none without a usable baseline. */
export function newKeys(current: CheckResult, baseline: CheckResult | null): Set<string> {
  if (!baseline || baseline.status === 'Error' || evidenceOf(baseline).notChecked) return new Set();
  const before = new Set(evidenceOf(baseline).items.map((item) => item.key));
  return new Set(
    evidenceOf(current)
      .items.map((item) => item.key)
      .filter((key) => !before.has(key)),
  );
}

const TONE_LABEL: Record<SignalTone, string> = {
  good: 'In orde',
  warn: 'Aandacht',
  bad: 'Niet in orde',
  neutral: 'Niet gecontroleerd',
  info: 'Fout',
};

/** The tone of a signal and its label; the label always says it in words. */
export function signalTone(check: CheckResult): { tone: SignalTone; label: string } {
  const tone: SignalTone =
    check.status === 'Pass'
      ? 'good'
      : check.status === 'Warning'
        ? 'warn'
        : check.status === 'Fail'
          ? 'bad'
          : check.status === 'Error'
            ? 'info'
            : 'neutral';
  return { tone, label: TONE_LABEL[tone] };
}

/**
 * Runs start(item) for every item, at most limit at a time; the next starts when one is done. After
 * the signal aborts, nothing new starts. start catches its own errors.
 */
export async function runQueue<T>(
  items: T[],
  limit: number,
  start: (item: T, signal: AbortSignal) => Promise<void>,
  signal: AbortSignal,
): Promise<void> {
  let next = 0;
  const worker = async () => {
    while (next < items.length && !signal.aborted) {
      const item = items[next++];
      await start(item, signal).catch(() => undefined);
    }
  };
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, worker));
}

export interface ReportTenant {
  name: string;
  state: 'done' | 'not-checked' | 'failed' | 'stopped';
  reason?: string;
  checkedAt?: string;
  checks: { label: string; check: CheckResult; newCount: number }[];
}

const pad = (n: number) => String(n).padStart(2, '0');
const stamp = (date: Date) =>
  `${pad(date.getDate())}-${pad(date.getMonth() + 1)}-${date.getFullYear()} ${pad(date.getHours())}:${pad(date.getMinutes())}`;

/** The result as plain text, to paste in Teams or a ticket. */
export function reportText(input: ReportTenant[], at: Date): string {
  const lines = [`Ochtendcheck ${stamp(at)}`];
  for (const tenant of input) {
    lines.push('');
    if (tenant.state === 'not-checked') {
      lines.push(`${tenant.name}: niet gecontroleerd (${tenant.reason ?? 'niet aangemeld'})`);
      continue;
    }
    if (tenant.state === 'failed') {
      lines.push(`${tenant.name}: mislukt (${tenant.reason ?? 'onbekende fout'})`);
      continue;
    }
    if (tenant.state === 'stopped') {
      lines.push(`${tenant.name}: gestopt`);
      continue;
    }
    lines.push(`${tenant.name}${tenant.checkedAt ? ` (gecontroleerd ${stamp(new Date(tenant.checkedAt))})` : ''}`);
    for (const { label, check, newCount } of tenant.checks) {
      const evidence = evidenceOf(check);
      if (check.status === 'Error') lines.push(`- ${label}: fout (${check.summary})`);
      else if (evidence.notChecked) lines.push(`- ${label}: niet gecontroleerd (${evidence.reason ?? ''})`);
      else {
        const count = `${evidence.total}${evidence.truncated ? '+' : ''}`;
        lines.push(`- ${label}: ${count}${newCount > 0 ? ` (${newCount} nieuw)` : ''} - ${signalTone(check).label.toLowerCase()}`);
      }
    }
  }
  return lines.join('\n');
}
