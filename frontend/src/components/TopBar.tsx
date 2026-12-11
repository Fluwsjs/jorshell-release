import { LoaderCircle, LogIn, Monitor, Moon, Search, Sun, UserRound } from 'lucide-react';
import type { SessionInfo, Tenant } from '../types';
import { SERVICE_LABEL, STATUS_LABEL, formatDateTime, servicesFor } from '../lib/connection';
import { isSignedIn, isSigningIn, type SignInControl } from '../lib/useSignIn';
import { AuthModeBadge, StatusDot } from './Badges';
import { Logo, Wordmark } from './Logo';
import { TenantSwitcher } from './TenantSwitcher';
import { THEME_LABEL, useTheme } from '../lib/theme';
import { UpdateNotice } from './UpdateNotice';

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
  const [theme, cycleTheme] = useTheme();
  const ThemeIcon = theme === 'light' ? Sun : theme === 'dark' ? Moon : Monitor;
  return (
    <header className="flex h-13 shrink-0 items-center gap-3 border-b border-line bg-panel pr-3 pl-4">
      <div className="flex w-45 shrink-0 items-center gap-2" title={`JorShell ${session.version} op ${session.computer}`}>
        <Logo className="size-6" />
        <Wordmark />
      </div>

      {tenant ? (
        <>
          <TenantSwitcher tenants={tenants} active={tenant} onSelect={onSelectTenant} onManage={onManageTenants} />

          <button
            type="button"
            onClick={onManageTenants}
            title="Verbindingen beheren en testen"
            className="flex items-center rounded-md border border-line px-1 transition hover:bg-raised"
          >
            <ul className="flex items-center" aria-label="Status van de laatste verbindingstest per dienst">
              {servicesFor(tenant).map((service) => {
                const check = tenant.connection.services[service];
                const when = formatDateTime(check.testedAt);
                const label = `${SERVICE_LABEL[service]}: ${STATUS_LABEL[check.status]}`;
                return (
                  <li
                    key={service}
                    title={`${label}${when ? ` (getest ${when})` : ''}\n${check.message}`}
                    className="flex h-7 items-center gap-1.5 px-1.5 text-xs text-fg-3"
                  >
                    <StatusDot status={check.status} busy={testing} />
                    {SERVICE_LABEL[service]}
                    <span className="sr-only">: {testing ? 'wordt getest' : STATUS_LABEL[check.status]}</span>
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
        </>
      ) : (
        <span className="text-sm text-muted">Nog geen tenant</span>
      )}

      <div className="flex-1" />

      {onOpenSearch && (
        <button
          type="button"
          onClick={onOpenSearch}
          aria-label="Zoek acties (Ctrl+K)"
          className="flex h-8 shrink-0 items-center gap-2 rounded-md border border-line bg-canvas px-2.5 text-sm text-muted transition hover:border-line-strong hover:text-fg-3 xl:w-64"
        >
          <Search className="size-4" aria-hidden="true" />
          <span className="hidden flex-1 text-left xl:inline">Zoek acties…</span>
          <kbd className="rounded border border-line bg-raised px-1.5 font-sans text-[11px] text-muted">Ctrl K</kbd>
        </button>
      )}

      <UpdateNotice />

      <button
        type="button"
        onClick={cycleTheme}
        title={`${THEME_LABEL[theme]}. Klik om te wisselen.`}
        aria-label={THEME_LABEL[theme]}
        className="grid size-8 shrink-0 place-items-center rounded-md text-muted transition hover:bg-raised hover:text-fg"
      >
        <ThemeIcon className="size-4" aria-hidden="true" />
      </button>

      <span
        className="hidden max-w-56 shrink-0 truncate text-xs text-muted xl:inline"
        title={`Je werkt als ${session.user} op ${session.computer}`}
      >
        {session.user}
      </span>
    </header>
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
  const pill = 'flex h-7 shrink-0 items-center gap-1.5 rounded-md border px-2 text-xs whitespace-nowrap transition';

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
