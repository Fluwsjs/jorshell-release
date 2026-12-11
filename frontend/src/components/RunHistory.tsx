import { useCallback, useEffect, useRef, useState } from 'react';
import { History, RefreshCw, RotateCcw } from 'lucide-react';
import { HeaderIcon, RunStatusBadge } from './ui';
import { api } from '../api';
import type { ActionManifest, ChangeSummary, RunRecord, Tenant } from '../types';
import { cx, formatDuration } from '../lib/util';
import { RiskBadge, WhatIfBadge } from './Badges';
import { EmptyState } from './EmptyState';
import { ErrorState, moveRowFocus, tableClass, TableSkeleton } from './Table';

const COLUMNS = ['Gestart', 'Actie', 'Status', 'Rijen', 'Duur', 'Via', 'Door', ''];

interface Props {
  tenant: Tenant;
  actions: ActionManifest[];
  /** Changes whenever a run shown in this page finishes: the list reloads. */
  refreshKey: number;
  activeRunId: string | null;
  onOpen: (run: RunRecord) => void;
  onRerun: (run: RunRecord) => void;
}

const dateTime = new Intl.DateTimeFormat('nl-NL', { dateStyle: 'short', timeStyle: 'medium' });

type Load = { kind: 'loading' } | { kind: 'error'; message: string } | { kind: 'ready'; runs: RunRecord[] };

/** "2 gepland", "3 uitgevoerd · 1 overgeslagen": the changes of a preview or an execution. */
function changeLine(changes: ChangeSummary | null, whatIf: boolean): string | null {
  if (!changes) return null;
  if (whatIf) return `${changes.planned} gepland`;
  const parts = [
    changes.done > 0 && `${changes.done} uitgevoerd`,
    changes.skipped > 0 && `${changes.skipped} overgeslagen`,
    changes.failed > 0 && `${changes.failed} mislukt`,
    changes.declined > 0 && `${changes.declined} niet uitgevoerd`,
  ].filter(Boolean);
  return parts.length > 0 ? parts.join(' · ') : 'geen wijzigingen';
}

/** Every run of the active tenant, from the web app and from the console, newest first. */
export function RunHistory({ tenant, actions, refreshKey, activeRunId, onOpen, onRerun }: Props) {
  const [load, setLoad] = useState<Load>({ kind: 'loading' });
  const [reloading, setReloading] = useState(false);

  const reload = useCallback(
    (quiet: boolean) => {
      if (!quiet) setReloading(true);
      let cancelled = false;
      api
        .runs(tenant.id)
        .then((runs) => {
          if (!cancelled) setLoad({ kind: 'ready', runs });
        })
        .catch((error: unknown) => {
          if (!cancelled) setLoad({ kind: 'error', message: error instanceof Error ? error.message : 'Laden is mislukt.' });
        })
        .finally(() => {
          if (!cancelled) setReloading(false);
        });
      return () => {
        cancelled = true;
      };
    },
    [tenant.id],
  );

  useEffect(() => {
    setLoad({ kind: 'loading' });
    return reload(true);
  }, [reload, refreshKey]);

  // Runs that were not in the previous list (a run that just started or finished elsewhere) light up once.
  const seen = useRef<Set<string> | null>(null);
  const [fresh, setFresh] = useState<Set<string>>(() => new Set());
  useEffect(() => {
    if (load.kind !== 'ready') return;
    const ids = new Set(load.runs.map((run) => run.runId));
    setFresh(seen.current ? new Set([...ids].filter((id) => !seen.current?.has(id))) : new Set());
    seen.current = ids;
  }, [load]);
  useEffect(() => {
    seen.current = null;
  }, [tenant.id]);

  // Runs that are still busy (for example in the console) update by themselves.
  const anyRunning = load.kind === 'ready' && load.runs.some((r) => r.status === 'running');
  useEffect(() => {
    if (!anyRunning) return;
    const timer = window.setInterval(() => reload(true), 5000);
    return () => window.clearInterval(timer);
  }, [anyRunning, reload]);

  return (
    <section aria-label="Run-historie" className="flex min-w-0 flex-1 flex-col">
      <div className="flex flex-wrap items-center gap-3 border-b border-line bg-canvas px-6 pt-5 pb-4">
        <HeaderIcon icon={History} />
        <div className="mr-auto min-w-0">
          <h1 className="truncate text-xl leading-7 font-semibold tracking-tight text-fg">Run-historie</h1>
          <p className="mt-0.5 text-[13px] text-muted">{tenant.displayName} · uit de app en de console · de laatste 200 runs</p>
        </div>
        <button
          type="button"
          onClick={() => reload(false)}
          disabled={reloading}
          className="flex h-8 items-center gap-1.5 rounded-md border border-line px-2.5 text-xs text-fg-3 transition enabled:hover:bg-raised disabled:opacity-60"
        >
          <RefreshCw className={cx('size-3.5', reloading && 'animate-spin')} aria-hidden="true" />
          Vernieuwen
        </button>
      </div>

      <div className="min-h-0 flex-1 overflow-auto">
        {load.kind === 'loading' ? (
          <TableSkeleton columns={COLUMNS} label="Runs laden…" />
        ) : load.kind === 'error' ? (
          <ErrorState title="Run-historie niet geladen" message={load.message} onRetry={() => reload(false)} />
        ) : load.runs.length === 0 ? (
          <EmptyState icon={History} title={`Nog geen runs voor ${tenant.displayName}`}>
            Voer een actie uit; elke run verschijnt hier met zijn resultaat en log.
          </EmptyState>
        ) : (
          <table className={tableClass.table} onKeyDown={moveRowFocus}>
            <thead className={tableClass.thead}>
              <tr>
                {COLUMNS.map((label, index) => (
                  <th key={index} scope="col" className={cx(tableClass.th, label === 'Rijen' && 'text-right')}>
                    {label || <span className="sr-only">Acties</span>}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {load.runs.map((run) => {
                const action = actions.find((a) => a.id === run.action);
                // Actions that change open the form again; they still start with a new preview.
                const canRerun = action !== undefined;
                const changes = changeLine(run.changes, run.whatIf);
                const selected = run.runId === activeRunId;
                return (
                  <tr
                    key={run.runId}
                    onClick={() => onOpen(run)}
                    aria-selected={selected}
                    className={cx(
                      'cursor-pointer',
                      selected ? tableClass.rowSelected : tableClass.row,
                      fresh.has(run.runId) && 'row-flash',
                    )}
                  >
                    <td className="border-b border-line/60 px-3 py-1.5 whitespace-nowrap text-fg-3 tabular-nums">
                      {dateTime.format(new Date(run.startedAt))}
                    </td>
                    <td className="max-w-64 border-b border-line/60 px-3 py-1.5">
                      <button
                        type="button"
                        onClick={(event) => {
                          event.stopPropagation();
                          onOpen(run);
                        }}
                        data-row-focus
                        aria-current={selected ? 'true' : undefined}
                        className={cx(tableClass.rowButton, 'block max-w-full truncate font-medium text-fg hover:underline')}
                      >
                        {run.actionName}
                      </button>
                      <span className="flex min-w-0 items-center gap-1.5">
                        {run.risk !== 'read' && <RiskBadge risk={run.risk} />}
                        {run.whatIf && <WhatIfBadge />}
                        <span className="truncate font-mono text-[11px] text-subtle">{run.action}</span>
                      </span>
                    </td>
                    <td className="border-b border-line/60 px-3 py-1.5 whitespace-nowrap">
                      <span title={run.error ?? undefined}>
                        <RunStatusBadge status={run.status} />
                      </span>
                      {changes && <span className="mt-0.5 block text-[11px] text-subtle">{changes}</span>}
                    </td>
                    <td className="border-b border-line/60 px-3 py-1.5 text-right text-fg-3 tabular-nums">
                      {run.rowCount === null ? '–' : run.rowCount.toLocaleString('nl-NL')}
                    </td>
                    <td className="border-b border-line/60 px-3 py-1.5 whitespace-nowrap text-fg-3 tabular-nums">
                      {run.durationMs === null ? '–' : formatDuration(run.durationMs)}
                    </td>
                    <td className="border-b border-line/60 px-3 py-1.5 text-muted">{run.source === 'console' ? 'Console' : 'Web'}</td>
                    <td className="border-b border-line/60 px-3 py-1.5 text-muted" title={`${run.account ?? run.user} op ${run.computer}`}>
                      {/* A table cell ignores max-width, so the block inside truncates. DOMAIN\user shows as user. */}
                      <span className="block max-w-40 truncate">{run.account ?? run.user.split('\\').pop()}</span>
                    </td>
                    <td className="border-b border-line/60 px-3 py-1.5 text-right whitespace-nowrap">
                      <button
                        type="button"
                        disabled={!canRerun}
                        onClick={(event) => {
                          event.stopPropagation();
                          onRerun(run);
                        }}
                        title={
                          !canRerun
                            ? 'Deze actie bestaat niet meer'
                            : action.risk === 'read'
                              ? 'Formulier openen met dezelfde parameters'
                              : 'Formulier openen met dezelfde parameters; uitvoeren begint weer met een preview'
                        }
                        className="inline-flex h-7 items-center gap-1.5 rounded-md px-2 text-xs text-muted transition enabled:hover:bg-raised-2 enabled:hover:text-fg disabled:opacity-40"
                      >
                        <RotateCcw className="size-3.5" aria-hidden="true" />
                        Opnieuw
                      </button>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        )}
      </div>
    </section>
  );
}
