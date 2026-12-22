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
  UserRound,
  X,
} from 'lucide-react';
import { api, ApiError } from '../api';
import type { Check as CheckResult, ConnectionTestResult, ConnectionTestRun, Tenant } from '../types';
import { SERVICE_LABEL, formatDateTime, servicesFor } from '../lib/connection';
import { isSignedIn, isSigningIn, type SignInControl, type SignInService } from '../lib/useSignIn';
import { cx, formatDuration, formatTime, safeColor } from '../lib/util';
import { AuthModeBadge, StatusDot, StatusPill } from './Badges';
import { TenantMark } from './ui';
import { EmptyState } from './EmptyState';
import { inputClass } from './ParameterField';
import { TenantForm } from './TenantForm';
import { badgeClass, Banner, buttonClass, CopyButton, Dialog, PageHeader, toneClass } from './ui';
import { copyText, toast } from '../lib/toast';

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
    <div className="flex min-h-0 min-w-0 flex-1 flex-col">
      <PageHeader
        title="Tenantbeheer"
        description={`${tenants.length === 1 ? '1 tenant' : `${tenants.length} tenants`} · aanmelden, verbinding testen en instellingen`}
        actions={
          <button type="button" onClick={() => setMode({ kind: 'add' })} className={buttonClass.secondary}>
            <Plus className="size-3.5" aria-hidden="true" />
            Tenant toevoegen
          </button>
        }
      />
      <div className="flex min-h-0 flex-1">
        <section aria-label="Tenants" className="flex w-80 shrink-0 flex-col border-r border-line-subtle bg-panel/40">
          {warnings.length > 0 && (
            <div className="space-y-1 border-b border-line-subtle bg-risk-change/5 px-4 py-2.5">
              {warnings.map((warning) => (
                <p key={warning} className="flex gap-1.5 text-meta leading-relaxed text-risk-change">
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
                      <span className="flex items-center gap-1.5 truncate text-body font-medium text-fg">
                        {tenant.displayName}
                        {tenant.id === activeId && <span className={cx(badgeClass, toneClass.info, 'px-1 text-micro')}>Actief</span>}
                      </span>
                      <span className="truncate text-meta text-muted">{tenant.primaryDomain}</span>
                    </span>
                    {testingId === tenant.id || isSigningIn(tenant, signIn) ? (
                      <LoaderCircle
                        className="size-3.5 animate-spin text-accent"
                        aria-label={testingId === tenant.id ? 'Wordt getest' : 'Aanmelden loopt'}
                      />
                    ) : isSignedIn(tenant, signIn) ? (
                      <span data-tip={`Aangemeld als ${tenant.session?.account ?? ''}`}>
                        <UserRound className="size-3.5 text-risk-read" aria-label="Aangemeld" />
                      </span>
                    ) : (
                      <span data-tip={`Laatste test: ${tenant.connection.overall}`}>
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
  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <header className="border-b border-line bg-canvas px-6 pt-5 pb-5">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="flex min-w-0 flex-1 basis-80 items-start gap-3.5">
            <TenantMark color={tenant.accentColor} />
            <div className="min-w-0">
              <h2 className="truncate text-title font-semibold tracking-tight text-fg">{tenant.displayName}</h2>
              <div className="mt-1.5 flex flex-wrap items-center gap-1.5">
                <AuthModeBadge mode={tenant.authMode} />
                {tenant.isHybrid && <span className={cx(badgeClass, toneClass.neutral)}>Hybride</span>}
                {isActive && <span className={cx(badgeClass, toneClass.info)}>Actieve tenant</span>}
              </div>
              <p className="mt-2 flex flex-wrap items-center gap-x-1.5 text-xs text-muted">
                {tenant.primaryDomain}
                {tenant.initialDomain ? ` · ${tenant.initialDomain}` : ''} ·
                <span className="flex items-center gap-1.5">
                  <code className="font-mono whitespace-nowrap">{tenant.tenantId}</code>
                  <CopyButton value={tenant.tenantId} label="Tenant-ID kopiëren" />
                </span>
              </p>
            </div>
          </div>
          <div className="flex gap-2">
            {!isActive && onActivate && (
              <button type="button" onClick={() => onActivate(tenant.id)} className={buttonClass.secondary}>
                <Check className="size-3.5" aria-hidden="true" />
                Actief maken
              </button>
            )}
            <button type="button" onClick={onEdit} disabled={testing || signingIn} className={buttonClass.secondary}>
              <Pencil className="size-3.5" aria-hidden="true" />
              Bewerken
            </button>
            <button
              type="button"
              onClick={() => setRemoving(true)}
              disabled={testing || signingIn}
              aria-label={`${tenant.displayName} verwijderen`}
              data-tip="Tenantprofiel verwijderen"
              className={cx(buttonClass.secondary, 'px-2! enabled:hover:border-risk-destructive/60 enabled:hover:text-risk-destructive')}
            >
              <Trash2 className="size-3.5" aria-hidden="true" />
            </button>
          </div>
        </div>
      </header>

      <div className="min-h-0 flex-1 space-y-4 overflow-y-auto bg-page px-6 py-5">
        {delegated && (
          <section aria-labelledby="signin-title" className="surface rounded-xl p-4">
            <h2 id="signin-title" className="eyebrow">
              Aanmelding
            </h2>
            <SignInCard tenant={tenant} control={signIn} busy={testing} />
          </section>
        )}

        <section aria-labelledby="connection-title" className="surface rounded-xl p-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-2.5">
              <h2 id="connection-title" className="eyebrow">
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
                    className={cx(inputClass, 'h-8 w-44! pr-8 text-xs')}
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
                data-tip={cannotTest ?? undefined}
                className={buttonClass.primary}
              >
                {testing ? (
                  <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
                ) : (
                  <PlugZap className="size-3.5" aria-hidden="true" />
                )}
                Test verbinding
              </button>
            </div>
          </div>

          {testing && (
            <Banner
              tone="info"
              busy
              className="mt-3"
              action={<span className="text-xs text-muted tabular-nums">{formatDuration(elapsed)}</span>}
            >
              Verbindingen testen in een apart PowerShell-proces…
            </Banner>
          )}
          {otherTestRunning && !testing && (
            <p className="mt-3 text-xs text-muted">Er loopt al een verbindingstest voor een andere tenant.</p>
          )}
          {runError && !testing && (
            <Banner tone="danger" className="mt-3">
              {runError}
            </Banner>
          )}

          <div className="mt-4 grid grid-cols-[repeat(auto-fill,minmax(15rem,1fr))] gap-2.5">
            {servicesFor(tenant).map((service) => {
              const check = tenant.connection.services[service];
              return (
                <div key={service} className="rounded-lg border border-line-subtle bg-canvas/60 p-3">
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-body font-semibold text-fg">{SERVICE_LABEL[service]}</span>
                    <StatusPill status={check.status} />
                  </div>
                  {/* The pill already says it; the message only adds something once there is a result. */}
                  {!/^nog niet getest\.?$/i.test(check.message.trim()) && (
                    <p className="mt-2 text-xs leading-relaxed wrap-anywhere text-muted">{check.message}</p>
                  )}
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
                <ol className="mt-2 max-h-56 overflow-y-auto rounded-md border border-line bg-well px-3 py-2 font-mono text-meta leading-relaxed">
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
          <section aria-labelledby="apps-title" className="surface rounded-xl p-4">
            <h2 id="apps-title" className="eyebrow">
              App-registraties
            </h2>
            <dl className="mt-3 grid gap-2.5 md:grid-cols-2">
              {(['reader', 'operator'] as const).map((key) => {
                const app = tenant.apps[key];
                return (
                  <div key={key} className="rounded-lg border border-line-subtle bg-canvas/60 p-3">
                    <dt className="text-body font-semibold text-fg">{key === 'reader' ? 'JorShell-Reader' : 'JorShell-Operator'}</dt>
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
            <div className="mt-3 rounded-lg border border-line-subtle bg-well/60 p-3">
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
          <section aria-labelledby="hybrid-title" className="surface rounded-xl p-4">
            <h2 id="hybrid-title" className="eyebrow">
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
          <section aria-labelledby="notes-title" className="surface rounded-xl p-4">
            <h2 id="notes-title" className="eyebrow">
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

  return (
    <div className="mt-3 space-y-3">
      {signingIn ? (
        <Banner
          tone="info"
          busy
          action={
            <div className="flex items-center gap-3">
              <span className="text-xs text-muted tabular-nums">{formatDuration(elapsed)}</span>
              <button type="button" onClick={() => control.signOut(tenant.id)} className={buttonClass.secondary}>
                <X className="size-3.5" aria-hidden="true" />
                Annuleren
              </button>
            </div>
          }
        >
          <div className="min-w-56">
            <p className="text-fg">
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
        </Banner>
      ) : signedIn && session ? (
        <Banner
          tone="success"
          action={
            <div className="flex gap-2">
              <button
                type="button"
                onClick={() => control.signIn(tenant.id, services)}
                disabled={busy || control.signingInId !== null}
                data-tip="Opnieuw aanmelden, bijvoorbeeld na het activeren van een rol in PIM"
                className={buttonClass.secondary}
              >
                <LogIn className="size-3.5" aria-hidden="true" />
                Opnieuw
              </button>
              <button type="button" onClick={() => control.signOut(tenant.id)} disabled={busy} className={buttonClass.secondary}>
                <LogOut className="size-3.5" aria-hidden="true" />
                Afmelden
              </button>
            </div>
          }
        >
          <div className="min-w-56">
            <p className="wrap-anywhere text-fg">
              Aangemeld als <strong className="font-semibold">{session.account}</strong>
            </p>
            <p className="mt-0.5 text-xs text-muted">
              {session.access === 'change' ? 'Lezen en wijzigen' : 'Lezen'} ·{' '}
              {session.services.map((service) => (service === 'graph' ? 'Microsoft Graph' : 'Exchange Online')).join(' en ')}
              {session.signedInAt ? ` · sinds ${formatDateTime(session.signedInAt)}` : ''}
            </p>
          </div>
        </Banner>
      ) : (
        <div className="flex flex-wrap items-center gap-3 rounded-xl border border-line bg-canvas px-4 py-3">
          <div className="min-w-60 flex-1 text-body text-fg-3">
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
              <input type="checkbox" checked={exchange} onChange={(e) => setExchange(e.target.checked)} className="size-4 accent-accent" />
              Ook Exchange Online
            </label>
            <button
              type="button"
              onClick={() => control.signIn(tenant.id, services)}
              disabled={busy || otherSignIn}
              data-tip={otherSignIn ? 'Er loopt al een aanmelding voor een andere tenant.' : undefined}
              className={buttonClass.primary}
            >
              <LogIn className="size-3.5" aria-hidden="true" />
              Aanmelden
            </button>
          </div>
        </div>
      )}

      {otherAccount && (
        <Banner>
          Je bent aangemeld met een ander account dan in het profiel staat ({expected}). Controleer of dit de juiste klant is.
        </Banner>
      )}
      {error && !signingIn && <Banner tone="danger">{error}</Banner>}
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
    <div className="rounded-lg border border-line-subtle bg-panel/60 p-3.5">
      <div className="flex flex-wrap items-center gap-2">
        <span className="text-body font-semibold text-fg">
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
              <span className="font-mono text-meta text-fg-3">{missing.join(', ')}</span>
            </p>
          )}
          {unexpected.length > 0 && !ownAccount && (
            <p className="text-risk-destructive">
              Schrijfrechten op de Reader-app: <span className="font-mono text-meta text-fg-3">{unexpected.join(', ')}</span>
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
      <code className="min-w-0 flex-1 truncate font-mono text-xs text-accent" data-tip={text}>
        {text} -WhatIf
      </code>
      <button
        type="button"
        onClick={() => {
          void copyText(`${text} -WhatIf`, 'Opdracht gekopieerd').then((ok) => {
            if (!ok) return;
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

  useEffect(() => inputRef.current?.focus(), []);

  const remove = async () => {
    setBusy(true);
    setError(null);
    try {
      await api.removeTenant(tenant.id, typed.trim());
      toast(`Tenant ${tenant.displayName} verwijderd`);
      onRemoved();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Verwijderen mislukt.');
      setBusy(false);
    }
  };

  return (
    <Dialog
      tone="danger"
      title="Tenantprofiel verwijderen"
      description="Alleen het profiel in JorShell verdwijnt. Wil je de tenant later weer beheren, dan voeg je hem opnieuw toe."
      onClose={onClose}
      footer={
        <>
          <button type="button" onClick={onClose} className={buttonClass.secondary}>
            Annuleren
          </button>
          <button type="button" disabled={!matches || busy} onClick={() => void remove()} className={buttonClass.danger}>
            {busy ? (
              <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
            ) : (
              <Trash2 className="size-3.5" aria-hidden="true" />
            )}
            Verwijderen
          </button>
        </>
      }
    >
      <div className="space-y-3">
        <p>De app-registraties in de tenant, de certificaten en de run-historie in data/{tenant.id} blijven bestaan.</p>
        <label htmlFor="confirm-name" className="block text-body text-fg-2">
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
    </Dialog>
  );
}
