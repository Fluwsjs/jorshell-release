import { useCallback, useEffect, useRef, useState } from 'react';
import {
  CircleCheck,
  CircleSlash,
  CircleX,
  Clock,
  Copy,
  LoaderCircle,
  LogIn,
  Play,
  RefreshCw,
  Square,
  Sunrise,
  TriangleAlert,
  type LucideIcon,
} from 'lucide-react';
import { api } from '../api';
import type { CheckResult, ParameterValue, RunRecord, Tenant } from '../types';
import { connectionState } from '../lib/connection';
import type { SignInControl } from '../lib/useSignIn';
import { cx } from '../lib/util';
import {
  MORNING_ACTION,
  MORNING_CHECKS,
  acceptsFirstLoad,
  evidenceOf,
  newKeys,
  pickRuns,
  reportText,
  runQueue,
  signalTone,
  type MorningItem,
  type ReportTenant,
  type SignalTone,
} from '../lib/morningcheck';
import { Banner, TenantMark, buttonClass } from './ui';
import { EmptyState } from './EmptyState';

interface Props {
  tenants: Tenant[];
  /** The runs per tenant when the page already read them (Alle tenants); otherwise read here. */
  runsByTenant?: Record<string, RunRecord[] | undefined>;
  signIn: SignInControl;
  onOpenUser: (tenantId: string, upn: string) => void;
  onOpenAction: (tenantId: string, actionId: string, values: Record<string, ParameterValue>) => void;
}

type Status = 'idle' | 'waiting' | 'running' | 'done' | 'failed' | 'stopped' | 'not-checked';

interface TenantCheck {
  status: Status;
  message?: string;
  runId?: string;
  checkedAt?: string;
  checks: CheckResult[];
  baseline: CheckResult[];
}

const STATUS: Record<Status, { label: string; icon: LucideIcon; className: string }> = {
  idle: { label: 'Nog niet gecontroleerd', icon: Clock, className: 'text-subtle' },
  waiting: { label: 'Wachtend', icon: Clock, className: 'text-muted' },
  running: { label: 'Bezig', icon: LoaderCircle, className: 'text-info' },
  done: { label: 'Gereed', icon: CircleCheck, className: 'text-risk-read' },
  failed: { label: 'Mislukt', icon: CircleX, className: 'text-risk-destructive' },
  stopped: { label: 'Gestopt', icon: Square, className: 'text-muted' },
  'not-checked': { label: 'Niet gecontroleerd', icon: CircleSlash, className: 'text-subtle' },
};

const TONE: Record<SignalTone, { icon: LucideIcon; className: string }> = {
  good: { icon: CircleCheck, className: 'text-risk-read' },
  warn: { icon: TriangleAlert, className: 'text-risk-change' },
  bad: { icon: CircleX, className: 'text-risk-destructive' },
  neutral: { icon: CircleSlash, className: 'text-subtle' },
  info: { icon: CircleX, className: 'text-info' },
};

const POLL_MS = 2000;
const dateTime = new Intl.DateTimeFormat('nl-NL', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
const wait = (ms: number, signal: AbortSignal) =>
  new Promise<void>((resolve) => {
    const timer = window.setTimeout(resolve, ms);
    signal.addEventListener(
      'abort',
      () => {
        window.clearTimeout(timer);
        resolve();
      },
      { once: true },
    );
  });
const message = (error: unknown) => (error instanceof Error ? error.message : 'Onbekende fout.');

/** One line per affected item, in plain language. */
function itemText(check: string, item: MorningItem): string {
  const text = (name: string) => (typeof item[name] === 'string' || typeof item[name] === 'number' ? String(item[name]) : '');
  switch (check) {
    case 'morning.forwarding':
      return `${text('displayName')} (${text('upn')}) stuurt door naar ${text('target')}`;
    case 'morning.riskyusers':
      return `${text('displayName') || text('upn')} · risico ${text('riskLevel')}${text('riskState') === 'confirmedCompromised' ? ', bevestigd gecompromitteerd' : ''}`;
    case 'morning.expiring':
      return `${text('name')}: ${text('detail')} · nog ${text('daysLeft')} dag(en)`;
    case 'morning.noncompliant':
      return `${text('deviceName')} (${text('operatingSystem')}) · ${text('upn')}`;
    default:
      return `${text('name')}: ${text('consumed')} van ${text('enabled')} in gebruik`;
  }
}

/**
 * The morning check over all tenants: five signals per tenant, what is new since a check of an
 * earlier day, at most 3 tenants at a time, with stop, again per tenant and a text report.
 */
export function MorningCheck({ tenants, runsByTenant, signIn, onOpenUser, onOpenAction }: Props) {
  const [state, setState] = useState<Partial<Record<string, TenantCheck>>>({});
  const [open, setOpen] = useState<string | null>(null);
  const [copyState, setCopyState] = useState<{ ok: boolean; text: string } | null>(null);
  const queue = useRef<AbortController | null>(null);
  const followers = useRef(new AbortController());

  const patch = useCallback((id: string, value: Partial<TenantCheck>) => {
    setState((current) => ({ ...current, [id]: { ...(current[id] ?? { status: 'idle', checks: [], baseline: [] }), ...value } }));
  }, []);

  // Reads the latest and the baseline result of a tenant from its runs. On opening (first) the
  // result arrives late and must not overwrite what the user started in the meantime.
  const load = useCallback(async (tenant: Tenant, runs: RunRecord[], first = false) => {
    const { latest, baseline, running } = pickRuns(runs);
    const [now, before] = await Promise.all([
      latest ? api.runResult(tenant.id, latest.runId).catch(() => null) : null,
      baseline ? api.runResult(tenant.id, baseline.runId).catch(() => null) : null,
    ]);
    const value: TenantCheck = {
      status: latest ? 'done' : 'idle',
      checkedAt: latest?.startedAt,
      checks: now?.checks ?? [],
      baseline: before?.checks ?? [],
    };
    setState((current) => {
      const item = current[tenant.id];
      if (first && !acceptsFirstLoad(item?.status)) return current;
      return { ...current, [tenant.id]: { ...item, ...value } };
    });
    return running;
  }, []);

  // Follows a run until it ends, then reads all runs again for the result and the baseline.
  const follow = useCallback(
    async (tenant: Tenant, runId: string, signal: AbortSignal) => {
      patch(tenant.id, { status: 'running', runId, message: undefined });
      try {
        for (;;) {
          await wait(POLL_MS, signal);
          if (signal.aborted) return;
          const { run } = await api.run(tenant.id, runId);
          if (run.status === 'running') continue;
          if (run.status === 'success') await load(tenant, await api.runs(tenant.id));
          else if (run.status === 'cancelled' || run.status === 'interrupted') patch(tenant.id, { status: 'stopped', runId: undefined });
          else patch(tenant.id, { status: 'failed', message: run.error ?? 'De run is mislukt.', runId: undefined });
          return;
        }
      } catch (error) {
        patch(tenant.id, { status: 'failed', message: message(error), runId: undefined });
      }
    },
    [load, patch],
  );

  const runOne = useCallback(
    async (tenant: Tenant, signal: AbortSignal) => {
      if (signal.aborted) return;
      patch(tenant.id, { status: 'running', message: undefined });
      try {
        const run = await api.startRun(tenant.id, MORNING_ACTION, {});
        await follow(tenant, run.runId, signal);
      } catch (error) {
        patch(tenant.id, { status: 'failed', message: message(error) });
      }
    },
    [follow, patch],
  );

  // Leaving the page stops the queue and the polling; runs that started go on at the server. A new
  // mount (also React's StrictMode remount) loads and follows again.
  const loaded = useRef(new Set<string>());
  useEffect(() => {
    const own = new AbortController();
    followers.current = own;
    loaded.current = new Set();
    return () => {
      queue.current?.abort();
      own.abort();
    };
  }, []);

  // On opening: the last check per tenant, and a check that is still running. Each tenant once,
  // as soon as its runs are known.
  useEffect(() => {
    const signal = followers.current.signal;
    for (const tenant of tenants) {
      if (loaded.current.has(tenant.id)) continue;
      const known = runsByTenant?.[tenant.id];
      if (runsByTenant && !known) continue;
      loaded.current.add(tenant.id);
      (known ? Promise.resolve(known) : api.runs(tenant.id))
        .then((list) => load(tenant, list, true))
        .then((running) => {
          if (running) void follow(tenant, running.runId, signal);
        })
        .catch((error: unknown) => patch(tenant.id, { status: 'failed', message: message(error) }));
    }
  }, [tenants, runsByTenant, load, follow, patch]);

  const canRun = (tenant: Tenant) => ['app', 'connected', 'partial'].includes(connectionState(tenant, signIn));
  const busy = Object.values(state).some((item) => item?.status === 'running' || item?.status === 'waiting');

  const runAll = () => {
    const controller = new AbortController();
    queue.current = controller;
    const ready = tenants.filter((tenant) => canRun(tenant) && state[tenant.id]?.status !== 'running');
    for (const tenant of tenants) {
      if (!canRun(tenant)) patch(tenant.id, { status: 'not-checked', message: 'niet aangemeld' });
    }
    for (const tenant of ready) patch(tenant.id, { status: 'waiting', message: undefined });
    void runQueue(ready, 3, (tenant, signal) => runOne(tenant, signal), controller.signal);
  };

  const stop = () => {
    queue.current?.abort();
    for (const tenant of tenants) {
      const item = state[tenant.id];
      if (item?.status === 'waiting') patch(tenant.id, { status: 'stopped' });
      if (item?.status === 'running' && item.runId) {
        api
          .cancelRun(tenant.id, item.runId)
          .catch((error: unknown) => patch(tenant.id, { message: `Stoppen lukte niet: ${message(error)}` }));
      }
    }
  };

  const copyReport = () => {
    const input: ReportTenant[] = tenants.map((tenant) => {
      const item = state[tenant.id];
      const status = item?.status ?? 'idle';
      const reportState = status === 'failed' ? 'failed' : status === 'stopped' ? 'stopped' : status === 'done' ? 'done' : 'not-checked';
      return {
        name: tenant.displayName,
        state: reportState,
        reason: item?.message,
        checkedAt: item?.checkedAt,
        checks: MORNING_CHECKS.flatMap(({ check, label }) => {
          const result = item?.checks.find((c) => c.check === check);
          return result
            ? [{ label, check: result, newCount: newKeys(result, item?.baseline.find((c) => c.check === check) ?? null).size }]
            : [];
        }),
      };
    });
    navigator.clipboard
      .writeText(reportText(input, new Date()))
      .then(() => setCopyState({ ok: true, text: 'Rapport gekopieerd.' }))
      .catch((error: unknown) => setCopyState({ ok: false, text: `Kopiëren lukte niet: ${message(error)}` }));
  };

  const checked = tenants.filter((tenant) => state[tenant.id]?.status === 'done').length;
  const everRan = tenants.some((tenant) => (state[tenant.id]?.checks.length ?? 0) > 0 || state[tenant.id]?.status !== 'idle');

  return (
    <section className="surface rounded-2xl" aria-labelledby="morning-title">
      <div className="flex flex-wrap items-center gap-3 px-5 pt-4 pb-3">
        <Sunrise className="size-5 text-accent" aria-hidden="true" />
        <h2 id="morning-title" className="mr-auto text-card-title font-semibold text-fg">
          Ochtendcheck
        </h2>
        {busy ? (
          <button type="button" onClick={stop} className={buttonClass.dangerOutline}>
            <Square className="size-3.5" aria-hidden="true" />
            Stoppen
          </button>
        ) : (
          <button type="button" onClick={runAll} className={buttonClass.primary}>
            <Play className="size-3.5" aria-hidden="true" />
            Ochtendcheck uitvoeren
          </button>
        )}
        <button type="button" onClick={copyReport} disabled={checked === 0} className={buttonClass.secondary}>
          <Copy className="size-3.5" aria-hidden="true" />
          Kopieer als rapport
        </button>
      </div>
      <p aria-live="polite" className="px-5 pb-2 text-meta text-muted">
        {busy ? `${checked} van ${tenants.length} tenants gecontroleerd` : checked > 0 ? 'Ochtendcheck klaar' : ''}
      </p>
      {copyState && (
        <div className="px-5 pb-3">
          {copyState.ok ? <p className="text-meta text-risk-read">{copyState.text}</p> : <Banner tone="danger">{copyState.text}</Banner>}
        </div>
      )}
      {!everRan ? (
        <EmptyState compact icon={Sunrise} title="Nog geen ochtendcheck">
          Controleert per tenant doorsturen naar buiten, risicovolle gebruikers, wat binnenkort verloopt, niet-compliant apparaten en
          licenties.
        </EmptyState>
      ) : (
        <ul className="divide-y divide-line-subtle border-t border-line-subtle">
          {tenants.map((tenant) => {
            const item = state[tenant.id] ?? { status: 'idle' as Status, checks: [], baseline: [] };
            const meta = STATUS[item.status];
            const signedOut = connectionState(tenant, signIn) === 'signed-out';
            return (
              <li key={tenant.id} className="px-5 py-3">
                <div className="flex flex-wrap items-center gap-3">
                  <TenantMark color={tenant.accentColor} className="size-8" />
                  <span className="min-w-0 flex-1 truncate text-body font-medium text-fg">{tenant.displayName}</span>
                  <span className={cx('flex items-center gap-1 text-xs', meta.className)}>
                    <meta.icon className={cx('size-3.5', item.status === 'running' && 'animate-spin')} aria-hidden="true" />
                    {meta.label}
                    {item.message && item.status !== 'done' && <span className="text-muted">: {item.message}</span>}
                  </span>
                  {item.checkedAt && <span className="text-meta text-subtle">{dateTime.format(new Date(item.checkedAt))}</span>}
                  {signedOut ? (
                    <button type="button" onClick={() => signIn.signIn(tenant.id, ['graph', 'exchange'])} className={buttonClass.outline}>
                      <LogIn className="size-3.5" aria-hidden="true" />
                      Aanmelden
                    </button>
                  ) : (
                    <button
                      type="button"
                      onClick={() => void runOne(tenant, followers.current.signal)}
                      disabled={item.status === 'running' || item.status === 'waiting'}
                      className={buttonClass.ghost}
                    >
                      <RefreshCw className="size-3.5" aria-hidden="true" />
                      Opnieuw
                    </button>
                  )}
                </div>
                {item.checks.length > 0 && (
                  <div className="mt-2.5 grid grid-cols-2 gap-2 md:grid-cols-5">
                    {MORNING_CHECKS.map(({ check, label }) => {
                      const result = item.checks.find((c) => c.check === check);
                      if (!result) return null;
                      const evidence = evidenceOf(result);
                      const fresh = newKeys(result, item.baseline.find((c) => c.check === check) ?? null);
                      const { tone, label: toneLabel } = signalTone(result);
                      const Icon = TONE[tone].icon;
                      const id = `${tenant.id}-${check}`;
                      const count = `${evidence.total}${evidence.truncated ? '+' : ''}`;
                      return (
                        <button
                          key={check}
                          type="button"
                          aria-expanded={open === id}
                          aria-controls={`${id}-list`}
                          aria-label={`${label}: ${evidence.notChecked ? 'niet gecontroleerd' : count}${fresh.size > 0 ? `, waarvan ${fresh.size} nieuw` : ''}, ${toneLabel.toLowerCase()}`}
                          onClick={() => setOpen(open === id ? null : id)}
                          className={cx(
                            'flex min-w-0 flex-col items-start gap-0.5 rounded-xl border px-3 py-2 text-left transition duration-150 hover:bg-raised/60',
                            open === id ? 'border-accent/60' : 'border-line',
                          )}
                        >
                          <span className="truncate text-meta text-muted">{label}</span>
                          <span className="flex items-center gap-1.5">
                            <Icon className={cx('size-4', TONE[tone].className)} aria-hidden="true" />
                            <span className="text-lg font-semibold text-fg tabular-nums">{evidence.notChecked ? '–' : count}</span>
                            {fresh.size > 0 && (
                              <span className="rounded-sm bg-accent/15 px-1 text-micro font-medium text-accent">{fresh.size} nieuw</span>
                            )}
                          </span>
                          <span className={cx('text-meta', TONE[tone].className)}>{toneLabel}</span>
                        </button>
                      );
                    })}
                  </div>
                )}
                {item.checks.map((result) => {
                  const id = `${tenant.id}-${result.check}`;
                  if (open !== id) return null;
                  const evidence = evidenceOf(result);
                  const fresh = newKeys(result, item.baseline.find((c) => c.check === result.check) ?? null);
                  const target = (entry: MorningItem) => {
                    const upn = typeof entry.upn === 'string' ? entry.upn : '';
                    if ((result.check === 'morning.forwarding' || result.check === 'morning.riskyusers') && upn)
                      return () => onOpenUser(tenant.id, upn);
                    if (result.check === 'morning.noncompliant')
                      return () => onOpenAction(tenant.id, 'intune.devices.list', { Compliance: 'noncompliant' });
                    if (result.check === 'morning.licenses') return () => onOpenAction(tenant.id, 'entra.licenses.summary', {});
                    return null;
                  };
                  return (
                    <div key={id} id={`${id}-list`} className="mt-2 rounded-lg border border-line-subtle bg-well/40 px-3 py-2 text-xs">
                      {evidence.notChecked ? (
                        <p className="text-muted">Niet gecontroleerd: {evidence.reason}</p>
                      ) : result.status === 'Error' ? (
                        <p className="text-risk-destructive">{result.summary}</p>
                      ) : evidence.items.length === 0 ? (
                        <p className="text-muted">{result.summary}</p>
                      ) : (
                        <ul className="space-y-0.5">
                          {evidence.items.map((entry) => {
                            const go = target(entry);
                            const content = (
                              <>
                                {itemText(result.check, entry)}
                                {fresh.has(entry.key) && (
                                  <span className="ml-1.5 rounded-sm bg-accent/15 px-1 text-micro font-medium text-accent">Nieuw</span>
                                )}
                              </>
                            );
                            return (
                              <li key={entry.key}>
                                {go ? (
                                  <button type="button" onClick={go} className="text-left text-fg-2 hover:text-accent hover:underline">
                                    {content}
                                  </button>
                                ) : (
                                  <span className="text-fg-2">{content}</span>
                                )}
                              </li>
                            );
                          })}
                        </ul>
                      )}
                      {evidence.total > evidence.items.length && (
                        <p className="mt-1 text-subtle">en {evidence.total - evidence.items.length} meer</p>
                      )}
                    </div>
                  );
                })}
              </li>
            );
          })}
        </ul>
      )}
    </section>
  );
}
