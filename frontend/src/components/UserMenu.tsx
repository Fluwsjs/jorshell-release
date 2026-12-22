import { useState } from 'react';
import { Check, Monitor, Moon, RefreshCw, Sun } from 'lucide-react';
import { api } from '../api';
import type { SessionInfo } from '../types';
import { usePopover } from '../lib/usePopover';
import { useTheme, type ThemeChoice } from '../lib/theme';
import { cx } from '../lib/util';
import { Avatar, menuItemClass, popoverClass } from './ui';
import { UPDATE_CHECKED_EVENT } from './UpdateNotice';

const THEMES: { choice: ThemeChoice; label: string; icon: typeof Sun }[] = [
  { choice: 'system', label: 'Volgt Windows', icon: Monitor },
  { choice: 'light', label: 'Licht', icon: Sun },
  { choice: 'dark', label: 'Donker', icon: Moon },
];

/** The person working, with the theme and the version of JorShell. place: where the menu opens. */
export function UserMenu({ session, place }: { session: SessionInfo; place: string }) {
  const [theme, , setTheme] = useTheme();
  const { open, setOpen, ref } = usePopover();
  const [update, setUpdate] = useState<
    { kind: 'idle' } | { kind: 'checking' } | { kind: 'done'; text: string; tone: 'ok' | 'new' | 'muted' }
  >({
    kind: 'idle',
  });

  const checkForUpdates = () => {
    setUpdate({ kind: 'checking' });
    api
      .updateStatus(true)
      .then((status) => {
        window.dispatchEvent(new CustomEvent(UPDATE_CHECKED_EVENT, { detail: status }));
        if (status.available) {
          setUpdate({ kind: 'done', text: `Versie ${status.latestVersion} is beschikbaar.`, tone: 'new' });
          setOpen(false);
        } else if (status.installed && status.latestVersion) {
          setUpdate({ kind: 'done', text: 'Je hebt de nieuwste versie.', tone: 'ok' });
        } else {
          setUpdate({ kind: 'done', text: status.message ?? 'Geen updategegevens.', tone: 'muted' });
        }
      })
      .catch((error: unknown) =>
        setUpdate({ kind: 'done', text: error instanceof Error ? error.message : 'Controleren is mislukt.', tone: 'muted' }),
      );
  };
  // DESKTOP-123\jordy -> jordy: the computer is shown in the menu.
  const name = session.user.includes('\\') ? session.user.slice(session.user.lastIndexOf('\\') + 1) : session.user;

  return (
    <div ref={ref} className="relative shrink-0">
      <button
        type="button"
        onClick={() => setOpen((value) => !value)}
        aria-expanded={open}
        aria-haspopup="menu"
        aria-label={`Account en instellingen (${name})`}
        data-tip={`Je werkt als ${session.user} op ${session.computer}`}
        className={cx('flex size-8 items-center justify-center rounded-md transition-colors hover:bg-raised', open && 'bg-raised')}
      >
        <Avatar name={name} className="size-6 text-micro" />
      </button>
      {open && (
        <div role="menu" className={cx(popoverClass, place, 'w-56 p-1.5')}>
          <div className="flex items-center gap-3 px-2.5 py-2">
            <Avatar name={name} className="size-9 text-xs" />
            <div className="min-w-0">
              <p className="truncate text-dense font-semibold text-fg">{name}</p>
              <p className="truncate text-xs text-muted">{session.computer}</p>
            </div>
          </div>
          <div className="my-1 border-t border-line" />
          <p className="eyebrow px-2.5 pt-1.5 pb-1">Thema</p>
          {THEMES.map(({ choice, label, icon: Icon }) => (
            <button
              key={choice}
              type="button"
              role="menuitemradio"
              aria-checked={theme === choice}
              onClick={() => setTheme(choice)}
              className={menuItemClass}
            >
              <Icon className="size-4 text-muted" aria-hidden="true" />
              <span className="flex-1">{label}</span>
              {theme === choice && <Check className="size-4 text-accent" aria-hidden="true" />}
            </button>
          ))}
          <div className="my-1 border-t border-line" />
          <button type="button" role="menuitem" onClick={checkForUpdates} disabled={update.kind === 'checking'} className={menuItemClass}>
            <RefreshCw className={cx('size-4 text-muted', update.kind === 'checking' && 'animate-spin')} aria-hidden="true" />
            <span className="flex-1">{update.kind === 'checking' ? 'Controleren…' : 'Controleren op updates'}</span>
          </button>
          {update.kind === 'done' && (
            <p
              role="status"
              className={cx(
                'px-2.5 pb-1 text-xs',
                update.tone === 'ok' ? 'text-risk-read' : update.tone === 'new' ? 'text-accent' : 'text-muted',
              )}
            >
              {update.text}
            </p>
          )}
          <p className="px-2.5 py-1.5 text-xs text-subtle">JorShell {session.version} · alleen op deze computer</p>
        </div>
      )}
    </div>
  );
}
