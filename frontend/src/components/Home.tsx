import { useEffect, useState, type ReactNode } from 'react';
import { Activity, ArrowRight, Building2, ClipboardCheck, PencilLine, ShieldAlert, ShieldCheck, UserSearch } from 'lucide-react';
import { api } from '../api';
import type { ActionManifest, AssessmentSummary, RunRecord, Tenant, View } from '../types';
import { SERVICE_LABEL, STATUS_LABEL, formatDate, formatDateTime, serviceStatus, servicesFor } from '../lib/connection';
import { productInfo } from '../lib/products';
import { isSignedIn, isSigningIn, type SignInControl } from '../lib/useSignIn';
import { cx, personName, safeColor } from '../lib/util';
import { RiskBadge, StatusDot } from './Badges';
import { EmptyState } from './EmptyState';
import { ListSkeleton } from './Table';
import { Card, CardLink, PageHeader, RunStatusBadge, Stat, buttonClass } from './ui';

/** Actions a service desk uses most; shown on the start screen when they exist. */
const COMMON_ACTIONS = [
  'entra.users.list',
  'entra.users.password.reset',
  'entra.users.signin.set',
  'entra.users.authmethods.list',
  'entra.groups.members.add',
  'exo.mailboxes.permissions.add',
  'exo.mailboxes.autoreply.set',
  'exo.messagetrace',
];

const WEEK_MS = 7 * 24 * 60 * 60 * 1000;

interface Props {
  tenant: Tenant;
  actions: ActionManifest[];
  favorites: string[];
  refreshKey: number;
  signIn: SignInControl;
  onSignIn: () => void;
  onView: (view: View) => void;
  onSelectAction: (action: ActionManifest) => void;
  onOpenRun: (run: RunRecord) => void;
}

export type Load<T> = { kind: 'loading' } | { kind: 'error'; message: string } | { kind: 'ready'; value: T };

export function useLoad<T>(load: () => Promise<T>, deps: unknown[]): Load<T> {
  const [state, setState] = useState<Load<T>>({ kind: 'loading' });
  useEffect(() => {
    let cancelled = false;
    setState({ kind: 'loading' });
    load()
      .then((value) => !cancelled && setState({ kind: 'ready', value }))
      .catch(
        (error: unknown) => !cancelled && setState({ kind: 'error', message: error instanceof Error ? error.message : 'Onbekende fout.' }),
      );
    return () => {
      cancelled = true;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps);
  return state;
}

export function scoreTone(score: number | null): 'default' | 'good' | 'warn' | 'bad' {
  if (score === null) return 'default';
  return score >= 80 ? 'good' : score >= 50 ? 'warn' : 'bad';
}

/** The start screen of a tenant: key figures, connection, last assessment, recent runs and quick actions. */
export function Home({ tenant, actions, favorites, refreshKey, signIn, onSignIn, onView, onSelectAction, onOpenRun }: Props) {
  const runs = useLoad(() => api.runs(tenant.id), [tenant.id, refreshKey]);
  const assessments = useLoad(() => api.assessments(tenant.id), [tenant.id, refreshKey]);

  const quick = [...favorites, ...COMMON_ACTIONS.filter((id) => !favorites.includes(id))]
    .map((id) => actions.find((a) => a.id === id))
    .filter((a): a is ActionManifest => a !== undefined)
    .slice(0, 8);

  const latest = assessments.kind === 'ready' ? (assessments.value[0] ?? null) : null;
  const weekRuns = runs.kind === 'ready' ? runs.value.filter((run) => Date.now() - Date.parse(run.startedAt) < WEEK_MS) : [];
  const weekFailed = weekRuns.filter((run) => run.status === 'failed').length;
  const weekChanges = weekRuns.filter((run) => run.risk !== 'read' && !run.whatIf && run.status === 'success').length;
  const score = latest?.summary.score ?? null;
  const previous = latest?.comparison?.previousScore ?? null;
  const delta = score !== null && previous !== null ? score - previous : null;
  const loading = runs.kind === 'loading' || assessments.kind === 'loading';

  return (
    <section aria-label="Start" className="flex min-w-0 flex-1 flex-col overflow-y-auto bg-page">
      <PageHeader
        title={tenant.displayName}
        leading={<TenantMark color={tenant.accentColor} />}
        description={
          <span className="flex flex-wrap gap-x-4 gap-y-0.5">
            <span className="font-mono text-xs">{tenant.primaryDomain}</span>
            <span className="font-mono text-xs text-subtle">{tenant.tenantId}</span>
            <span>{tenant.authMode === 'delegated' ? 'Verbindt met je eigen account' : 'Verbindt met app-registraties'}</span>
            {tenant.isHybrid && <span>Hybride (on-prem AD)</span>}
          </span>
        }
        actions={
          <>
            <button type="button" onClick={() => onView({ kind: 'user' })} className={buttonClass.secondary}>
              <UserSearch className="size-3.5" aria-hidden="true" />
              Gebruiker zoeken
            </button>
            <button type="button" onClick={() => onView({ kind: 'assessments' })} className={buttonClass.secondary}>
              <ClipboardCheck className="size-3.5" aria-hidden="true" />
              Assessments
            </button>
          </>
        }
      />

      <div className="mx-auto w-full max-w-[1500px] space-y-5 p-6">
        <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
          <Stat
            label="Beveiligingsscore"
            icon={ShieldCheck}
            value={loading ? '…' : (score ?? '–')}
            unit={score !== null ? '/ 100' : undefined}
            tone={scoreTone(score)}
            hint={
              latest ? (
                <>
                  {delta !== null && delta !== 0 && (
                    <span className={delta > 0 ? 'text-risk-read' : 'text-risk-destructive'}>
                      {delta > 0 ? '+' : ''}
                      {delta} sinds vorige ·{' '}
                    </span>
                  )}
                  assessment van {formatDate(latest.finishedAt)}
                </>
              ) : (
                'Nog geen assessment'
              )
            }
          />
          <Stat
            label="Niet in orde"
            icon={ShieldAlert}
            value={loading ? '…' : latest ? latest.summary.counts.Fail : '–'}
            tone={latest && latest.summary.counts.Fail > 0 ? 'bad' : 'default'}
            hint={latest ? `${latest.summary.counts.Warning} vragen aandacht` : 'Uit het laatste assessment'}
          />
          <Stat
            label="Runs, laatste 7 dagen"
            icon={Activity}
            value={loading ? '…' : weekRuns.length}
            hint={weekFailed > 0 ? <span className="text-risk-destructive">{weekFailed} mislukt</span> : 'Geen mislukte runs'}
          />
          <Stat
            label="Wijzigingen, laatste 7 dagen"
            icon={PencilLine}
            value={loading ? '…' : weekChanges}
            hint="Uitgevoerd, previews niet meegeteld"
          />
        </div>

        <div className="grid gap-4 xl:grid-cols-3">
          <Card title="Verbinding" action={<CardLink onClick={() => onView({ kind: 'tenants' })}>Beheren</CardLink>}>
            <SessionLine tenant={tenant} signIn={signIn} onSignIn={onSignIn} />
            <ul className="mt-3 divide-y divide-line rounded-lg border border-line">
              {servicesFor(tenant).map((service) => {
                const check = tenant.connection.services[service];
                const shown = serviceStatus(tenant, service);
                return (
                  <li key={service} className="flex items-center gap-3 px-3 py-2 text-xs">
                    <span className="w-20 font-medium text-fg-2">{SERVICE_LABEL[service]}</span>
                    <span className="flex flex-1 items-center gap-1.5 whitespace-nowrap text-fg-3">
                      <StatusDot status={shown.status} />
                      {shown.label}
                    </span>
                    <span className="whitespace-nowrap text-subtle" title={`Laatste test: ${STATUS_LABEL[check.status]}`}>
                      {formatDateTime(check.testedAt)}
                    </span>
                  </li>
                );
              })}
            </ul>
          </Card>

          <Card title="Laatste assessment" action={<CardLink onClick={() => onView({ kind: 'assessments' })}>Alle assessments</CardLink>}>
            {assessments.kind === 'loading' ? (
              <Loading />
            ) : assessments.kind === 'error' ? (
              <p className="text-xs text-risk-destructive">{assessments.message}</p>
            ) : latest === null ? (
              <EmptyState
                compact
                icon={ClipboardCheck}
                title="Nog geen assessment"
                action={
                  <button type="button" onClick={() => onView({ kind: 'assessments' })} className={buttonClass.primary}>
                    Assessment starten
                  </button>
                }
              >
                Leest MFA, beheerders, Conditional Access, apps, Exchange en Intune, en wijzigt niets.
              </EmptyState>
            ) : (
              <AssessmentBreakdown summary={latest} />
            )}
          </Card>

          <Card title="Recente runs" action={<CardLink onClick={() => onView({ kind: 'history' })}>Run-historie</CardLink>}>
            {runs.kind === 'loading' ? (
              <Loading />
            ) : runs.kind === 'error' ? (
              <p className="text-xs text-risk-destructive">{runs.message}</p>
            ) : runs.value.length === 0 ? (
              <EmptyState compact icon={Activity} title="Nog geen runs">
                Voer een actie uit; hier zie je wat er recent gebeurde.
              </EmptyState>
            ) : (
              <ul className="-mx-2">
                {runs.value.slice(0, 6).map((run) => (
                  <li key={run.runId}>
                    <button
                      type="button"
                      onClick={() => onOpenRun(run)}
                      className="flex w-full items-center gap-3 rounded-md px-2 py-2 text-left transition hover:bg-raised"
                    >
                      <span className="min-w-0 flex-1">
                        <span className="block truncate text-[13px] text-fg-2">
                          {run.actionName}
                          {run.whatIf && <span className="text-preview"> · preview</span>}
                        </span>
                        <span className="block truncate text-[11px] text-subtle">
                          {formatDateTime(run.startedAt)} · {personName(run.user)}
                        </span>
                      </span>
                      <RunStatusBadge status={run.status} />
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </Card>
        </div>

        <Card
          title={favorites.length ? 'Favorieten en veelgebruikt' : 'Veelgebruikte acties'}
          action={<CardLink onClick={() => onView({ kind: 'all' })}>Alle acties</CardLink>}
        >
          <ul className="grid gap-2 sm:grid-cols-2 xl:grid-cols-4">
            {quick.map((action) => {
              const Icon = productInfo(action.product)?.icon ?? Building2;
              return (
                <li key={action.id}>
                  <button
                    type="button"
                    onClick={() => onSelectAction(action)}
                    className="group flex h-full w-full items-start gap-3 rounded-lg border border-line bg-canvas p-3 text-left transition hover:border-line-strong hover:bg-raised"
                  >
                    <span className="grid size-8 shrink-0 place-items-center rounded-md bg-raised text-fg-3 group-hover:bg-raised-2">
                      <Icon className="size-4" aria-hidden="true" />
                    </span>
                    <span className="min-w-0 flex-1">
                      <span className="block truncate text-[13px] font-medium text-fg">{action.name}</span>
                      <span className="mt-1 flex items-center gap-2">
                        <span className="text-[11px] text-subtle">{action.product}</span>
                        <RiskBadge risk={action.risk} />
                      </span>
                    </span>
                    <ArrowRight
                      className="mt-1 size-3.5 shrink-0 text-subtle opacity-0 transition group-hover:opacity-100"
                      aria-hidden="true"
                    />
                  </button>
                </li>
              );
            })}
          </ul>
        </Card>
      </div>
    </section>
  );
}

/** The tenant's own color as a block with a building: recognisable at a glance. */
export function TenantMark({ color, className }: { color: string; className?: string }) {
  const tint = safeColor(color);
  return (
    <span
      className={cx('grid size-10 shrink-0 place-items-center rounded-lg border', className)}
      style={{
        backgroundColor: `color-mix(in srgb, ${tint} 16%, transparent)`,
        borderColor: `color-mix(in srgb, ${tint} 45%, transparent)`,
        color: tint,
      }}
      aria-hidden="true"
    >
      <Building2 className="size-5" />
    </span>
  );
}

function Loading() {
  return <ListSkeleton rows={3} label="Laden…" className="py-1" />;
}

function SessionLine({ tenant, signIn, onSignIn }: { tenant: Tenant; signIn: SignInControl; onSignIn: () => void }) {
  let text: ReactNode;
  let button = false;
  if (tenant.authMode !== 'delegated') {
    text = 'Verbindt met de app-registraties JorShell-Reader en JorShell-Operator.';
  } else if (isSigningIn(tenant, signIn)) {
    text = 'Bezig met aanmelden in je browser…';
  } else if (isSignedIn(tenant, signIn) && tenant.session) {
    text = (
      <>
        Aangemeld als <span className="font-mono text-[11.5px] text-fg-2">{tenant.session.account}</span>
        {tenant.session.access === 'change' ? ', met wijzigrechten' : ', alleen lezen'}
        {tenant.session.services.includes('exchange') ? ', met Exchange Online.' : ', zonder Exchange Online.'}
      </>
    );
  } else {
    text = 'Niet aangemeld. Meld je aan met je beheerdersaccount om acties uit te voeren.';
    button = true;
  }
  return (
    <div className="flex items-center justify-between gap-3">
      <p className="text-xs leading-relaxed text-fg-3">{text}</p>
      {button && (
        <button type="button" onClick={onSignIn} disabled={signIn.signingInId !== null} className={buttonClass.primary}>
          Aanmelden
        </button>
      )}
    </div>
  );
}

function AssessmentBreakdown({ summary }: { summary: AssessmentSummary }) {
  const counts = summary.summary.counts;
  const categories = summary.summary.categories.filter((category) => category.score !== null);
  return (
    <div>
      <dl className="grid grid-cols-3 gap-2 text-xs">
        <Count label="Niet in orde" value={counts.Fail} className="text-risk-destructive" />
        <Count label="Aandacht" value={counts.Warning} className="text-risk-change" />
        <Count label="In orde" value={counts.Pass} className="text-risk-read" />
      </dl>
      {categories.length > 0 && (
        <ul className="mt-4 space-y-2">
          {categories.map((category) => (
            <li key={category.key} className="text-xs">
              <div className="flex justify-between gap-2">
                <span className="truncate text-fg-3">{category.name}</span>
                <span className="text-fg-2 tabular-nums">{category.score}</span>
              </div>
              <div className="mt-1 h-1.5 overflow-hidden rounded-full bg-raised-2">
                <div
                  className={cx(
                    'h-full rounded-full',
                    scoreTone(category.score) === 'good'
                      ? 'bg-risk-read'
                      : scoreTone(category.score) === 'warn'
                        ? 'bg-risk-change'
                        : 'bg-risk-destructive',
                  )}
                  style={{ width: `${category.score ?? 0}%` }}
                />
              </div>
            </li>
          ))}
        </ul>
      )}
      {summary.comparison && (
        <p className="mt-3 text-xs text-muted">
          {summary.comparison.new} nieuw, {summary.comparison.resolved} opgelost sinds {formatDate(summary.comparison.previousAt)}.
        </p>
      )}
    </div>
  );
}

function Count({ label, value, className }: { label: string; value: number; className: string }) {
  return (
    <div className="rounded-lg bg-raised px-3 py-2">
      <dt className="text-subtle">{label}</dt>
      <dd className={cx('mt-0.5 text-lg font-semibold tabular-nums', className)}>{value}</dd>
    </div>
  );
}
