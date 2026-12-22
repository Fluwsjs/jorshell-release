import { useCallback, useEffect, useRef, useState } from 'react';
import { ArrowUpCircle, LoaderCircle, RefreshCw } from 'lucide-react';
import { api } from '../api';
import type { UpdateStatus } from '../types';
import { formatDateTime } from '../lib/connection';
import { cx } from '../lib/util';
import { buttonClass, popoverClass } from './ui';

const CHECK_EVERY_MS = 60 * 60 * 1000;

/** Fired with a fresh UpdateStatus when someone checks for updates by hand (the user menu). */
export const UPDATE_CHECKED_EVENT = 'jorshell:update-checked';

type Phase =
  | { kind: 'idle' }
  | { kind: 'installing' }
  | { kind: 'installed'; version: string }
  | { kind: 'restarting'; version: string }
  | { kind: 'error'; message: string };

/**
 * Shows a newer release of an installed JorShell and installs it after a click. place: where the panel
 * opens; collapsed: in the narrow sidebar, only the icon.
 */
export function UpdateNotice({ place, collapsed = false }: { place: string; collapsed?: boolean }) {
  const [status, setStatus] = useState<UpdateStatus | null>(null);
  const [open, setOpen] = useState(false);
  const [phase, setPhase] = useState<Phase>({ kind: 'idle' });
  const panel = useRef<HTMLDivElement>(null);

  const check = useCallback((force = false) => {
    api
      .updateStatus(force)
      .then(setStatus)
      .catch(() => {
        // No update information is no reason to bother anyone.
      });
  }, []);

  useEffect(() => {
    check();
    const timer = window.setInterval(() => check(), CHECK_EVERY_MS);
    const checked = (event: Event) => {
      const fresh = (event as CustomEvent<UpdateStatus>).detail;
      setStatus(fresh);
      if (fresh.available) setOpen(true);
    };
    window.addEventListener(UPDATE_CHECKED_EVENT, checked);
    return () => {
      window.clearInterval(timer);
      window.removeEventListener(UPDATE_CHECKED_EVENT, checked);
    };
  }, [check]);

  useEffect(() => {
    if (!open) return;
    const close = (event: MouseEvent) => {
      if (panel.current && !panel.current.contains(event.target as Node)) setOpen(false);
    };
    const escape = (event: KeyboardEvent) => event.key === 'Escape' && setOpen(false);
    document.addEventListener('mousedown', close);
    document.addEventListener('keydown', escape);
    return () => {
      document.removeEventListener('mousedown', close);
      document.removeEventListener('keydown', escape);
    };
  }, [open]);

  const install = () => {
    setPhase({ kind: 'installing' });
    api
      .installUpdate()
      .then((result) => setPhase({ kind: 'installed', version: result.version }))
      .catch((error: unknown) => setPhase({ kind: 'error', message: error instanceof Error ? error.message : String(error) }));
  };

  const restart = (version: string) => {
    setPhase({ kind: 'restarting', version });
    api
      .restart()
      .catch(() => {
        // The server closes right after answering; a lost answer is expected.
      })
      .finally(() => {
        const started = Date.now();
        const poll = window.setInterval(() => {
          api
            .health()
            .then((health) => {
              if (health.version === version) {
                window.clearInterval(poll);
                window.location.reload();
              }
            })
            .catch(() => {
              // Still restarting.
            });
          if (Date.now() - started > 90_000) {
            window.clearInterval(poll);
            setPhase({ kind: 'error', message: 'JorShell is niet teruggekomen. Start JorShell opnieuw via het Startmenu.' });
          }
        }, 1500);
      });
  };

  if (!status?.installed || (!status.available && phase.kind === 'idle')) return null;

  const busy = phase.kind === 'installing' || phase.kind === 'restarting';
  const label =
    phase.kind === 'restarting'
      ? 'Herstarten…'
      : phase.kind === 'installed'
        ? 'Klaar om te herstarten'
        : `Versie ${status.latestVersion} beschikbaar`;
  return (
    <div ref={panel} className="relative shrink-0">
      <button
        type="button"
        onClick={() => setOpen((value) => !value)}
        aria-expanded={open}
        aria-label={collapsed ? label : undefined}
        data-tip={collapsed ? label : undefined}
        data-tip-side="right"
        className={cx(
          'flex h-8 w-full items-center gap-2 rounded-md text-xs font-medium text-accent transition-colors hover:bg-raised',
          collapsed ? 'justify-center' : 'px-2.5',
        )}
      >
        {busy ? (
          <LoaderCircle className="size-4 animate-spin" aria-hidden="true" />
        ) : (
          <ArrowUpCircle className="size-4 shrink-0" aria-hidden="true" />
        )}
        {!collapsed && <span className="truncate">{label}</span>}
      </button>

      {open && (
        <div role="dialog" aria-label="JorShell bijwerken" className={cx(popoverClass, place, 'w-96 p-4 text-body')}>
          <h2 className="font-semibold text-fg">JorShell {status.latestVersion}</h2>
          <p className="mt-0.5 text-xs text-muted">
            Je gebruikt {status.currentVersion}.{status.publishedAt && <> Uitgebracht {formatDateTime(status.publishedAt)}.</>}
          </p>
          {status.notes && (
            <div className="mt-3 max-h-60 overflow-y-auto rounded-md bg-canvas px-3 py-2 text-xs whitespace-pre-wrap text-fg-2">
              {status.notes}
            </div>
          )}
          <p className="mt-3 text-xs text-muted">
            De nieuwe versie komt naast de huidige. Je instellingen, tenants en gegevens blijven staan. Na het herstarten meld je je opnieuw
            aan bij je tenants.
          </p>

          {phase.kind === 'error' && <p className="mt-3 text-xs text-risk-destructive">{phase.message}</p>}

          <div className="mt-4 flex items-center gap-2">
            {phase.kind === 'installed' || phase.kind === 'restarting' ? (
              <button type="button" disabled={busy} onClick={() => restart(phase.version)} className={buttonClass.primary}>
                <RefreshCw className="size-3.5" aria-hidden="true" />
                {phase.kind === 'restarting' ? 'Herstarten…' : 'Nu herstarten'}
              </button>
            ) : (
              <button type="button" disabled={busy} onClick={install} className={buttonClass.primary}>
                {busy ? (
                  <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
                ) : (
                  <ArrowUpCircle className="size-3.5" aria-hidden="true" />
                )}
                {busy ? 'Downloaden en controleren…' : 'Bijwerken'}
              </button>
            )}
            <button type="button" onClick={() => setOpen(false)} className={buttonClass.ghost}>
              Later
            </button>
          </div>
        </div>
      )}
    </div>
  );
}
