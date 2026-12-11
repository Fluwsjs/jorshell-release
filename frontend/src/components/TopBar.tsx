import { useState } from 'react';
import { Check, ChevronDown, Monitor, Moon, RefreshCw, Search, Sun } from 'lucide-react';
import { api } from '../api';
import type { ConnectionTestRun, RunRecord, SessionInfo, Tenant } from '../types';
import { usePopover } from '../lib/usePopover';
import type { SignInControl } from '../lib/useSignIn';
import { ConnectionPill } from './ConnectionPill';
import { Logo, Wordmark } from './Logo';
import { RunsIndicator } from './RunsIndicator';
import { TenantSwitcher } from './TenantSwitcher';
import { useTheme, type ThemeChoice } from '../lib/theme';
import { cx } from '../lib/util';
import { Avatar } from './ui';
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
      <Logo className="size-8" />
      <Wordmark />
    </>
  );
  return (
    <header className="flex shrink-0 flex-wrap items-center gap-x-3 gap-y-2 border-b border-line bg-panel px-4 py-2.5">
      {onHome ? (
        <button
          type="button"
          onClick={onHome}
          aria-label="JorShell, naar Start"
          title={`JorShell ${session.version}`}
          className="flex h-10 shrink-0 items-center gap-2.5 rounded-lg pr-2"
        >
          {brand}
        </button>
      ) : (
        <div className="flex h-10 shrink-0 items-center gap-2.5 pr-2" title={`JorShell ${session.version}`}>
          {brand}
        </div>
      )}
      <span className="h-7 w-px shrink-0 bg-line-strong" aria-hidden="true" />

      {tenant ? (
        <TenantSwitcher tenants={tenants} active={tenant} signIn={signIn} onSelect={onSelectTenant} onManage={onManageTenants} />
      ) : (
        <span className="text-sm text-muted">Nog geen tenant</span>
      )}

      {/* The search box gets its own row in narrow windows. */}
      <div className="order-last flex basis-full justify-center lg:order-none lg:flex-1 lg:basis-0">
        {onOpenSearch && (
          <button
            type="button"
            onClick={onOpenSearch}
            aria-label="Zoek acties, gebruikers en groepen (Ctrl+K)"
            className="flex h-10 w-full max-w-[560px] items-center gap-2.5 rounded-lg border border-line-input bg-card px-3.5 text-sm text-subtle transition hover:border-line-strong hover:text-muted"
          >
            <Search className="size-4 shrink-0" aria-hidden="true" />
            <span className="flex-1 truncate text-left">Zoek acties, gebruikers, groepen…</span>
            <kbd className="rounded-md border border-line-strong px-1.5 py-px font-sans text-[11px] text-muted">Ctrl K</kbd>
          </button>
        )}
      </div>

      <div className="ml-auto flex shrink-0 items-center gap-2 lg:ml-0">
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
function UserMenu({ session }: { session: SessionInfo }) {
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
        title={`Je werkt als ${session.user} op ${session.computer}`}
        className="flex h-10 items-center gap-1.5 rounded-lg pr-1.5 pl-1 transition hover:bg-raised"
      >
        <Avatar name={name} className="size-8 text-xs" />
        <ChevronDown className={cx('size-3.5 text-muted transition', open && 'rotate-180')} aria-hidden="true" />
      </button>
      {open && (
        <div role="menu" className="pop-in absolute top-12 right-0 z-40 w-64 origin-top-right rounded-xl border border-line bg-card p-1.5 shadow-(--shadow-pop)">
          <div className="flex items-center gap-3 px-2.5 py-2">
            <Avatar name={name} className="size-9 text-xs" />
            <div className="min-w-0">
              <p className="truncate text-[13px] font-semibold text-fg">{name}</p>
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
              className="flex h-8 w-full items-center gap-2.5 rounded-md px-2.5 text-[13px] text-fg-2 transition hover:bg-raised"
            >
              <Icon className="size-4 text-muted" aria-hidden="true" />
              <span className="flex-1 text-left">{label}</span>
              {theme === choice && <Check className="size-4 text-accent" aria-hidden="true" />}
            </button>
          ))}
          <div className="my-1 border-t border-line" />
          <button
            type="button"
            role="menuitem"
            onClick={checkForUpdates}
            disabled={update.kind === 'checking'}
            className="flex h-8 w-full items-center gap-2.5 rounded-md px-2.5 text-[13px] text-fg-2 transition enabled:hover:bg-raised disabled:opacity-70"
          >
            <RefreshCw className={cx('size-4 text-muted', update.kind === 'checking' && 'animate-spin')} aria-hidden="true" />
            <span className="flex-1 text-left">{update.kind === 'checking' ? 'Controleren…' : 'Controleren op updates'}</span>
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
