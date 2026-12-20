import { useState } from 'react';
import { ChevronDown, LoaderCircle, LogIn, LogOut, PlugZap, Settings2 } from 'lucide-react';
import type { CheckStatus, ConnectionTestRun, Tenant } from '../types';
import { connectionDot, connectionState, formatDateTime, serviceStatus, servicesFor } from '../lib/connection';
import { usePopover } from '../lib/usePopover';
import type { SignInControl } from '../lib/useSignIn';
import { cx } from '../lib/util';
import { StatusDot } from './Badges';
import { buttonClass, popoverClass } from './ui';

interface Props {
  tenant: Tenant;
  signIn: SignInControl;
  testing: boolean;
  onTest: () => Promise<ConnectionTestRun>;
  onManage: () => void;
}

const SERVICE_NAME = { graph: 'Microsoft Graph', exchange: 'Exchange Online', teams: 'Teams', ad: 'On-prem AD' } as const;

/**
 * The connection with the active tenant in one quiet pill: a status dot (shape and color, the same as
 * in the tenant switcher) and a label that gives way to the dot alone in narrow windows. Not signed
 * in, a click starts the sign-in; otherwise the details and the buttons open in a popover.
 */
export function ConnectionPill({ tenant, signIn, testing, onTest, onManage }: Props) {
  const { open, setOpen, ref } = usePopover();
  const [test, setTest] = useState<{ ok: boolean; text: string } | null>(null);
  const state = connectionState(tenant, signIn);
  const failed = state === 'signed-out' && signIn.error?.id === tenant.id ? signIn.error.message : null;
  const otherSignIn = signIn.signingInId !== null && signIn.signingInId !== tenant.id;

  const runTest = () => {
    setTest(null);
    onTest()
      .then((run) =>
        setTest(
          run.ok ? { ok: true, text: 'De verbinding is in orde.' } : { ok: false, text: run.error ?? 'De verbindingstest vond problemen.' },
        ),
      )
      .catch((error: unknown) => setTest({ ok: false, text: error instanceof Error ? error.message : 'De verbindingstest is mislukt.' }));
  };

  const dot = connectionDot(tenant, signIn);
  const pill =
    'flex h-9 shrink-0 items-center gap-2 rounded-lg border border-line px-2.5 text-dense whitespace-nowrap text-fg-2 transition enabled:hover:border-line-strong enabled:hover:bg-raised';

  // Not signed in: the pill itself starts the sign-in for this tenant.
  if (state === 'signed-out' && !failed) {
    return (
      <button
        type="button"
        onClick={() => signIn.signIn(tenant.id)}
        disabled={otherSignIn}
        data-tip={
          otherSignIn
            ? 'Er loopt al een aanmelding voor een andere tenant.'
            : `Aanmelden bij ${tenant.displayName} met een beheerdersaccount van deze tenant`
        }
        className={cx(pill, 'disabled:cursor-not-allowed disabled:opacity-50')}
      >
        <StatusDot status="untested" />
        <span className="hidden text-muted xl:inline">Niet aangemeld</span>
        <span className="hidden h-3.5 w-px bg-line xl:inline" aria-hidden="true" />
        <span className="font-medium text-accent">Aanmelden</span>
      </button>
    );
  }

  const label =
    state === 'app'
      ? 'App-registratie'
      : state === 'signing-in'
        ? 'Aanmelden…'
        : state === 'connected'
          ? 'Verbonden'
          : state === 'partial'
            ? 'Gedeeltelijk verbonden'
            : 'Aanmelden mislukt';

  const session = tenant.session;
  const signedIn = state === 'connected' || state === 'partial';

  return (
    <div ref={ref} className="relative shrink-0">
      <button
        type="button"
        aria-haspopup="dialog"
        aria-expanded={open}
        aria-label={`Verbinding met ${tenant.displayName}: ${label}`}
        data-tip={`Verbinding met ${tenant.displayName}: ${label}`}
        onClick={() => setOpen((value) => !value)}
        className={cx(pill, open && 'bg-raised', failed && 'text-risk-destructive')}
      >
        <span key={state} className="pop grid">
          <StatusDot status={dot.status} busy={dot.busy} />
        </span>
        <span className="hidden max-w-48 truncate xl:inline">{label}</span>
        <ChevronDown className={cx('size-3.5 text-subtle transition', open && 'rotate-180')} aria-hidden="true" />
      </button>

      {open && (
        <div
          role="dialog"
          aria-label={`Verbinding met ${tenant.displayName}`}
          className={cx(popoverClass, 'top-full right-0 mt-1.5 w-[22rem] origin-top-right p-4')}
        >
          <p className="flex items-center gap-2 text-sm font-semibold text-fg">
            <StatusDot status={dot.status} busy={dot.busy} />
            <span className="min-w-0 truncate">{tenant.displayName}</span>
            <span className="ml-auto shrink-0 text-xs font-normal text-muted">{label}</span>
          </p>
          {state === 'app' && <p className="mt-0.5 text-xs text-muted">Verbindt met de app-registraties JorShell-Reader en -Operator.</p>}
          {state === 'signing-in' && (
            <p className="mt-0.5 text-xs leading-relaxed text-muted">
              Meld je aan in het browservenster dat JorShell opende, met een beheerdersaccount van deze tenant.
            </p>
          )}
          {signedIn && session && (
            <p className="mt-0.5 text-xs text-muted">
              <span className="font-mono text-fg-3">{session.account}</span>
              <br />
              {session.access === 'change' ? 'Lezen en wijzigen' : 'Alleen lezen'}
              {session.signedInAt ? ` · aangemeld ${formatDateTime(session.signedInAt)}` : ''}
            </p>
          )}
          {failed && <p className="mt-1 text-xs leading-relaxed text-risk-destructive">{failed}</p>}

          {(signedIn || state === 'app') && (
            <ul className="mt-3 divide-y divide-line rounded-lg border border-line" aria-label="Diensten">
              {servicesFor(tenant).map((service) => {
                const status: { status: CheckStatus; label: string } =
                  state === 'app'
                    ? serviceStatus(tenant, service)
                    : session?.services.some((s) => s === service)
                      ? { status: 'ok', label: 'Verbonden' }
                      : { status: 'untested', label: 'Niet verbonden' };
                return (
                  <li key={service} className="flex items-center justify-between gap-3 px-3 py-2 text-xs">
                    <span className="text-fg-2">{SERVICE_NAME[service]}</span>
                    <span className="flex items-center gap-1.5 text-fg-3">
                      <StatusDot status={status.status} busy={testing} />
                      {status.label}
                    </span>
                  </li>
                );
              })}
            </ul>
          )}

          {test && (
            <p role="status" className={cx('mt-3 text-xs leading-relaxed', test.ok ? 'text-risk-read' : 'text-risk-destructive')}>
              {test.text}
            </p>
          )}

          <div className="mt-4 flex flex-wrap gap-2">
            {(signedIn || state === 'app') && (
              <button type="button" onClick={runTest} disabled={testing} className={buttonClass.secondary}>
                {testing ? (
                  <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
                ) : (
                  <PlugZap className="size-3.5" aria-hidden="true" />
                )}
                {testing ? 'Testen…' : 'Test verbinding'}
              </button>
            )}
            {(signedIn || failed) && (
              <button
                type="button"
                onClick={() => signIn.signIn(tenant.id)}
                disabled={signIn.signingInId !== null}
                data-tip="Opnieuw aanmelden, bijvoorbeeld na het activeren van een rol in PIM"
                className={signedIn ? buttonClass.secondary : buttonClass.primary}
              >
                <LogIn className="size-3.5" aria-hidden="true" />
                {signedIn ? 'Opnieuw aanmelden' : 'Opnieuw proberen'}
              </button>
            )}
            {(signedIn || state === 'signing-in') && (
              <button type="button" onClick={() => signIn.signOut(tenant.id)} className={buttonClass.secondary}>
                <LogOut className="size-3.5" aria-hidden="true" />
                {state === 'signing-in' ? 'Annuleren' : 'Afmelden'}
              </button>
            )}
            {state === 'app' && (
              <button
                type="button"
                onClick={() => {
                  setOpen(false);
                  onManage();
                }}
                className={buttonClass.secondary}
              >
                <Settings2 className="size-3.5" aria-hidden="true" />
                Tenantbeheer
              </button>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
