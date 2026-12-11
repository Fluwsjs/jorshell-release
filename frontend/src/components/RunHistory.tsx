import { useCallback, useEffect, useState } from 'react';
import { History, LoaderCircle, RefreshCw, RotateCcw, TriangleAlert } from 'lucide-react';
import { api } from '../api';
import type { ActionManifest, ChangeSummary, RunRecord, Tenant } from '../types';
import { cx, formatDuration } from '../lib/util';
import { RiskBadge, WhatIfBadge } from './Badges';
import { EmptyState } from './EmptyState';
import { RunStatusIcon, runStatusLabel } from './ResultPanel';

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

  // Runs that are still busy (for example in the console) update by themselves.
  const anyRunning = load.kind === 'ready' && load.runs.some((r) => r.status === 'running');
  useEffect(() => {
    if (!anyRunning) return;
    const timer = window.setInterval(() => reload(true), 5000);
    return () => window.clearInterval(timer);
  }, [anyRunning, reload]);

  return (
    <section aria-label="Run-historie" className="flex min-w-0 flex-1 flex-col">
      <div className="flex items-center gap-3 border-b border-line/60 px-5 py-3">
        <div className="mr-auto min-w-0">
          <h1 className="truncate text-base font-semibold text-fg">Run-historie</h1>
          <p className="text-xs text-muted">{tenant.displayName} · web en console · de laatste 200 runs</p>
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
          <EmptyState icon={LoaderCircle} title="Runs laden…" />
        ) : load.kind === 'error' ? (
          <EmptyState icon={TriangleAlert} title="Run-historie niet geladen">
            {load.message}
          </EmptyState>
        ) : load.runs.length === 0 ? (
          <EmptyState icon={History} title={`Nog geen runs voor ${tenant.displayName}`}>
            Voer een actie uit; elke run verschijnt hier met zijn resultaat en log.
          </EmptyState>
        ) : (
          <table className="w-full border-separate border-spacing-0 text-[13px]">
            <thead className="sticky top-0 z-10">
              <tr>
                {['Gestart', 'Actie', 'Status', 'Rijen', 'Duur', 'Via', 'Door', ''].map((label, index) => (
                  <th
                    key={index}
                    scope="col"
                    className="h-8 border-b border-line bg-raised px-3 text-left font-medium whitespace-nowrap text-fg-3"
                  >
                    {label}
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
                    className={cx('cursor-pointer', selected ? 'bg-raised' : 'hover:bg-raised/60')}
                  >
                    <td className="border-b border-raised px-3 py-1.5 whitespace-nowrap text-fg-3 tabular-nums">
                      {dateTime.format(new Date(run.startedAt))}
                    </td>
                    <td className="max-w-64 border-b border-raised px-3 py-1.5">
                      <button
                        type="button"
                        onClick={(event) => {
                          event.stopPropagation();
                          onOpen(run);
                        }}
                        className="block max-w-full truncate text-left font-medium text-fg hover:underline"
                      >
                        {run.actionName}
                      </button>
                      <span className="flex min-w-0 items-center gap-1.5">
                        {run.risk !== 'read' && <RiskBadge risk={run.risk} />}
                        {run.whatIf && <WhatIfBadge />}
                        <span className="truncate font-mono text-[11px] text-subtle">{run.action}</span>
                      </span>
                    </td>
                    <td className="border-b border-raised px-3 py-1.5 whitespace-nowrap">
                      <span className="flex items-center gap-1.5 text-fg-3" title={run.error ?? undefined}>
                        <RunStatusIcon status={run.status} />
                        {runStatusLabel(run.status)}
                      </span>
                      {changes && <span className="block pl-5 text-[11px] text-subtle">{changes}</span>}
                    </td>
                    <td className="border-b border-raised px-3 py-1.5 text-right text-fg-3 tabular-nums">
                      {run.rowCount === null ? '–' : run.rowCount.toLocaleString('nl-NL')}
                    </td>
                    <td className="border-b border-raised px-3 py-1.5 whitespace-nowrap text-fg-3 tabular-nums">
                      {run.durationMs === null ? '–' : formatDuration(run.durationMs)}
                    </td>
                    <td className="border-b border-raised px-3 py-1.5 text-muted">{run.source === 'console' ? 'Console' : 'Web'}</td>
                    <td
                      className="border-b border-raised px-3 py-1.5 text-muted"
                      title={`${run.account ?? run.user} op ${run.computer}`}
                    >
                      {/* A table cell ignores max-width, so the block inside truncates. DOMAIN\user shows as user. */}
                      <span className="block max-w-40 truncate">{run.account ?? run.user.split('\\').pop()}</span>
                    </td>
                    <td className="border-b border-raised px-3 py-1.5 text-right whitespace-nowrap">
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
