import { useCallback, useEffect, useRef, useState } from 'react';
import { api } from '../api';
import type { ParameterValue, RunEnd, RunEvent, RunRecord, RunResult, RunStartOptions } from '../types';

/** The run shown in the result panel. */
export interface RunView {
  record: RunRecord;
  events: RunEvent[];
  result: RunResult | null;
  /** Loading the result table failed (the run itself may have succeeded). */
  resultError: string | null;
  cancelling: boolean;
}

export interface RunControl {
  view: RunView | null;
  /** Starts an action (or its preview); throws an ApiError (with field problems or a code) when it cannot start. */
  start: (tenantId: string, action: string, values: Record<string, ParameterValue>, options?: RunStartOptions) => Promise<RunRecord>;
  /** Shows an earlier run (from the history), or follows it when it is still busy. */
  open: (record: RunRecord) => void;
  cancel: () => void;
  clear: () => void;
  /** Goes up every time a run shown here finishes, so the history can reload. */
  finishedCount: number;
}

const POLL_MS = 2000;

function parse<T>(data: unknown): T | null {
  try {
    return typeof data === 'string' ? (JSON.parse(data) as T) : null;
  } catch {
    return null;
  }
}

/** Merges log lines by line number: the backlog and live lines of the stream may overlap. */
function mergeEvents(current: RunEvent[], incoming: RunEvent[]): RunEvent[] {
  const known = new Set(current.map((e) => e.seq));
  const added = incoming.filter((e) => !known.has(e.seq));
  if (added.length === 0) {
    return current;
  }
  return [...current, ...added].sort((a, b) => a.seq - b.seq);
}

/**
 * Runs actions and follows them: the live log arrives over Server-Sent Events; when the
 * stream fails the run is polled instead. Only one run is shown at a time.
 */
export function useRun(): RunControl {
  const [view, setView] = useState<RunView | null>(null);
  const [finishedCount, setFinishedCount] = useState(0);
  // Every open/clear gets a new token: answers for a run that is no longer shown are ignored.
  const token = useRef(0);
  const source = useRef<EventSource | null>(null);
  const timer = useRef<number | null>(null);

  const stopFollowing = useCallback(() => {
    source.current?.close();
    source.current = null;
    if (timer.current !== null) {
      window.clearInterval(timer.current);
      timer.current = null;
    }
  }, []);

  const loadResult = useCallback(async (record: RunRecord, mine: number) => {
    try {
      const result = await api.runResult(record.tenant, record.runId);
      if (token.current === mine) {
        setView((v) => (v ? { ...v, result, resultError: null } : v));
      }
    } catch (error) {
      if (token.current === mine) {
        const message = error instanceof Error ? error.message : 'Het resultaat kon niet worden geladen.';
        setView((v) => (v ? { ...v, resultError: message } : v));
      }
    }
  }, []);

  // Reads the stored run; returns false while it is still busy.
  const refreshRecord = useCallback(
    async (tenantId: string, runId: string, mine: number): Promise<boolean> => {
      const { run, events } = await api.run(tenantId, runId);
      if (token.current !== mine) {
        return true;
      }
      setView((v) => (v ? { ...v, record: run, events: mergeEvents(v.events, events) } : v));
      if (run.status === 'running') {
        return false;
      }
      stopFollowing();
      // A failed workflow keeps the rows of its steps: show them too.
      if (run.status === 'success' || ((run.status === 'failed' || run.status === 'interrupted') && (run.rowCount ?? 0) > 0)) {
        await loadResult(run, mine);
      }
      if (token.current === mine) {
        setView((v) => (v ? { ...v, cancelling: false } : v));
        setFinishedCount((count) => count + 1);
      }
      return true;
    },
    [loadResult, stopFollowing],
  );

  const poll = useCallback(
    (tenantId: string, runId: string, mine: number) => {
      source.current?.close();
      source.current = null;
      if (timer.current !== null) {
        return;
      }
      const tick = () => {
        refreshRecord(tenantId, runId, mine).catch(() => undefined);
      };
      timer.current = window.setInterval(tick, POLL_MS);
      tick();
    },
    [refreshRecord],
  );

  const follow = useCallback(
    (record: RunRecord, mine: number) => {
      const { tenant, runId } = record;
      if (typeof EventSource === 'undefined') {
        poll(tenant, runId, mine);
        return;
      }
      const stream = new EventSource(api.runEventsUrl(tenant, runId), { withCredentials: true });
      source.current = stream;
      stream.addEventListener('log', (message) => {
        const entry = parse<RunEvent>(message.data);
        if (entry && token.current === mine) {
          setView((v) => (v ? { ...v, events: mergeEvents(v.events, [entry]) } : v));
        }
      });
      stream.addEventListener('end', (message) => {
        stream.close();
        if (source.current === stream) {
          source.current = null;
        }
        if (token.current !== mine) {
          return;
        }
        const end = parse<RunEnd>(message.data);
        // A run of another process (a console run) is not streamed: poll it until it ends.
        if (end?.status === 'running') {
          poll(tenant, runId, mine);
          return;
        }
        refreshRecord(tenant, runId, mine)
          .then((done) => {
            if (!done) {
              poll(tenant, runId, mine);
            }
          })
          .catch(() => poll(tenant, runId, mine));
      });
      stream.onerror = () => {
        // The stream broke (server restart, proxy, timeout): fall back to polling.
        if (token.current === mine && source.current === stream) {
          poll(tenant, runId, mine);
        }
      };
    },
    [poll, refreshRecord],
  );

  const open = useCallback(
    (record: RunRecord) => {
      stopFollowing();
      const mine = ++token.current;
      setView({ record, events: [], result: null, resultError: null, cancelling: false });
      if (record.status === 'running') {
        follow(record, mine);
      } else {
        refreshRecord(record.tenant, record.runId, mine).catch((error: unknown) => {
          if (token.current === mine) {
            const message = error instanceof Error ? error.message : 'De run kon niet worden geladen.';
            setView((v) => (v ? { ...v, resultError: message } : v));
          }
        });
      }
    },
    [follow, refreshRecord, stopFollowing],
  );

  const start = useCallback(
    async (tenantId: string, action: string, values: Record<string, ParameterValue>, options?: RunStartOptions) => {
      const record = await api.startRun(tenantId, action, values, options);
      open(record);
      return record;
    },
    [open],
  );

  const cancel = useCallback(() => {
    const current = view?.record;
    if (!current || current.status !== 'running') {
      return;
    }
    setView((v) => (v ? { ...v, cancelling: true } : v));
    api.cancelRun(current.tenant, current.runId).catch(() => {
      setView((v) => (v ? { ...v, cancelling: false } : v));
    });
  }, [view?.record]);

  const clear = useCallback(() => {
    stopFollowing();
    token.current++;
    setView(null);
  }, [stopFollowing]);

  useEffect(() => stopFollowing, [stopFollowing]);

  return { view, start, open, cancel, clear, finishedCount };
}
