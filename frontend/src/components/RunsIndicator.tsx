import { useCallback, useEffect, useState } from 'react';
import { RotateCw, Square } from 'lucide-react';
import { api } from '../api';
import type { RunRecord } from '../types';
import { formatDateTime } from '../lib/connection';
import { usePopover } from '../lib/usePopover';
import { cx } from '../lib/util';
import { buttonClass } from './ui';

/** Checks more often while something runs. */
const BUSY_MS = 3000;
const IDLE_MS = 15000;

interface Props {
  /** Changes when this page starts or finishes a run: then the list is read again at once. */
  refreshKey: string;
  onOpen: (run: RunRecord) => void;
}

/** The runs that are busy now, in every tenant: a counter in the top bar and a list to open or stop them. */
export function RunsIndicator({ refreshKey, onOpen }: Props) {
  const { open, setOpen, ref } = usePopover();
  const [runs, setRuns] = useState<RunRecord[]>([]);
  const [stopping, setStopping] = useState<string[]>([]);

  const load = useCallback(() => {
    api
      .runningRuns()
      .then(setRuns)
      .catch(() => undefined);
  }, []);

  const busy = runs.length > 0;
  useEffect(() => {
    load();
    const timer = window.setInterval(load, busy ? BUSY_MS : IDLE_MS);
    return () => window.clearInterval(timer);
  }, [load, busy, refreshKey]);

  const label = busy ? `${runs.length} ${runs.length === 1 ? 'lopende run' : 'lopende runs'}` : 'Geen lopende runs';

  return (
    <div ref={ref} className="relative shrink-0">
      <button
        type="button"
        aria-label={label}
        title={label}
        aria-haspopup="dialog"
        aria-expanded={open}
        onClick={() => {
          if (!open) load();
          setOpen((value) => !value);
        }}
        className="relative grid size-10 place-items-center rounded-lg border border-line text-fg-3 transition hover:bg-raised hover:text-fg"
      >
        <RotateCw
          className={cx('size-[18px]', busy ? 'motion-safe:animate-[spin_2.4s_linear_infinite]' : 'opacity-50')}
          strokeWidth={1.75}
          aria-hidden="true"
        />
        {busy && (
          <span
            key={runs.length}
            className="pop absolute -top-1.5 -right-1.5 grid h-5 min-w-5 place-items-center rounded-full bg-accent px-1 text-[11px] font-semibold text-on-accent"
          >
            {runs.length}
          </span>
        )}
      </button>

      {open && (
        <div
          role="dialog"
          aria-label="Lopende runs"
          className="pop-in absolute top-full right-0 z-40 mt-1.5 w-[22rem] origin-top-right rounded-xl border border-line bg-card p-2 shadow-(--shadow-pop)"
        >
          <p className="eyebrow px-2 pt-1.5 pb-1">Lopende runs</p>
          {!busy ? (
            <p className="px-2 py-3 text-[13px] text-muted">Er loopt nu niets.</p>
          ) : (
            <ul className="divide-y divide-line">
              {runs.map((run) => (
                <li key={run.runId} className="flex items-center gap-3 px-2 py-2.5">
                  <div className="min-w-0 flex-1">
                    <p className="truncate text-[13px] font-medium text-fg">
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
                    title="Stoppen"
                    disabled={stopping.includes(run.runId)}
                    onClick={() => {
                      setStopping((ids) => [...ids, run.runId]);
                      api
                        .cancelRun(run.tenant, run.runId)
                        .catch(() => undefined)
                        .finally(load);
                    }}
                    className="grid size-8 shrink-0 place-items-center rounded-md border border-line text-risk-destructive transition enabled:hover:bg-risk-destructive/10 disabled:opacity-50"
                  >
                    <Square className="size-3.5" aria-hidden="true" />
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </div>
  );
}
