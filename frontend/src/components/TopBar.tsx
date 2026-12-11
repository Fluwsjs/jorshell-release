import { useEffect, useRef, useState } from 'react';
import { Check, ChevronDown, LoaderCircle, LogIn, Monitor, Moon, RefreshCw, Search, Sun, UserRound } from 'lucide-react';
import { api } from '../api';
import type { SessionInfo, Tenant } from '../types';
import { SERVICE_LABEL, STATUS_LABEL, formatDateTime, serviceStatus, servicesFor } from '../lib/connection';
import { isSignedIn, isSigningIn, type SignInControl } from '../lib/useSignIn';
import { AuthModeBadge, StatusDot } from './Badges';
import { Logo, Wordmark } from './Logo';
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
  onSignIn?: () => void;
  onOpenSearch?: () => void;
}

export function TopBar({ session, tenants, tenant, testing, signIn, onSelectTenant, onManageTenants, onSignIn, onOpenSearch }: Props) {
  return (
    <header className="flex h-14 shrink-0 items-center gap-3 border-b border-line bg-panel pr-3 pl-4">
      <div className="flex shrink-0 items-center gap-2 pr-2" title={`JorShell ${session.version}`}>
        <Logo className="size-6" />
        <Wordmark />
      </div>

      {tenant ? (
        <div className="flex min-w-0 items-center gap-2 border-l border-line pl-3">
          <TenantSwitcher tenants={tenants} active={tenant} onSelect={onSelectTenant} onManage={onManageTenants} />
          <button
            type="button"
            onClick={onManageTenants}
            title="Verbindingen beheren en testen"
            className="hidden h-9 items-center rounded-md px-1 transition hover:bg-raised lg:flex"
          >
            <ul className="flex items-center" aria-label="Status van de laatste verbindingstest per dienst">
              {servicesFor(tenant).map((service) => {
                const check = tenant.connection.services[service];
                const shown = serviceStatus(tenant, service);
                const when = formatDateTime(check.testedAt);
                const lastTest = when ? `Laatste test (${when}): ${STATUS_LABEL[check.status]}` : STATUS_LABEL[check.status];
                return (
                  <li
                    key={service}
                    title={`${SERVICE_LABEL[service]}: ${shown.label}\n${lastTest}\n${check.message}`}
                    className="flex items-center gap-1.5 px-1.5 text-xs text-muted"
                  >
                    <StatusDot status={shown.status} busy={testing} />
                    {SERVICE_LABEL[service]}
                    <span className="sr-only">: {testing ? 'wordt getest' : shown.label}</span>
                  </li>
                );
              })}
            </ul>
          </button>
          {tenant.authMode === 'delegated' ? (
            <SessionControl tenant={tenant} signIn={signIn} onManage={onManageTenants} onSignIn={onSignIn} />
          ) : (
            <AuthModeBadge mode="app" />
          )}
        </div>
      ) : (
        <span className="border-l border-line pl-3 text-sm text-muted">Nog geen tenant</span>
      )}

      <div className="flex min-w-4 flex-1 justify-center">
        {onOpenSearch && (
          <button
            type="button"
            onClick={onOpenSearch}
            aria-label="Zoek acties, tenants en schermen (Ctrl+K)"
            className="flex h-9 w-full max-w-sm items-center gap-2 rounded-lg border border-line bg-canvas px-3 text-[13px] text-muted transition hover:border-line-strong hover:text-fg-3"
          >
            <Search className="size-4 shrink-0" aria-hidden="true" />
            <span className="hidden flex-1 truncate text-left md:inline">Zoek acties, tenants en schermen…</span>
            <kbd className="ml-auto rounded border border-line bg-raised px-1.5 font-sans text-[11px] text-muted">Ctrl K</kbd>
          </button>
        )}
      </div>

      <UpdateNotice />
      <UserMenu session={session} />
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
  const [open, setOpen] = useState(false);
  const root = useRef<HTMLDivElement>(null);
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

  useEffect(() => {
    if (!open) return;
    const close = (event: MouseEvent) => {
      if (root.current && !root.current.contains(event.target as Node)) setOpen(false);
    };
    const escape = (event: KeyboardEvent) => event.key === 'Escape' && setOpen(false);
    document.addEventListener('mousedown', close);
    document.addEventListener('keydown', escape);
    return () => {
      document.removeEventListener('mousedown', close);
      document.removeEventListener('keydown', escape);
    };
  }, [open]);

  return (
    <div ref={root} className="relative shrink-0">
      <button
        type="button"
        onClick={() => setOpen((value) => !value)}
        aria-expanded={open}
        aria-haspopup="menu"
        title={`Je werkt als ${session.user} op ${session.computer}`}
        className="flex h-9 items-center gap-2 rounded-lg pr-2 pl-1 transition hover:bg-raised"
      >
        <Avatar name={name} />
        <span className="hidden max-w-36 truncate text-[13px] font-medium text-fg-2 xl:inline">{name}</span>
        <ChevronDown className={cx('size-3.5 text-muted transition', open && 'rotate-180')} aria-hidden="true" />
      </button>
      {open && (
        <div role="menu" className="absolute top-11 right-0 z-40 w-64 rounded-xl border border-line bg-card p-1.5 shadow-(--shadow-pop)">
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

/** Who you are signed in as for the active tenant: always visible, so you never work in the wrong tenant unnoticed. */
function SessionControl({
  tenant,
  signIn,
  onManage,
  onSignIn,
}: {
  tenant: Tenant;
  signIn: SignInControl;
  onManage: () => void;
  onSignIn?: () => void;
}) {
  const pill = 'flex h-8 shrink-0 items-center gap-1.5 rounded-md border px-2 text-xs whitespace-nowrap transition';

  if (isSigningIn(tenant, signIn)) {
    return (
      <button type="button" onClick={onManage} className={`${pill} border-accent/40 bg-accent/10 text-fg`}>
        <LoaderCircle className="size-3.5 animate-spin text-accent" aria-hidden="true" />
        Aanmelden in je browser…
      </button>
    );
  }
  if (isSignedIn(tenant, signIn) && tenant.session) {
    const since = formatDateTime(tenant.session.signedInAt);
    const access = tenant.session.access === 'change' ? 'lezen en wijzigen' : 'lezen';
    return (
      <button
        type="button"
        onClick={onManage}
        title={`Aangemeld bij ${tenant.displayName} als ${tenant.session.account ?? '?'} (${access})${since ? `, sinds ${since}` : ''}.\nKlik om af te melden of de verbinding te testen.`}
        className={`${pill} border-risk-read/35 bg-risk-read/10 text-fg hover:border-risk-read/60`}
      >
        <UserRound className="size-3.5 shrink-0 text-risk-read" aria-hidden="true" />
        <span className="sr-only">Aangemeld als </span>
        <span className="max-w-48 truncate xl:max-w-64">{tenant.session.account}</span>
      </button>
    );
  }
  return (
    <button
      type="button"
      onClick={onSignIn ?? onManage}
      disabled={signIn.signingInId !== null}
      title={
        signIn.signingInId !== null
          ? 'Er loopt al een aanmelding voor een andere tenant.'
          : `Aanmelden bij ${tenant.displayName} met je beheerdersaccount${tenant.signInAccount ? ` (${tenant.signInAccount})` : ''}`
      }
      className={`${pill} border-accent/50 text-accent enabled:hover:bg-accent/10 disabled:cursor-not-allowed disabled:opacity-50`}
    >
      <LogIn className="size-3.5" aria-hidden="true" />
      Aanmelden
    </button>
  );
}
