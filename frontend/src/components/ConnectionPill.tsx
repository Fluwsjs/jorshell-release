import { useState } from 'react';
import { ChevronDown, LoaderCircle, LogIn, LogOut, PlugZap, Settings2 } from 'lucide-react';
import type { CheckStatus, ConnectionTestRun, Tenant } from '../types';
import { connectionState, formatDateTime, serviceStatus, servicesFor } from '../lib/connection';
import { usePopover } from '../lib/usePopover';
import type { SignInControl } from '../lib/useSignIn';
import { cx } from '../lib/util';
import { StatusDot } from './Badges';
import { buttonClass } from './ui';

interface Props {
  tenant: Tenant;
  signIn: SignInControl;
  testing: boolean;
  onTest: () => Promise<ConnectionTestRun>;
  onManage: () => void;
}

type Tone = 'ok' | 'warn' | 'bad' | 'neutral';

const TONE: Record<Tone, string> = {
  ok: 'border-risk-read/30 bg-risk-read/8 text-risk-read enabled:hover:bg-risk-read/12',
  warn: 'border-risk-change/35 bg-risk-change/8 text-risk-change enabled:hover:bg-risk-change/12',
  bad: 'border-risk-destructive/35 bg-risk-destructive/8 text-risk-destructive enabled:hover:bg-risk-destructive/12',
  neutral: 'border-line-strong text-fg-2 enabled:hover:bg-raised',
};

const DOT: Record<Tone, string> = { ok: 'bg-risk-read', warn: 'bg-risk-change', bad: 'bg-risk-destructive', neutral: 'bg-subtle' };

const SERVICE_NAME = { graph: 'Microsoft Graph', exchange: 'Exchange Online', teams: 'Teams', ad: 'On-prem AD' } as const;

function toneOf(status: CheckStatus): Tone {
  return status === 'ok' ? 'ok' : status === 'error' ? 'bad' : status === 'warning' ? 'warn' : 'neutral';
}

/**
 * The connection with the active tenant in one pill: green when signed in, orange when partly or
 * not signed in (a click then starts the sign-in), with the details and the buttons in a popover.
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

  const pill = 'flex h-10 shrink-0 items-center gap-2 rounded-lg border px-3 text-[13px] font-medium whitespace-nowrap transition';

  // Not signed in: the pill itself starts the sign-in for this tenant.
  if (state === 'signed-out' && !failed) {
    return (
      <button
        type="button"
        onClick={() => signIn.signIn(tenant.id)}
        disabled={otherSignIn}
        title={
          otherSignIn
            ? 'Er loopt al een aanmelding voor een andere tenant.'
            : `Aanmelden bij ${tenant.displayName} met een beheerdersaccount van deze tenant`
        }
        className={cx(pill, TONE.warn, 'disabled:cursor-not-allowed disabled:opacity-60')}
      >
        <span className={cx('size-2 rounded-full', DOT.warn)} aria-hidden="true" />
        <span className="hidden sm:inline">Tenant niet aangemeld ·</span>
        <span className="underline underline-offset-2">Aanmelden</span>
      </button>
    );
  }

  const appTone = toneOf(tenant.connection.overall);
  const shown: { tone: Tone; label: string } =
    state === 'app'
      ? { tone: appTone, label: 'Verbonden via app-registratie' }
      : state === 'signing-in'
        ? { tone: 'neutral', label: 'Aanmelden in je browser…' }
        : state === 'connected'
          ? { tone: 'ok', label: 'Verbonden' }
          : state === 'partial'
            ? { tone: 'warn', label: 'Gedeeltelijk verbonden' }
            : { tone: 'bad', label: 'Aanmelden mislukt' };

  const session = tenant.session;
  const signedIn = state === 'connected' || state === 'partial';

  return (
    <div ref={ref} className="relative shrink-0">
      <button
        type="button"
        aria-haspopup="dialog"
        aria-expanded={open}
        onClick={() => setOpen((value) => !value)}
        className={cx(pill, TONE[shown.tone])}
      >
        {state === 'signing-in' ? (
          <LoaderCircle className="size-3.5 animate-spin text-accent" aria-hidden="true" />
        ) : (
          <span key={state} className={cx('pop size-2 rounded-full', DOT[shown.tone])} aria-hidden="true" />
        )}
        <span className="max-w-56 truncate">{shown.label}</span>
        <ChevronDown className={cx('size-3.5 opacity-70 transition', open && 'rotate-180')} aria-hidden="true" />
      </button>

      {open && (
        <div
          role="dialog"
          aria-label={`Verbinding met ${tenant.displayName}`}
          className="pop-in absolute top-full right-0 z-40 mt-1.5 w-[22rem] origin-top-right rounded-xl border border-line bg-card p-4 shadow-(--shadow-pop)"
        >
          <p className="text-sm font-semibold text-fg">{tenant.displayName}</p>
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
                title="Opnieuw aanmelden, bijvoorbeeld na het activeren van een rol in PIM"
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
