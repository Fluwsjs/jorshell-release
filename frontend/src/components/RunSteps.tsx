import { useEffect, useState } from 'react';
import { Ban, Check, CircleCheck, CircleX, Clock, FlaskConical, LoaderCircle, Minus, OctagonX, X, type LucideIcon } from 'lucide-react';
import type { Row, RunEvent, RunRecord, RunStatus, RunStep, StepStatus, Tenant } from '../types';
import type { RunView } from '../lib/useRun';
import { cx, formatDuration, formatTime } from '../lib/util';
import { TenantChip, WhatIfBadge } from './Badges';

/** A step as the panel shows it; 'Stopped' is a step that was busy when the run ended. */
type StepState = StepStatus | 'Stopped';

export interface StepView extends Omit<RunStep, 'status'> {
  status: StepState;
  startedAt: string | null;
  finishedAt: string | null;
}

/** The labels Complete-JorWorkflow writes in the Status column, for runs from before step events. */
const LABEL_STATUS: Record<string, StepStatus> = {
  Gelukt: 'Done',
  Gepland: 'Planned',
  Overgeslagen: 'Skipped',
  Mislukt: 'Failed',
  'Niet uitgevoerd': 'NotRun',
};

/**
 * The steps of a workflow run: live from the step events, or from the result rows of a run that
 * logged none (older runs). An empty list means the run is no workflow (or has no step yet).
 */
export function deriveSteps(record: RunRecord, events: RunEvent[], rows: Row[]): StepView[] {
  const steps = new Map<number, StepView>();
  for (const event of events) {
    if (!event.step) continue;
    const running = event.step.status === 'Running';
    steps.set(event.step.number, {
      ...event.step,
      startedAt: running ? event.timestamp : (steps.get(event.step.number)?.startedAt ?? null),
      finishedAt: running ? null : event.timestamp,
    });
  }
  if (steps.size === 0) {
    for (const row of rows) {
      const status = LABEL_STATUS[String(row.Status)];
      if (!status || typeof row.Onderdeel !== 'string') return [];
      steps.set(Number(row.Stap), {
        number: Number(row.Stap),
        name: row.Onderdeel,
        status,
        detail: row.Details ? String(row.Details) : null,
        startedAt: null,
        finishedAt: null,
      });
    }
  }
  const ended = record.status !== 'running';
  return [...steps.values()]
    .sort((a, b) => a.number - b.number)
    .map((step) => (ended && step.status === 'Running' ? { ...step, status: 'Stopped' } : step));
}

const STEP: Record<StepState, { icon: LucideIcon; label: string; dot: string; bar: string; chip: string; word: string }> = {
  Running: {
    icon: LoaderCircle,
    label: 'bezig…',
    dot: 'border-accent/60 bg-[color-mix(in_srgb,var(--color-accent)_16%,var(--color-panel))] text-accent step-pulse',
    bar: 'bg-accent animate-pulse',
    chip: 'bg-accent/12 text-accent',
    word: 'bezig',
  },
  Done: {
    icon: Check,
    label: 'gelukt',
    dot: 'border-risk-read/50 bg-[color-mix(in_srgb,var(--color-risk-read)_16%,var(--color-panel))] text-risk-read',
    bar: 'bg-risk-read',
    chip: 'bg-risk-read/12 text-risk-read',
    word: 'gelukt',
  },
  Planned: {
    icon: Clock,
    label: 'gepland',
    dot: 'border-preview/50 bg-[color-mix(in_srgb,var(--color-preview)_16%,var(--color-panel))] text-preview',
    bar: 'bg-preview',
    chip: 'bg-preview/12 text-preview',
    word: 'gepland',
  },
  Failed: {
    icon: X,
    label: 'mislukt',
    dot: 'border-risk-destructive/60 bg-[color-mix(in_srgb,var(--color-risk-destructive)_18%,var(--color-panel))] text-risk-destructive',
    bar: 'bg-risk-destructive',
    chip: 'bg-risk-destructive/12 text-risk-destructive',
    word: 'mislukt',
  },
  Stopped: {
    icon: OctagonX,
    label: 'gestopt',
    dot: 'border-risk-change/50 bg-[color-mix(in_srgb,var(--color-risk-change)_16%,var(--color-panel))] text-risk-change',
    bar: 'bg-risk-change',
    chip: 'bg-risk-change/12 text-risk-change',
    word: 'gestopt',
  },
  Skipped: {
    icon: Minus,
    label: 'overgeslagen',
    dot: 'border-line-strong bg-panel text-subtle',
    bar: 'bg-line-strong',
    chip: 'bg-raised text-muted',
    word: 'overgeslagen',
  },
  NotRun: {
    icon: Minus,
    label: 'niet uitgevoerd',
    dot: 'border-line bg-panel text-subtle/70',
    bar: 'bg-line',
    chip: 'bg-raised text-subtle',
    word: 'niet uitgevoerd',
  },
};

const CHIP_ORDER: StepState[] = ['Running', 'Done', 'Planned', 'Failed', 'Stopped', 'Skipped', 'NotRun'];

const RUN: Record<RunStatus, { icon: LucideIcon; tile: string }> = {
  running: { icon: LoaderCircle, tile: 'bg-accent/12 text-accent [&>svg]:animate-spin' },
  success: { icon: CircleCheck, tile: 'bg-risk-read/12 text-risk-read' },
  failed: { icon: CircleX, tile: 'bg-risk-destructive/12 text-risk-destructive' },
  cancelled: { icon: Ban, tile: 'bg-raised text-muted' },
  interrupted: { icon: OctagonX, tile: 'bg-risk-change/12 text-risk-change' },
};

const CHANGE_CHIPS = [
  { key: 'planned', word: 'gepland', chip: STEP.Planned.chip },
  { key: 'done', word: 'uitgevoerd', chip: STEP.Done.chip },
  { key: 'failed', word: 'mislukt', chip: STEP.Failed.chip },
  { key: 'declined', word: 'niet uitgevoerd', chip: STEP.Stopped.chip },
  { key: 'skipped', word: 'overgeslagen', chip: STEP.Skipped.chip },
] as const;

/** The parameter that names what the run is about, when it is a plain value (an account, a mailbox). */
const SUBJECT_KEYS = ['User', 'Identity', 'Mailbox', 'UserPrincipalName', 'Group', 'Users'];

function subjectOf(record: RunRecord): string | null {
  for (const key of SUBJECT_KEYS) {
    const value = record.parameters[key];
    if (typeof value === 'string' && value.trim()) return value.trim();
  }
  return null;
}

function useNow(active: boolean) {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    if (!active) return;
    const timer = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(timer);
  }, [active]);
  return now;
}

function Chip({ count, word, className }: { count: number; word: string; className: string }) {
  return (
    <span
      key={count}
      className={cx('pop inline-flex shrink-0 items-center rounded-full px-2 py-0.5 text-[11px] font-medium tabular-nums', className)}
    >
      {count.toLocaleString('nl-NL')} {word}
    </span>
  );
}

/** The top of the result panel: what ran, on what, how it went, and how far it is. */
export function RunHeader({ run, tenant, steps }: { run: RunView; tenant: Tenant; steps: StepView[] }) {
  const { record } = run;
  const running = record.status === 'running';
  const now = useNow(running);
  const elapsed = running ? Math.max(0, now - Date.parse(record.startedAt)) : (record.durationMs ?? 0);
  const preview = record.whatIf && record.status === 'success';
  const { icon: Icon, tile } = preview ? { icon: FlaskConical, tile: 'bg-preview/12 text-preview' } : RUN[record.status];
  const subject = subjectOf(record);
  const current = steps.find((step) => step.status === 'Running');

  const state = running
    ? current
      ? `stap ${current.number}: ${current.name} · ${Math.floor(elapsed / 1000)} s`
      : `bezig… ${Math.floor(elapsed / 1000)} s`
    : record.status === 'success'
      ? preview
        ? `preview klaar in ${formatDuration(elapsed)}, er is niets gewijzigd`
        : `gereed in ${formatDuration(elapsed)}`
      : record.status === 'failed'
        ? `mislukt na ${formatDuration(elapsed)}`
        : record.status === 'cancelled'
          ? 'gestopt'
          : 'onderbroken: JorShell stopte tijdens de run';

  const counts = new Map<StepState, number>();
  for (const step of steps) counts.set(step.status, (counts.get(step.status) ?? 0) + 1);

  return (
    <div className="shrink-0 border-b border-line/60">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2 px-4 py-2.5">
        <span
          key={`${record.status}-${preview}`}
          className={cx('flex size-8 shrink-0 items-center justify-center rounded-lg', tile, !running && 'pop')}
        >
          <Icon className="size-4.5" aria-hidden="true" />
        </span>
        <div className="min-w-0 flex-1">
          <div className="flex min-w-0 items-center gap-2">
            <span className="truncate text-sm font-medium text-fg">{record.actionName}</span>
            {record.whatIf && <WhatIfBadge />}
            {record.source === 'console' && (
              <span className="shrink-0 rounded border border-line px-1.5 py-px text-[10px] text-muted">console</span>
            )}
          </div>
          <div className="flex min-w-0 items-center gap-1.5 text-xs text-muted">
            {subject && <span className="truncate font-mono text-[11px] text-fg-3">{subject}</span>}
            {subject && <span aria-hidden="true">·</span>}
            {record.tenant === tenant.id ? (
              <TenantChip tenant={tenant} className="shrink-0 py-0 text-[11px] @max-3xl:hidden" />
            ) : (
              <span className="shrink-0">{record.tenantName}</span>
            )}
            <span aria-hidden="true" className="@max-3xl:hidden">
              ·
            </span>
            <span className="truncate tabular-nums" title={`Gestart om ${formatTime(record.startedAt)}`}>
              {state}
            </span>
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-1.5" aria-label="Samenvatting">
          {steps.length > 0
            ? CHIP_ORDER.filter((status) => counts.has(status) && status !== 'Running').map((status) => (
                <Chip key={status} count={counts.get(status) ?? 0} word={STEP[status].word} className={STEP[status].chip} />
              ))
            : record.risk !== 'read' && record.changes
              ? CHANGE_CHIPS.filter(({ key }) => (record.changes?.[key] ?? 0) > 0).map(({ key, word, chip }) => (
                  <Chip key={key} count={record.changes?.[key] ?? 0} word={word} className={chip} />
                ))
              : record.rowCount !== null && (
                  <Chip count={record.rowCount} word={record.rowCount === 1 ? 'rij' : 'rijen'} className={STEP.Skipped.chip} />
                )}
        </div>
      </div>
      {steps.length > 0 ? (
        <div className="flex h-1 gap-0.5 px-4 pb-0.5" aria-hidden="true">
          {steps.map((step) => (
            <span key={step.number} className={cx('grow-x flex-1 rounded-full transition-colors duration-300', STEP[step.status].bar)} />
          ))}
          {running && <span className="flex-1 rounded-full bg-line" />}
        </div>
      ) : (
        running && (
          <div className="mx-4 mb-0.5 h-1 overflow-hidden rounded-full bg-line" aria-hidden="true">
            <span className="run-indeterminate block h-full w-1/4 rounded-full bg-accent" />
          </div>
        )
      )}
    </div>
  );
}

/** The steps of a workflow, one under the other, filling in while the run goes. */
export function StepList({ steps, record }: { steps: StepView[]; record: RunRecord }) {
  const failed = (record.status === 'failed' || record.status === 'interrupted') && record.error;
  return (
    <div>
      {failed && (
        <p role="alert" className="flex items-start gap-2 border-b border-raised px-4 py-2 text-xs text-risk-destructive">
          <CircleX className="mt-px size-3.5 shrink-0" aria-hidden="true" />
          <span className="break-words whitespace-pre-wrap">{record.error}</span>
        </p>
      )}
      <ol className="stagger relative px-4 py-3" aria-label="Stappen" aria-live="polite">
        {steps.map((step, index) => {
          const meta = STEP[step.status];
          const Icon = meta.icon;
          const quiet = step.status === 'Skipped' || step.status === 'NotRun';
          const took = step.startedAt && step.finishedAt ? Date.parse(step.finishedAt) - Date.parse(step.startedAt) : null;
          return (
            <li key={step.number} className={cx('relative grid grid-cols-[1.5rem_minmax(0,1fr)_auto] gap-x-3', quiet ? 'py-1' : 'py-1.5')}>
              {index < steps.length - 1 && (
                <span className="absolute top-6 bottom-[-0.375rem] left-[0.6875rem] w-px bg-line-strong/70" aria-hidden="true" />
              )}
              <span
                key={step.status}
                className={cx(
                  'relative z-1 mt-px flex size-6 items-center justify-center rounded-full border',
                  meta.dot,
                  step.status !== 'Running' && 'pop',
                  quiet && 'scale-75',
                )}
              >
                <Icon className={cx('size-3.5', step.status === 'Running' && 'animate-spin')} strokeWidth={2.5} aria-hidden="true" />
              </span>
              <div className={cx('min-w-0', quiet ? 'flex items-baseline gap-2 pt-1' : 'pt-0.5')}>
                <span
                  className={cx(
                    'text-[13px]',
                    quiet ? 'shrink-0 text-muted' : 'font-medium text-fg',
                    step.status === 'NotRun' && 'text-subtle line-through decoration-line-strong',
                  )}
                >
                  <span className="mr-1.5 text-subtle tabular-nums">{step.number}.</span>
                  {step.name}
                </span>
                {step.detail && (
                  <p
                    className={cx(
                      'text-xs break-words',
                      quiet ? 'truncate text-subtle' : 'mt-0.5 leading-relaxed text-fg-3',
                      step.status === 'Failed' && 'text-risk-destructive',
                    )}
                    title={quiet ? step.detail : undefined}
                  >
                    {step.detail}
                  </p>
                )}
              </div>
              <span
                className={cx(
                  'pt-1 text-right text-[11px] tabular-nums',
                  step.status === 'Failed' ? 'text-risk-destructive' : 'text-subtle',
                )}
              >
                {step.status === 'Done' && took !== null ? formatDuration(took) : meta.label}
              </span>
            </li>
          );
        })}
      </ol>
    </div>
  );
}
