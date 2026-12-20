import { useCallback, useEffect, useRef, useState } from 'react';
import { Activity, Square } from 'lucide-react';
import { api } from '../api';
import type { RunRecord } from '../types';
import { formatDateTime } from '../lib/connection';
import { usePopover } from '../lib/usePopover';
import { cx } from '../lib/util';
import { buttonClass, popoverClass, RunStatusBadge } from './ui';

/** Checks more often while something runs. */
const BUSY_MS = 3000;
const IDLE_MS = 15000;
/** How long the finished signal stays (it stays while the pointer or focus is on it). */
const FINISHED_MS = 6000;

interface Props {
  /** Changes when this page starts or finishes a run: then the list is read again at once. */
  refreshKey: string;
  onOpen: (run: RunRecord) => void;
}

/**
 * The runs that are busy now, in every tenant: an activity icon with an amber counter in the top
 * bar and a list to open or stop them. Hidden while nothing runs. A run that ends shows its result
 * next to it for a moment, so it is seen from any screen; a click opens it.
 */
export function RunsIndicator({ refreshKey, onOpen }: Props) {
  const { open, setOpen, ref } = usePopover();
  const [runs, setRuns] = useState<RunRecord[]>([]);
  const [stopping, setStopping] = useState<string[]>([]);
  const [finished, setFinished] = useState<{ run: RunRecord; others: number } | null>(null);
  const [holding, setHolding] = useState(false);
  // null until the first answer: runs that were already gone before do not count as finished.
  const seen = useRef<RunRecord[] | null>(null);

  const load = useCallback(() => {
    api
      .runningRuns()
      .then((now) => {
        const before = seen.current;
        seen.current = now;
        setRuns(now);
        const ended = (before ?? []).filter((run) => !now.some((other) => other.runId === run.runId));
        if (ended.length === 0) return;
        // The result is in the run itself. A stopped run is not announced: you stopped it yourself.
        return Promise.all(ended.map((run) => api.run(run.tenant, run.runId))).then((answers) => {
          const done = answers.map((answer) => answer.run).filter((run) => run.status === 'success' || run.status === 'failed');
          const shown = done.find((run) => run.status === 'failed') ?? done[0];
          if (shown) setFinished({ run: shown, others: done.length - 1 });
        });
      })
      .catch(() => undefined);
  }, []);

  useEffect(() => {
    if (!finished || holding) return;
    const timer = window.setTimeout(() => setFinished(null), FINISHED_MS);
    return () => window.clearTimeout(timer);
  }, [finished, holding]);

  const busy = runs.length > 0;
  useEffect(() => {
    load();
    const timer = window.setInterval(load, busy ? BUSY_MS : IDLE_MS);
    return () => window.clearInterval(timer);
  }, [load, busy, refreshKey]);

  // The list closes when the last run ends: the button goes away with it.
  useEffect(() => {
    if (!busy) setOpen(false);
  }, [busy, setOpen]);

  const label = `${runs.length} ${runs.length === 1 ? 'run' : 'runs'} bezig`;
  const finishedName = finished && finished.run.actionName + (finished.others > 0 ? ` en ${finished.others} meer` : '');

  return (
    <div className="contents">
      {/* Read out by screen readers; always there, so the message is not missed. */}
      <span role="status" className="sr-only">
        {finished && `Run ${finished.run.status === 'failed' ? 'mislukt' : 'gereed'}: ${finishedName}`}
      </span>
      {finished && (
        <button
          type="button"
          key={finished.run.runId}
          data-tip={`${finished.run.actionName} · ${finished.run.tenantName} · openen`}
          onClick={() => {
            setFinished(null);
            setHolding(false);
            onOpen(finished.run);
          }}
          onMouseEnter={() => setHolding(true)}
          onMouseLeave={() => setHolding(false)}
          onFocus={() => setHolding(true)}
          onBlur={() => setHolding(false)}
          className="pop-in flex h-9 max-w-72 shrink-0 items-center gap-2 rounded-lg border border-line px-2.5 transition hover:border-line-strong hover:bg-raised"
        >
          <RunStatusBadge status={finished.run.status} />
          <span className="truncate text-xs text-fg-2">{finishedName}</span>
        </button>
      )}
      {busy && (
        <div ref={ref} className="relative shrink-0">
          <button
            type="button"
            aria-label={label}
            data-tip={label}
            aria-haspopup="dialog"
            aria-expanded={open}
            onClick={() => {
              if (!open) load();
              setOpen((value) => !value);
            }}
            className="relative grid size-9 place-items-center rounded-lg border border-line text-fg-3 transition hover:border-line-strong hover:bg-raised hover:text-fg"
          >
            <Activity className="size-4 text-risk-change" strokeWidth={1.75} aria-hidden="true" />
            <span
              key={runs.length}
              className="pop absolute -top-1.5 -right-1.5 grid h-4.5 min-w-4.5 place-items-center rounded-full bg-risk-change px-1 text-micro font-semibold text-on-risk ring-2 ring-panel"
            >
              {runs.length}
            </span>
          </button>

          {open && (
            <div
              role="dialog"
              aria-label="Lopende runs"
              className={cx(popoverClass, 'top-full right-0 mt-1.5 w-[22rem] origin-top-right p-2')}
            >
              <p className="eyebrow px-2 pt-1.5 pb-1">Lopende runs</p>
              <ul className="divide-y divide-line">
                {runs.map((run) => (
                  <li key={run.runId} className="flex items-center gap-3 px-2 py-2.5">
                    <div className="min-w-0 flex-1">
                      <p className="truncate text-dense font-medium text-fg">
                        {run.actionName}
                        {run.whatIf && <span className="font-normal text-preview"> · preview</span>}
                      </p>
                      <p className="truncate text-xs text-muted">
                        {run.tenantName} · gestart {formatDateTime(run.startedAt)}
                      </p>
                    </div>
                    <button
                      type="button"
                      onClick={() => {
                        setOpen(false);
                        onOpen(run);
                      }}
                      className={buttonClass.secondary}
                    >
                      Openen
                    </button>
                    <button
                      type="button"
                      aria-label={`${run.actionName} stoppen`}
                      data-tip="Stoppen"
                      disabled={stopping.includes(run.runId)}
                      onClick={() => {
                        setStopping((ids) => [...ids, run.runId]);
                        api
                          .cancelRun(run.tenant, run.runId)
                          .catch(() => undefined)
                          .finally(load);
                      }}
                      className="grid size-8 shrink-0 place-items-center rounded-md border border-line text-risk-destructive transition enabled:hover:border-risk-destructive/40 enabled:hover:bg-risk-destructive/10 disabled:opacity-50"
                    >
                      <Square className="size-3.5" aria-hidden="true" />
                    </button>
                  </li>
                ))}
              </ul>
            </div>
          )}
        </div>
      )}
    </div>
  );
}
