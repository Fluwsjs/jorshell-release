import { useEffect, useRef, useState } from 'react';
import {
  Building2,
  Check,
  ChevronRight,
  CircleAlert,
  Copy,
  LoaderCircle,
  LogIn,
  LogOut,
  Pencil,
  PlugZap,
  Plus,
  ScrollText,
  Trash2,
  TriangleAlert,
  UserRound,
  X,
} from 'lucide-react';
import { api, ApiError } from '../api';
import type { Check as CheckResult, ConnectionTestResult, ConnectionTestRun, Tenant } from '../types';
import { SERVICE_LABEL, formatDateTime, servicesFor } from '../lib/connection';
import { isSignedIn, isSigningIn, type SignInControl, type SignInService } from '../lib/useSignIn';
import { cx, formatDuration, formatTime, safeColor } from '../lib/util';
import { AuthModeBadge, StatusDot, StatusPill, TenantChip } from './Badges';
import { EmptyState } from './EmptyState';
import { inputClass } from './ParameterField';
import { TenantForm } from './TenantForm';

interface Props {
  tenants: Tenant[];
  warnings: string[];
  activeId: string | null;
  testingId: string | null;
  onTestingChange: (id: string | null) => void;
  signIn: SignInControl;
  /** Called with the fresh tenant list after a change; focusId selects a tenant. */
  onChanged: (tenants: Tenant[], warnings: string[], focusId?: string) => void;
  onActivate?: (id: string) => void;
}

type Mode = { kind: 'view' } | { kind: 'add' } | { kind: 'edit' };

export function TenantManager({ tenants, warnings, activeId, testingId, onTestingChange, signIn, onChanged, onActivate }: Props) {
  const [selectedId, setSelectedId] = useState<string | null>(activeId ?? tenants[0]?.id ?? null);
  const [mode, setMode] = useState<Mode>(tenants.length === 0 ? { kind: 'add' } : { kind: 'view' });
  const selected = tenants.find((t) => t.id === selectedId) ?? tenants[0] ?? null;

  const reload = async (focusId?: string) => {
    const list = await api.tenants();
    onChanged(list.tenants, list.warnings, focusId);
    if (focusId) setSelectedId(focusId);
  };

  return (
    <div className="flex min-h-0 min-w-0 flex-1">
      <section aria-label="Tenants" className="flex w-80 shrink-0 flex-col border-r border-line/60 bg-panel/40">
        <div className="flex items-center justify-between gap-2 border-b border-line px-4 pt-5 pb-4">
          <div>
            <h1 className="text-xl leading-7 font-semibold tracking-tight text-fg">Tenantbeheer</h1>
            <p className="text-xs text-subtle">{tenants.length === 1 ? '1 tenant' : `${tenants.length} tenants`}</p>
          </div>
          <button
            type="button"
            onClick={() => setMode({ kind: 'add' })}
            className="flex h-8 items-center gap-1.5 rounded-md border border-line bg-canvas px-2.5 text-[13px] text-fg-2 transition hover:border-accent/60 hover:text-fg"
          >
            <Plus className="size-4" aria-hidden="true" />
            Toevoegen
          </button>
        </div>

        {warnings.length > 0 && (
          <div className="space-y-1 border-b border-line/60 bg-risk-change/5 px-4 py-2.5">
            {warnings.map((warning) => (
              <p key={warning} className="flex gap-1.5 text-[11px] leading-relaxed text-risk-change">
                <CircleAlert className="mt-px size-3.5 shrink-0" aria-hidden="true" />
                {warning}
              </p>
            ))}
          </div>
        )}

        <ul className="min-h-0 flex-1 overflow-y-auto p-2">
          {tenants.map((tenant) => {
            const isSelected = mode.kind !== 'add' && tenant.id === selected?.id;
            return (
              <li key={tenant.id}>
                <button
                  type="button"
                  aria-current={isSelected ? 'true' : undefined}
                  onClick={() => {
                    setSelectedId(tenant.id);
                    setMode({ kind: 'view' });
                  }}
                  className={cx(
                    'flex w-full items-center gap-3 rounded-md px-3 py-2.5 text-left transition',
                    isSelected ? 'bg-raised' : 'hover:bg-raised/60',
                  )}
                >
                  <span className="size-2.5 shrink-0 rounded-full" style={{ backgroundColor: safeColor(tenant.accentColor) }} />
                  <span className="flex min-w-0 flex-1 flex-col leading-tight">
                    <span className="flex items-center gap-1.5 truncate text-[13px] font-medium text-fg">
                      {tenant.displayName}
                      {tenant.id === activeId && <span className="text-[10px] font-semibold text-accent uppercase">Actief</span>}
                    </span>
                    <span className="truncate text-[11px] text-muted">{tenant.primaryDomain}</span>
                  </span>
                  {testingId === tenant.id || isSigningIn(tenant, signIn) ? (
                    <LoaderCircle
                      className="size-3.5 animate-spin text-accent"
                      aria-label={testingId === tenant.id ? 'Wordt getest' : 'Aanmelden loopt'}
                    />
                  ) : isSignedIn(tenant, signIn) ? (
                    <span title={`Aangemeld als ${tenant.session?.account ?? ''}`}>
                      <UserRound className="size-3.5 text-risk-read" aria-label="Aangemeld" />
                    </span>
                  ) : (
                    <span title={`Laatste test: ${tenant.connection.overall}`}>
                      <StatusDot status={tenant.connection.overall} />
                    </span>
                  )}
                  <ChevronRight className="size-4 text-subtle" aria-hidden="true" />
                </button>
              </li>
            );
          })}
        </ul>
      </section>

      <section aria-label="Tenantdetails" className="flex min-h-0 min-w-0 flex-1 flex-col">
        {mode.kind === 'add' ? (
          <TenantForm
            key="new"
            tenant={null}
            onCancel={tenants.length > 0 ? () => setMode({ kind: 'view' }) : undefined}
            onSaved={(saved) => {
              setMode({ kind: 'view' });
              void reload(saved.id);
            }}
          />
        ) : mode.kind === 'edit' && selected ? (
          <TenantForm
            key={`edit-${selected.id}`}
            tenant={selected}
            onCancel={() => setMode({ kind: 'view' })}
            onSaved={(saved) => {
              setMode({ kind: 'view' });
              void reload(saved.id);
            }}
          />
        ) : selected ? (
          <TenantDetail
            key={selected.id}
            tenant={selected}
            isActive={selected.id === activeId}
            testing={testingId === selected.id}
            otherTestRunning={testingId !== null && testingId !== selected.id}
            onTestingChange={onTestingChange}
            signIn={signIn}
            onEdit={() => setMode({ kind: 'edit' })}
            onActivate={onActivate}
            onTested={() => void reload(selected.id)}
            onRemoved={() => {
              setSelectedId(null);
              void reload();
            }}
          />
        ) : (
          <EmptyState icon={Building2} title="Geen tenant gekozen" />
        )}
      </section>
    </div>
  );
}

function TenantDetail({
  tenant,
  isActive,
  testing,
  otherTestRunning,
  onTestingChange,
  signIn,
  onEdit,
  onActivate,
  onTested,
  onRemoved,
}: {
  tenant: Tenant;
  isActive: boolean;
  testing: boolean;
  otherTestRunning: boolean;
  onTestingChange: (id: string | null) => void;
  signIn: SignInControl;
  onEdit: () => void;
  onActivate?: (id: string) => void;
  onTested: () => void;
  onRemoved: () => void;
}) {
  const [role, setRole] = useState<'both' | 'reader' | 'operator'>('both');
  const [details, setDetails] = useState<ConnectionTestResult | null>(null);
  const [run, setRun] = useState<ConnectionTestRun | null>(null);
  const [runError, setRunError] = useState<string | null>(null);
  const [elapsed, setElapsed] = useState(0);
  const [showLog, setShowLog] = useState(false);
  const [removing, setRemoving] = useState(false);
  const delegated = tenant.authMode === 'delegated';
  const hasApps = Boolean(tenant.apps.reader || tenant.apps.operator);
  const signedIn = isSignedIn(tenant, signIn);
  const signingIn = isSigningIn(tenant, signIn);
  const cannotTest = delegated
    ? signedIn
      ? null
      : signingIn
        ? 'Rond eerst de aanmelding in je browser af.'
        : `Meld je eerst aan bij ${tenant.displayName}.`
    : hasApps
      ? null
      : 'Nog geen app-registratie: voer eerst het setupscript uit.';

  useEffect(() => {
    let cancelled = false;
    api
      .connection(tenant.id)
      .then((result) => {
        if (!cancelled) setDetails(result);
      })
      .catch(() => {
        if (!cancelled) setDetails(null);
      });
    return () => {
      cancelled = true;
    };
  }, [tenant.id, tenant.connection.testedAt]);

  useEffect(() => {
    if (!testing) return;
    const started = Date.now();
    setElapsed(0);
    const timer = window.setInterval(() => setElapsed(Date.now() - started), 500);
    return () => window.clearInterval(timer);
  }, [testing]);

  const startTest = async () => {
    onTestingChange(tenant.id);
    setRunError(null);
    setRun(null);
    try {
      const result = await api.testTenant(tenant.id, delegated ? {} : { role });
      setRun(result);
      if (!result.ok && result.error) setRunError(result.error);
      if (result.result) setDetails(result.result);
      onTested();
    } catch (error) {
      setRunError(error instanceof Error ? error.message : 'De verbindingstest is mislukt.');
      // An expired sign-in is removed by the server: show the current state.
      onTested();
    } finally {
      onTestingChange(null);
    }
  };

  const setupCommand = `.\\setup\\New-JorShellTenantApp.ps1 -TenantId ${tenant.tenantId} -Id ${tenant.id}`;
  const buttonBase =
    'flex h-9 items-center gap-2 rounded-md px-3.5 text-sm whitespace-nowrap transition disabled:cursor-not-allowed disabled:opacity-50';

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <header className="border-b border-line bg-canvas px-6 pt-5 pb-4" style={{ boxShadow: `inset 3px 0 0 ${safeColor(tenant.accentColor)}` }}>
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="min-w-0">
            <div className="flex items-center gap-2">
              <TenantChip tenant={tenant} className="text-sm" />
              <AuthModeBadge mode={tenant.authMode} />
              {tenant.isHybrid && (
                <span className="rounded bg-line px-1.5 py-0.5 text-[10px] font-semibold tracking-wide text-fg-3 uppercase">
                  Hybride
                </span>
              )}
              {isActive && <span className="text-[11px] font-semibold text-accent uppercase">Actieve tenant</span>}
            </div>
            <p className="mt-1.5 text-xs text-muted">
              {tenant.primaryDomain}
              {tenant.initialDomain ? ` · ${tenant.initialDomain}` : ''} ·{' '}
              <code className="font-mono whitespace-nowrap">{tenant.tenantId}</code>
            </p>
          </div>
          <div className="flex gap-2">
            {!isActive && onActivate && (
              <button
                type="button"
                onClick={() => onActivate(tenant.id)}
                className={cx(buttonBase, 'border border-line text-fg-2 hover:border-line-strong')}
              >
                <Check className="size-4" aria-hidden="true" />
                Actief maken
              </button>
            )}
            <button
              type="button"
              onClick={onEdit}
              disabled={testing || signingIn}
              className={cx(buttonBase, 'border border-line text-fg-2 enabled:hover:border-line-strong')}
            >
              <Pencil className="size-4" aria-hidden="true" />
              Bewerken
            </button>
            <button
              type="button"
              onClick={() => setRemoving(true)}
              disabled={testing || signingIn}
              aria-label={`${tenant.displayName} verwijderen`}
              className={cx(
                buttonBase,
                'border border-line px-2.5 text-fg-3 enabled:hover:border-risk-destructive/60 enabled:hover:text-risk-destructive',
              )}
            >
              <Trash2 className="size-4" aria-hidden="true" />
            </button>
          </div>
        </div>
      </header>

      <div className="min-h-0 flex-1 space-y-6 overflow-y-auto px-6 py-5">
        {delegated && (
          <section aria-labelledby="signin-title">
            <h2 id="signin-title" className="text-[11px] font-semibold tracking-wider text-subtle uppercase">
              Aanmelding
            </h2>
            <SignInCard tenant={tenant} control={signIn} busy={testing} />
          </section>
        )}

        <section aria-labelledby="connection-title">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-2.5">
              <h2 id="connection-title" className="text-[11px] font-semibold tracking-wider text-subtle uppercase">
                Verbinding
              </h2>
              <StatusPill status={tenant.connection.overall} />
              {tenant.connection.testedAt && (
                <span className="text-xs text-subtle">
                  getest {formatDateTime(tenant.connection.testedAt)}
                  {tenant.connection.account ? ` als ${tenant.connection.account}` : ''}
                </span>
              )}
            </div>
            <div className="flex flex-wrap items-center gap-2">
              {!delegated && (
                <>
                  <label htmlFor="test-role" className="sr-only">
                    Rol
                  </label>
                  <select
                    id="test-role"
                    value={role}
                    disabled={testing}
                    onChange={(e) => setRole(e.target.value as 'both' | 'reader' | 'operator')}
                    className={cx(inputClass, 'h-9 w-44! pr-8')}
                  >
                    <option value="both">Reader en Operator</option>
                    <option value="reader">Alleen Reader</option>
                    <option value="operator">Alleen Operator</option>
                  </select>
                </>
              )}
              <button
                type="button"
                onClick={() => void startTest()}
                disabled={testing || otherTestRunning || cannotTest !== null}
                title={cannotTest ?? undefined}
                className={cx(buttonBase, 'bg-accent font-semibold text-on-accent enabled:hover:bg-accent-hover')}
              >
                {testing ? (
                  <LoaderCircle className="size-4 animate-spin" aria-hidden="true" />
                ) : (
                  <PlugZap className="size-4" aria-hidden="true" />
                )}
                Test verbinding
              </button>
            </div>
          </div>

          {testing && (
            <p
              role="status"
              className="mt-3 flex items-center gap-2 rounded-md border border-accent/30 bg-accent/10 px-3 py-2 text-sm text-fg"
            >
              <LoaderCircle className="size-4 animate-spin text-accent" aria-hidden="true" />
              Verbindingen testen in een apart PowerShell-proces…
              <span className="ml-auto text-xs text-muted tabular-nums">{formatDuration(elapsed)}</span>
            </p>
          )}
          {otherTestRunning && !testing && (
            <p className="mt-3 text-xs text-muted">Er loopt al een verbindingstest voor een andere tenant.</p>
          )}
          {runError && !testing && (
            <p
              role="alert"
              className="mt-3 flex items-start gap-2 rounded-md border border-risk-destructive/40 bg-risk-destructive/10 px-3 py-2 text-sm text-fg"
            >
              <CircleAlert className="mt-0.5 size-4 shrink-0 text-risk-destructive" aria-hidden="true" />
              {runError}
            </p>
          )}

          <div className="mt-4 grid gap-2.5 sm:grid-cols-2 xl:grid-cols-4">
            {servicesFor(tenant).map((service) => {
              const check = tenant.connection.services[service];
              return (
                <div key={service} className="rounded-lg border border-line/70 bg-canvas/60 p-3">
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-[13px] font-semibold text-fg">{SERVICE_LABEL[service]}</span>
                    <StatusPill status={check.status} />
                  </div>
                  <p className="mt-2 text-xs leading-relaxed wrap-anywhere text-muted">{check.message}</p>
                </div>
              );
            })}
          </div>

          {details && details.roles.length > 0 && (
            <div className="mt-4 space-y-3">
              {details.roles.map((roleResult) => (
                <RoleResult key={roleResult.role} result={roleResult} />
              ))}
            </div>
          )}

          {run && run.logs.length > 0 && (
            <div className="mt-3">
              <button
                type="button"
                onClick={() => setShowLog((v) => !v)}
                className="flex items-center gap-1.5 text-xs text-muted hover:text-fg-2"
              >
                <ScrollText className="size-3.5" aria-hidden="true" />
                {showLog ? 'Log verbergen' : `Log van deze test tonen (${run.logs.length} regels, ${formatDuration(run.durationMs)})`}
              </button>
              {showLog && (
                <ol className="mt-2 max-h-56 overflow-y-auto rounded-md border border-line bg-well px-3 py-2 font-mono text-[11px] leading-relaxed">
                  {run.logs.map((entry, index) => (
                    <li
                      key={index}
                      className={cx(
                        entry.level === 'Error' ? 'text-risk-destructive' : entry.level === 'Warn' ? 'text-risk-change' : 'text-fg-3',
                      )}
                    >
                      <span className="text-subtle">{formatTime(entry.timestamp)} </span>
                      {entry.message}
                    </li>
                  ))}
                </ol>
              )}
            </div>
          )}
        </section>

        {!delegated && (
          <section aria-labelledby="apps-title">
            <h2 id="apps-title" className="text-[11px] font-semibold tracking-wider text-subtle uppercase">
              App-registraties
            </h2>
            <dl className="mt-3 grid gap-2.5 md:grid-cols-2">
              {(['reader', 'operator'] as const).map((key) => {
                const app = tenant.apps[key];
                return (
                  <div key={key} className="rounded-lg border border-line/70 bg-canvas/60 p-3">
                    <dt className="text-[13px] font-semibold text-fg">{key === 'reader' ? 'JorShell-Reader' : 'JorShell-Operator'}</dt>
                    <dd className="mt-1.5 space-y-0.5 text-xs text-muted">
                      {app ? (
                        <>
                          <div>
                            App-ID <code className="font-mono break-all text-fg-3">{app.appId}</code>
                          </div>
                          <div>
                            Certificaat <code className="font-mono break-all text-fg-3">{app.certThumbprint}</code>
                          </div>
                        </>
                      ) : (
                        <span>Niet ingesteld.</span>
                      )}
                    </dd>
                  </div>
                );
              })}
            </dl>
            <div className="mt-3 rounded-lg border border-line/70 bg-well/60 p-3">
              <p className="text-xs text-muted">
                {hasApps
                  ? 'Rechten herstellen of certificaten vernieuwen (voeg -RenewCertificate toe). Altijd eerst met -WhatIf:'
                  : 'App-registraties aanmaken in deze tenant. Voer dit uit in PowerShell 7, eerst met -WhatIf:'}
              </p>
              <CopyLine text={setupCommand} />
            </div>
          </section>
        )}

        {tenant.isHybrid && (
          <section aria-labelledby="hybrid-title">
            <h2 id="hybrid-title" className="text-[11px] font-semibold tracking-wider text-subtle uppercase">
              Hybride
            </h2>
            <dl className="mt-3 grid gap-x-6 gap-y-1.5 text-xs sm:grid-cols-[max-content_1fr]">
              <dt className="text-subtle">AD-server</dt>
              <dd className="text-fg-3">{tenant.adServer ?? 'Niet ingesteld'}</dd>
              <dt className="text-subtle">Secret (SecretManagement)</dt>
              <dd className="font-mono text-fg-3">{tenant.adCredentialSecretName ?? 'Niet ingesteld'}</dd>
              <dt className="text-subtle">Exchange hybrid</dt>
              <dd className="text-fg-3">{tenant.exchangeHybrid ? `Ja, ${tenant.exchangeServer ?? ''}` : 'Nee'}</dd>
            </dl>
          </section>
        )}

        {tenant.notes && (
          <section aria-labelledby="notes-title">
            <h2 id="notes-title" className="text-[11px] font-semibold tracking-wider text-subtle uppercase">
              Notities
            </h2>
            <p className="mt-2 text-sm whitespace-pre-line text-fg-3">{tenant.notes}</p>
          </section>
        )}
      </div>

      {removing && <RemoveDialog tenant={tenant} onClose={() => setRemoving(false)} onRemoved={onRemoved} />}
    </div>
  );
}

/** Sign-in with your own admin account for this tenant; kept in server memory only. */
function SignInCard({ tenant, control, busy }: { tenant: Tenant; control: SignInControl; busy: boolean }) {
  const [exchange, setExchange] = useState(true);
  const [elapsed, setElapsed] = useState(0);
  const session = tenant.session;
  const signingIn = isSigningIn(tenant, control);
  const signedIn = isSignedIn(tenant, control);
  const otherSignIn = control.signingInId !== null && control.signingInId !== tenant.id;
  const error = control.error?.id === tenant.id ? control.error.message : null;
  const expected = tenant.signInAccount;
  const otherAccount = signedIn && expected && session?.account && session.account.toLowerCase() !== expected.toLowerCase();
  const services: SignInService[] = exchange ? ['graph', 'exchange'] : ['graph'];

  useEffect(() => {
    if (!signingIn) return;
    // A sign-in that was already running (for example before a reload) counts from its real start.
    const started = session?.startedAt ? Date.parse(session.startedAt) || Date.now() : Date.now();
    setElapsed(0);
    const timer = window.setInterval(() => setElapsed(Date.now() - started), 500);
    return () => window.clearInterval(timer);
  }, [signingIn]);

  const button =
    'flex h-9 items-center gap-2 rounded-md px-3.5 text-sm whitespace-nowrap transition disabled:cursor-not-allowed disabled:opacity-50';

  return (
    <div className="mt-3 space-y-3">
      {signingIn ? (
        <div
          role="status"
          className="flex flex-wrap items-center gap-3 rounded-lg border border-accent/30 bg-accent/10 px-3.5 py-3"
        >
          <LoaderCircle className="size-4 shrink-0 animate-spin text-accent" aria-hidden="true" />
          <div className="min-w-56 flex-1 text-sm text-fg">
            <p>
              Meld je aan in het browservenster dat nu geopend is
              {expected ? (
                <>
                  {' '}
                  met <strong className="font-semibold">{expected}</strong>
                </>
              ) : null}
              .
            </p>
            <p className="mt-0.5 text-xs text-muted">
              Voor Exchange Online volgt soms een tweede venster. Na 5 minuten stopt JorShell met wachten.
            </p>
          </div>
          <span className="text-xs text-muted tabular-nums">{formatDuration(elapsed)}</span>
          <button
            type="button"
            onClick={() => control.signOut(tenant.id)}
            className={cx(button, 'border border-line bg-panel text-fg-2 hover:border-line-strong')}
          >
            <X className="size-4" aria-hidden="true" />
            Annuleren
          </button>
        </div>
      ) : signedIn && session ? (
        <div className="flex flex-wrap items-center gap-3 rounded-lg border border-risk-read/30 bg-risk-read/5 px-3.5 py-3">
          <span className="grid size-8 shrink-0 place-items-center rounded-full bg-risk-read/15">
            <UserRound className="size-4 text-risk-read" aria-hidden="true" />
          </span>
          <div className="min-w-56 flex-1">
            <p className="text-sm wrap-anywhere text-fg">
              Aangemeld als <strong className="font-semibold">{session.account}</strong>
            </p>
            <p className="mt-0.5 text-xs text-muted">
              {session.access === 'change' ? 'Lezen en wijzigen' : 'Lezen'} ·{' '}
              {session.services.map((service) => (service === 'graph' ? 'Microsoft Graph' : 'Exchange Online')).join(' en ')}
              {session.signedInAt ? ` · sinds ${formatDateTime(session.signedInAt)}` : ''}
            </p>
          </div>
          <div className="flex gap-2">
            <button
              type="button"
              onClick={() => control.signIn(tenant.id, services)}
              disabled={busy || control.signingInId !== null}
              title="Opnieuw aanmelden, bijvoorbeeld na het activeren van een rol in PIM"
              className={cx(button, 'border border-line text-fg-2 enabled:hover:border-line-strong')}
            >
              <LogIn className="size-4" aria-hidden="true" />
              Opnieuw
            </button>
            <button
              type="button"
              onClick={() => control.signOut(tenant.id)}
              disabled={busy}
              className={cx(button, 'border border-line text-fg-2 enabled:hover:border-line-strong')}
            >
              <LogOut className="size-4" aria-hidden="true" />
              Afmelden
            </button>
          </div>
        </div>
      ) : (
        <div className="flex flex-wrap items-center gap-3 rounded-lg border border-line/70 bg-canvas/60 px-3.5 py-3">
          <div className="min-w-60 flex-1 text-sm text-fg-3">
            <p>
              Niet aangemeld. Meld je aan met je beheerdersaccount
              {expected ? (
                <>
                  {' '}
                  (<span className="text-fg">{expected}</span>)
                </>
              ) : (
                ` van ${tenant.displayName}`
              )}
              .
            </p>
            <p className="mt-0.5 text-xs text-subtle">
              De aanmelding blijft alleen in het geheugen van JorShell: na afsluiten meld je opnieuw aan.
            </p>
          </div>
          <div className="flex items-center gap-3">
            <label className="flex items-center gap-2 text-xs whitespace-nowrap text-fg-3">
              <input
                type="checkbox"
                checked={exchange}
                onChange={(e) => setExchange(e.target.checked)}
                className="size-4 accent-accent"
              />
              Ook Exchange Online
            </label>
            <button
              type="button"
              onClick={() => control.signIn(tenant.id, services)}
              disabled={busy || otherSignIn}
              title={otherSignIn ? 'Er loopt al een aanmelding voor een andere tenant.' : undefined}
              className={cx(button, 'bg-accent font-semibold text-on-accent enabled:hover:bg-accent-hover')}
            >
              <LogIn className="size-4" aria-hidden="true" />
              Aanmelden
            </button>
          </div>
        </div>
      )}

      {otherAccount && (
        <p className="flex items-start gap-2 text-xs text-risk-change">
          <TriangleAlert className="mt-px size-3.5 shrink-0" aria-hidden="true" />
          Je bent aangemeld met een ander account dan in het profiel staat ({expected}). Controleer of dit de juiste klant is.
        </p>
      )}
      {error && !signingIn && (
        <p
          role="alert"
          className="flex items-start gap-2 rounded-md border border-risk-destructive/40 bg-risk-destructive/10 px-3 py-2 text-sm text-fg"
        >
          <CircleAlert className="mt-0.5 size-4 shrink-0 text-risk-destructive" aria-hidden="true" />
          {error}
        </p>
      )}
    </div>
  );
}

function RoleResult({ result }: { result: ConnectionTestResult['roles'][number] }) {
  const graph = result.services.graph;
  const missing = detailList(graph, 'missingPermissions');
  const unexpected = detailList(graph, 'unexpectedPermissions');
  const organization = graph?.detail && typeof graph.detail.organization === 'string' ? graph.detail.organization : null;
  const account = result.account ?? (graph?.detail && typeof graph.detail.account === 'string' ? graph.detail.account : null);
  const ownAccount = result.role === 'Account';

  return (
    <div className="rounded-lg border border-line/70 bg-panel/60 p-3.5">
      <div className="flex flex-wrap items-center gap-2">
        <span className="text-[13px] font-semibold text-fg">
          {ownAccount ? 'Eigen account' : result.role === 'Reader' ? 'JorShell-Reader' : 'JorShell-Operator'}
        </span>
        {organization && <span className="text-xs text-muted">· {organization}</span>}
        {account && <span className="text-xs text-muted">· {account}</span>}
      </div>
      <ul className="mt-2 space-y-1 text-xs">
        {result.certificate && <CheckLine label="Certificaat" check={result.certificate} />}
        {(['graph', 'exchange', 'teams'] as const).map((key) => {
          const check = result.services[key];
          return check ? <CheckLine key={key} label={SERVICE_LABEL[key]} check={check} /> : null;
        })}
      </ul>
      {(missing.length > 0 || unexpected.length > 0) && (
        <div className="mt-2.5 space-y-1.5 text-xs">
          {missing.length > 0 && (
            <p className="text-risk-change">
              {ownAccount ? 'Nog niet toegestaan voor Microsoft Graph Command Line Tools:' : 'Ontbrekende rechten:'}{' '}
              <span className="font-mono text-[11px] text-fg-3">{missing.join(', ')}</span>
            </p>
          )}
          {unexpected.length > 0 && !ownAccount && (
            <p className="text-risk-destructive">
              Schrijfrechten op de Reader-app: <span className="font-mono text-[11px] text-fg-3">{unexpected.join(', ')}</span>
            </p>
          )}
        </div>
      )}
    </div>
  );
}

function CheckLine({ label, check }: { label: string; check: CheckResult }) {
  return (
    <li className="flex items-start gap-2">
      <span className="mt-1">
        <StatusDot status={check.status} />
      </span>
      <span className="w-20 shrink-0 text-fg-3">{label}</span>
      <span className="min-w-0 wrap-anywhere text-muted">{check.message}</span>
    </li>
  );
}

function detailList(check: CheckResult | undefined, key: string): string[] {
  const value = check?.detail?.[key];
  return Array.isArray(value) ? value.filter((item): item is string => typeof item === 'string') : [];
}

function CopyLine({ text }: { text: string }) {
  const [copied, setCopied] = useState(false);
  return (
    <div className="mt-2 flex items-center gap-2 rounded-md border border-line bg-well px-3 py-2">
      <code className="min-w-0 flex-1 truncate font-mono text-xs text-accent" title={text}>
        {text} -WhatIf
      </code>
      <button
        type="button"
        onClick={() => {
          void navigator.clipboard.writeText(`${text} -WhatIf`).then(() => {
            setCopied(true);
            window.setTimeout(() => setCopied(false), 1500);
          });
        }}
        className="flex shrink-0 items-center gap-1 text-xs text-muted hover:text-fg"
      >
        {copied ? <Check className="size-3.5 text-risk-read" aria-hidden="true" /> : <Copy className="size-3.5" aria-hidden="true" />}
        {copied ? 'Gekopieerd' : 'Kopiëren'}
      </button>
    </div>
  );
}

function RemoveDialog({ tenant, onClose, onRemoved }: { tenant: Tenant; onClose: () => void; onRemoved: () => void }) {
  const [typed, setTyped] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const matches = typed.trim() === tenant.displayName;

  useEffect(() => {
    inputRef.current?.focus();
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') onClose();
    };
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [onClose]);

  const remove = async () => {
    setBusy(true);
    setError(null);
    try {
      await api.removeTenant(tenant.id, typed.trim());
      onRemoved();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Verwijderen mislukt.');
      setBusy(false);
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 grid place-items-center bg-well/70 p-6"
      role="presentation"
      onMouseDown={(e) => e.target === e.currentTarget && onClose()}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="remove-title"
        className="w-full max-w-md rounded-xl border border-line bg-panel shadow-2xl shadow-black/50"
      >
        <div className="flex items-start justify-between gap-3 border-b border-line/60 px-5 py-4">
          <h2 id="remove-title" className="text-[15px] font-semibold text-fg">
            Tenantprofiel verwijderen
          </h2>
          <button type="button" onClick={onClose} aria-label="Sluiten" className="text-muted hover:text-fg">
            <X className="size-4" aria-hidden="true" />
          </button>
        </div>
        <div className="space-y-3 px-5 py-4 text-sm text-fg-3">
          <p>
            Alleen het profiel in JorShell verdwijnt. De app-registraties in de tenant, de certificaten en de run-historie in data/
            {tenant.id} blijven bestaan.
          </p>
          <label htmlFor="confirm-name" className="block text-[13px] text-fg-2">
            Typ <strong className="font-semibold text-fg">{tenant.displayName}</strong> om te bevestigen
          </label>
          <input
            id="confirm-name"
            ref={inputRef}
            value={typed}
            onChange={(e) => setTyped(e.target.value)}
            autoComplete="off"
            className={cx(inputClass, 'h-9')}
          />
          {error && <p className="text-xs text-risk-destructive">{error}</p>}
        </div>
        <div className="flex justify-end gap-2 border-t border-line/60 px-5 py-3.5">
          <button
            type="button"
            onClick={onClose}
            className="h-9 rounded-md border border-line px-4 text-sm text-fg-3 hover:text-fg"
          >
            Annuleren
          </button>
          <button
            type="button"
            disabled={!matches || busy}
            onClick={() => void remove()}
            className="flex h-9 items-center gap-2 rounded-md bg-risk-destructive px-4 text-sm font-semibold text-on-accent transition disabled:cursor-not-allowed disabled:opacity-40"
          >
            {busy ? <LoaderCircle className="size-4 animate-spin" aria-hidden="true" /> : <Trash2 className="size-4" aria-hidden="true" />}
            Verwijderen
          </button>
        </div>
      </div>
    </div>
  );
}
