import { useState } from 'react';
import { Check, ChevronDown, Monitor, Moon, RefreshCw, Rocket, Search, ShieldCheck, Sun } from 'lucide-react';
import { api } from '../api';
import type { ConnectionTestRun, RunRecord, SessionInfo, Tenant, UpdateChannel } from '../types';
import { usePopover } from '../lib/usePopover';
import type { SignInControl } from '../lib/useSignIn';
import { ConnectionPill } from './ConnectionPill';
import { Logo, Wordmark } from './Logo';
import { RunsIndicator } from './RunsIndicator';
import { TenantSwitcher } from './TenantSwitcher';
import { useTheme, type ThemeChoice } from '../lib/theme';
import { cx } from '../lib/util';
import { Avatar, kbdClass, menuItemClass, popoverClass } from './ui';
import { UPDATE_CHECKED_EVENT, UpdateNotice } from './UpdateNotice';

interface Props {
  session: SessionInfo;
  tenants: Tenant[];
  tenant: Tenant | null;
  testing: boolean;
  signIn: SignInControl;
  onSelectTenant: (id: string) => void;
  onManageTenants: () => void;
  onHome?: () => void;
  onOpenSearch?: () => void;
  onTest?: () => Promise<ConnectionTestRun>;
  runsKey?: string;
  onOpenRun?: (run: RunRecord) => void;
}

/**
 * One row at every window width: JorShell and the active tenant on the left, the search in the
 * middle, the connection, runs, update and account on the right. In narrow windows labels give way
 * to their icons rather than the bar wrapping onto a second row.
 */
export function TopBar({
  session,
  tenants,
  tenant,
  testing,
  signIn,
  onSelectTenant,
  onManageTenants,
  onHome,
  onOpenSearch,
  onTest,
  runsKey,
  onOpenRun,
}: Props) {
  const brand = (
    <>
      <Logo className="size-7" />
      <span className="hidden md:inline">
        <Wordmark />
      </span>
    </>
  );
  return (
    <header className="flex h-13 shrink-0 items-center gap-2 border-b border-line bg-panel px-3">
      {onHome ? (
        <button
          type="button"
          onClick={onHome}
          aria-label="JorShell, naar Start"
          title={`JorShell ${session.version}`}
          className="flex h-9 shrink-0 items-center gap-2.5 rounded-lg px-1.5 transition hover:bg-raised"
        >
          {brand}
        </button>
      ) : (
        <div className="flex h-9 shrink-0 items-center gap-2.5 px-1.5" title={`JorShell ${session.version}`}>
          {brand}
        </div>
      )}
      <span className="mx-1 h-6 w-px shrink-0 bg-line" aria-hidden="true" />

      {tenant ? (
        <TenantSwitcher tenants={tenants} active={tenant} signIn={signIn} onSelect={onSelectTenant} onManage={onManageTenants} />
      ) : (
        <span className="text-body text-muted">Nog geen tenant</span>
      )}

      <div className="flex min-w-0 flex-1 justify-center px-2">
        {onOpenSearch && (
          <button
            type="button"
            onClick={onOpenSearch}
            aria-label="Zoek acties, gebruikers en groepen (Ctrl+K)"
            aria-keyshortcuts="Control+K"
            title="Zoeken (Ctrl+K)"
            className="flex h-9 w-full max-w-[520px] min-w-9 items-center gap-2.5 rounded-lg border border-line bg-canvas px-2.5 text-body text-subtle transition hover:border-line-strong hover:bg-raised hover:text-muted"
          >
            <Search className="size-4 shrink-0" aria-hidden="true" />
            <span className="hidden flex-1 truncate text-left sm:block">Zoek acties, gebruikers, groepen…</span>
            <kbd className={cx(kbdClass, 'hidden md:block')}>Ctrl K</kbd>
          </button>
        )}
      </div>

      <div className="flex shrink-0 items-center gap-1.5">
        {tenant && onTest && (
          <ConnectionPill tenant={tenant} signIn={signIn} testing={testing} onTest={onTest} onManage={onManageTenants} />
        )}
        {runsKey !== undefined && onOpenRun && <RunsIndicator refreshKey={runsKey} onOpen={onOpenRun} />}
        <UpdateNotice />
        <UserMenu session={session} />
      </div>
    </header>
  );
}

const THEMES: { choice: ThemeChoice; label: string; icon: typeof Sun }[] = [
  { choice: 'system', label: 'Volgt Windows', icon: Monitor },
  { choice: 'light', label: 'Licht', icon: Sun },
  { choice: 'dark', label: 'Donker', icon: Moon },
];

/** The person working, with the theme and the version of JorShell. */
const CHANNELS: { choice: UpdateChannel; label: string; hint: string; icon: typeof Sun }[] = [
  { choice: 'stable', label: 'Stabiel', hint: 'Alleen uitgebrachte versies', icon: ShieldCheck },
  { choice: 'beta', label: 'Bèta', hint: 'Nieuwe versies eerder, om te testen', icon: Rocket },
];

function UserMenu({ session }: { session: SessionInfo }) {
  const [theme, , setTheme] = useTheme();
  const { open, setOpen, ref } = usePopover();
  const [update, setUpdate] = useState<
    { kind: 'idle' } | { kind: 'checking' } | { kind: 'done'; text: string; tone: 'ok' | 'new' | 'muted' }
  >({
    kind: 'idle',
  });
  const [channel, setChannel] = useState(session.updateChannel);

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
  // Back to stable never downgrades: the check then simply finds no newer version.
  const chooseChannel = (choice: UpdateChannel) => {
    if (choice === channel) return;
    setUpdate({ kind: 'checking' });
    api
      .setUpdateChannel(choice)
      .then((changed) => {
        setChannel(changed.channel);
        checkForUpdates();
      })
      .catch((error: unknown) =>
        setUpdate({ kind: 'done', text: error instanceof Error ? error.message : 'Het kanaal is niet gewijzigd.', tone: 'muted' }),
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
        title={`Je werkt als ${session.user} op ${session.computer}`}
        className="flex h-9 items-center gap-1 rounded-lg pr-1.5 pl-1 transition hover:bg-raised"
      >
        <Avatar name={name} className="size-7" />
        <ChevronDown className={cx('size-3.5 text-muted transition', open && 'rotate-180')} aria-hidden="true" />
      </button>
      {open && (
        <div role="menu" className={cx(popoverClass, 'top-full right-0 mt-1.5 w-64 origin-top-right p-1.5')}>
          <div className="flex items-center gap-3 px-2.5 py-2">
            <Avatar name={name} className="size-9 text-xs" />
            <div className="min-w-0">
              <p className="truncate text-body font-semibold text-fg">{name}</p>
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
          {channel && (
            <>
              <div className="my-1 border-t border-line" />
              <p className="eyebrow px-2.5 pt-1.5 pb-1">Updatekanaal</p>
              {CHANNELS.map(({ choice, label, hint, icon: Icon }) => (
                <button
                  key={choice}
                  type="button"
                  role="menuitemradio"
                  aria-checked={channel === choice}
                  disabled={update.kind === 'checking'}
                  onClick={() => chooseChannel(choice)}
                  className={menuItemClass}
                >
                  <Icon className="size-4 text-muted" aria-hidden="true" />
                  <span className="flex-1">
                    {label}
                    <span className="block text-xs text-muted">{hint}</span>
                  </span>
                  {channel === choice && <Check className="size-4 text-accent" aria-hidden="true" />}
                </button>
              ))}
            </>
          )}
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
