import { Fragment, useEffect, useMemo, useRef, useState } from 'react';
import { CircleCheck, Copy, LoaderCircle, Terminal } from 'lucide-react';
import type { LogLevel, RunEvent } from '../types';
import { cx, formatTime } from '../lib/util';
import { EmptyState } from './EmptyState';

type LevelFilter = 'all' | 'warn' | 'error';

const LEVEL: Record<LogLevel, { label: string; text: string; row: string }> = {
  Info: { label: 'INFO', text: 'text-muted', row: '' },
  Warn: { label: 'LET OP', text: 'text-risk-change', row: 'bg-risk-change/6' },
  Error: { label: 'FOUT', text: 'text-risk-destructive', row: 'bg-risk-destructive/8' },
};

const FILTERS: { value: LevelFilter; label: string; levels: LogLevel[] }[] = [
  { value: 'all', label: 'Alles', levels: ['Info', 'Warn', 'Error'] },
  { value: 'warn', label: 'Let op en fouten', levels: ['Warn', 'Error'] },
  { value: 'error', label: 'Fouten', levels: ['Error'] },
];

const asText = (entry: RunEvent) => `${formatTime(entry.timestamp)}  ${LEVEL[entry.level].label.padEnd(6)}  ${entry.message}`;

/** The live log of a run: filter on level, a divider where a workflow step starts, copy all. */
export function RunLog({ entries, running = false }: { entries: RunEvent[]; running?: boolean }) {
  const [filter, setFilter] = useState<LevelFilter>('all');
  const [copied, setCopied] = useState(false);
  const [copyError, setCopyError] = useState(false);
  const endRef = useRef<HTMLDivElement>(null);

  const counts = useMemo(() => {
    const result: Record<LevelFilter, number> = { all: entries.length, warn: 0, error: 0 };
    for (const entry of entries) {
      if (entry.level !== 'Info') result.warn++;
      if (entry.level === 'Error') result.error++;
    }
    return result;
  }, [entries]);
  const levels = FILTERS.find((f) => f.value === filter)?.levels ?? [];
  const shown = entries.filter((entry) => levels.includes(entry.level));

  useEffect(() => {
    if (filter === 'all') endRef.current?.scrollIntoView({ block: 'end' });
  }, [entries.length, filter]);

  if (entries.length === 0 && running) {
    // The run is busy but has not written anything yet: waiting, not empty.
    return (
      <div role="status" className="flex items-center justify-center gap-2 px-6 py-16 text-body text-muted">
        <LoaderCircle className="size-4 text-accent motion-safe:animate-spin" aria-hidden="true" />
        Wachten op de eerste logregel…
      </div>
    );
  }
  if (entries.length === 0) {
    return (
      <EmptyState icon={Terminal} title="Nog geen logregels">
        Tijdens een run verschijnt de log hier live.
      </EmptyState>
    );
  }

  const copy = () => {
    navigator.clipboard
      .writeText(shown.map(asText).join('\n'))
      .then(() => {
        setCopyError(false);
        setCopied(true);
        window.setTimeout(() => setCopied(false), 2000);
      })
      .catch(() => setCopyError(true));
  };

  return (
    <div className="flex min-h-full flex-col">
      <div className="sticky top-0 z-1 flex flex-wrap items-center gap-2 border-b border-raised bg-panel px-4 py-1.5">
        <div role="group" aria-label="Logniveau" className="flex items-center rounded-md border border-line p-0.5">
          {FILTERS.map(({ value, label }) => (
            <button
              key={value}
              type="button"
              aria-pressed={filter === value}
              onClick={() => setFilter(value)}
              className={cx(
                'flex h-6 items-center gap-1.5 rounded-sm px-2 text-xs transition',
                filter === value ? 'bg-raised font-medium text-fg' : 'text-muted hover:text-fg-2',
              )}
            >
              {label}
              <span
                className={cx(
                  'rounded-sm px-1 text-micro tabular-nums',
                  value === 'error' && counts.error > 0
                    ? 'bg-risk-destructive/15 text-risk-destructive'
                    : value === 'warn' && counts.warn > 0
                      ? 'bg-risk-change/15 text-risk-change'
                      : 'bg-line text-fg-3',
                )}
              >
                {counts[value].toLocaleString('nl-NL')}
              </span>
            </button>
          ))}
        </div>
        <div className="flex-1" />
        {copyError && (
          <span role="alert" className="text-xs text-risk-destructive">
            Kopiëren lukte niet; selecteer de regels en kopieer ze zelf.
          </span>
        )}
        <button
          type="button"
          onClick={copy}
          disabled={shown.length === 0}
          className="flex h-7 items-center gap-1.5 rounded-md px-2 text-xs text-muted transition enabled:hover:bg-raised enabled:hover:text-fg disabled:opacity-50"
        >
          {copied ? (
            <CircleCheck className="pop size-3.5 text-risk-read" aria-hidden="true" />
          ) : (
            <Copy className="size-3.5" aria-hidden="true" />
          )}
          {copied ? 'Gekopieerd' : filter === 'all' ? 'Alles kopiëren' : 'Deze regels kopiëren'}
        </button>
      </div>

      {shown.length === 0 ? (
        <p className="px-4 py-6 text-center text-xs text-muted">
          {filter === 'error' ? 'Geen fouten in deze run.' : 'Geen waarschuwingen of fouten in deze run.'}
        </p>
      ) : (
        <div className="py-1 font-mono text-xs leading-6" aria-live="polite">
          {shown.map((entry) => (
            <Fragment key={entry.seq}>
              {filter === 'all' && entry.step?.status === 'Running' ? (
                <div className="mt-2 mb-0.5 flex items-center gap-3 px-4 text-subtle first:mt-0">
                  <span className="shrink-0 tabular-nums">{formatTime(entry.timestamp)}</span>
                  <span className="font-sans text-meta font-medium text-fg-3">
                    Stap {entry.step.number} · {entry.step.name}
                  </span>
                  <span className="h-px flex-1 bg-line" aria-hidden="true" />
                </div>
              ) : (
                <div className={cx('flex gap-3 px-4', LEVEL[entry.level].row)}>
                  <span className="shrink-0 text-subtle tabular-nums">{formatTime(entry.timestamp)}</span>
                  <span className={cx('w-12 shrink-0 font-semibold', LEVEL[entry.level].text)}>{LEVEL[entry.level].label}</span>
                  <span className="min-w-0 break-words whitespace-pre-wrap text-fg-2">{entry.message}</span>
                </div>
              )}
            </Fragment>
          ))}
          <div ref={endRef} />
        </div>
      )}
    </div>
  );
}
