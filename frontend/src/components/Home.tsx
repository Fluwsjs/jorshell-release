import { useEffect, useState, type ReactNode } from 'react';
import { ArrowRight, LoaderCircle } from 'lucide-react';
import { api } from '../api';
import type { ActionManifest, AssessmentSummary, RunRecord, RunStatus, Tenant, View } from '../types';
import { SERVICE_LABEL, STATUS_LABEL, formatDate, formatDateTime, servicesFor } from '../lib/connection';
import { isSignedIn, isSigningIn, type SignInControl } from '../lib/useSignIn';
import { cx, safeColor } from '../lib/util';
import { RiskBadge, StatusDot } from './Badges';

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

const RUN_STATUS: Record<RunStatus, { label: string; className: string }> = {
  running: { label: 'loopt', className: 'text-accent' },
  success: { label: 'gereed', className: 'text-risk-read' },
  failed: { label: 'mislukt', className: 'text-risk-destructive' },
  cancelled: { label: 'gestopt', className: 'text-muted' },
  interrupted: { label: 'onderbroken', className: 'text-risk-change' },
};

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

type Load<T> = { kind: 'loading' } | { kind: 'error'; message: string } | { kind: 'ready'; value: T };

function useLoad<T>(load: () => Promise<T>, deps: unknown[]): Load<T> {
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

/** The start screen of a tenant: connection, last assessment, recent runs and the actions you use most. */
export function Home({ tenant, actions, favorites, refreshKey, signIn, onSignIn, onView, onSelectAction, onOpenRun }: Props) {
  const runs = useLoad(() => api.runs(tenant.id), [tenant.id, refreshKey]);
  const assessments = useLoad(() => api.assessments(tenant.id), [tenant.id, refreshKey]);

  const quick = [...favorites, ...COMMON_ACTIONS.filter((id) => !favorites.includes(id))]
    .map((id) => actions.find((a) => a.id === id))
    .filter((a): a is ActionManifest => a !== undefined)
    .slice(0, 10);

  return (
    <section aria-label="Start" className="flex min-w-0 flex-1 flex-col overflow-y-auto">
      <header className="border-b border-line px-6 pt-5 pb-4">
        <div className="flex items-center gap-3">
          <span className="size-3 shrink-0 rounded-sm" style={{ backgroundColor: safeColor(tenant.accentColor) }} aria-hidden="true" />
          <h1 className="text-lg font-semibold">{tenant.displayName}</h1>
        </div>
        <dl className="mt-1.5 flex flex-wrap gap-x-5 gap-y-1 pl-6 text-xs text-muted">
          <Fact label="Domein" mono>
            {tenant.primaryDomain}
          </Fact>
          <Fact label="Tenant-ID" mono>
            {tenant.tenantId}
          </Fact>
          <Fact label="Verbinden">{tenant.authMode === 'delegated' ? 'met je eigen account' : 'met app-registraties'}</Fact>
          {tenant.isHybrid && <Fact label="Soort">hybride (on-prem AD)</Fact>}
        </dl>
      </header>

      <div className="grid gap-px bg-line xl:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_minmax(0,1.3fr)]">
        <Block title="Verbinding" action={{ label: 'Tenants beheren', onClick: () => onView({ kind: 'tenants' }) }}>
          <SessionLine tenant={tenant} signIn={signIn} onSignIn={onSignIn} />
          <table className="mt-3 w-full text-xs">
            <tbody>
              {servicesFor(tenant).map((service) => {
                const check = tenant.connection.services[service];
                return (
                  <tr key={service} className="border-t border-line/70">
                    <td className="w-24 py-1.5 font-medium text-fg-2">{SERVICE_LABEL[service]}</td>
                    <td className="py-1.5">
                      <span className="inline-flex items-center gap-1.5 text-fg-3">
                        <StatusDot status={check.status} />
                        {STATUS_LABEL[check.status]}
                      </span>
                    </td>
                    <td className="py-1.5 text-right text-subtle">{formatDateTime(check.testedAt)}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </Block>

        <Block title="Laatste assessment" action={{ label: 'Assessments', onClick: () => onView({ kind: 'assessments' }) }}>
          {assessments.kind === 'loading' ? (
            <Loading />
          ) : assessments.kind === 'error' ? (
            <p className="text-xs text-risk-destructive">{assessments.message}</p>
          ) : assessments.value.length === 0 ? (
            <p className="text-xs leading-relaxed text-muted">
              Nog geen assessment. Het assessment leest de tenant door op MFA, beheerders, Conditional Access, apps, Exchange en Intune, en
              wijzigt niets.
            </p>
          ) : (
            <AssessmentSummaryView summary={assessments.value[0]} />
          )}
        </Block>

        <Block title="Recente runs" action={{ label: 'Run-historie', onClick: () => onView({ kind: 'history' }) }}>
          {runs.kind === 'loading' ? (
            <Loading />
          ) : runs.kind === 'error' ? (
            <p className="text-xs text-risk-destructive">{runs.message}</p>
          ) : runs.value.length === 0 ? (
            <p className="text-xs text-muted">Nog geen runs voor deze tenant.</p>
          ) : (
            <ul className="-mx-2">
              {runs.value.slice(0, 7).map((run) => (
                <li key={run.runId}>
                  <button
                    type="button"
                    onClick={() => onOpenRun(run)}
                    className="flex w-full items-baseline gap-3 rounded-md px-2 py-1.5 text-left text-xs transition hover:bg-raised"
                  >
                    <span className="w-24 shrink-0 font-mono text-[11px] text-subtle">{formatDateTime(run.startedAt)}</span>
                    <span className="min-w-0 flex-1 truncate text-fg-2">
                      {run.actionName}
                      {run.whatIf && <span className="text-preview"> · preview</span>}
                    </span>
                    <span className={cx('shrink-0', RUN_STATUS[run.status].className)}>{RUN_STATUS[run.status].label}</span>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </Block>
      </div>

      <div className="border-t border-line px-6 py-4">
        <h2 className="text-[13px] font-semibold text-fg-2">{favorites.length ? 'Favorieten en veelgebruikt' : 'Veelgebruikt'}</h2>
        <ul className="mt-2 grid gap-x-6 md:grid-cols-2">
          {quick.map((action) => (
            <li key={action.id}>
              <button
                type="button"
                onClick={() => onSelectAction(action)}
                className="group flex w-full items-center gap-3 border-b border-line/70 py-2 text-left text-[13px] transition hover:text-fg"
              >
                <span className="w-20 shrink-0 text-xs text-subtle">{action.product}</span>
                <span className="min-w-0 flex-1 truncate text-fg-2 group-hover:text-fg">{action.name}</span>
                <RiskBadge risk={action.risk} />
                <ArrowRight className="size-3.5 shrink-0 text-subtle opacity-0 transition group-hover:opacity-100" aria-hidden="true" />
              </button>
            </li>
          ))}
        </ul>
      </div>
    </section>
  );
}

function Fact({ label, mono = false, children }: { label: string; mono?: boolean; children: ReactNode }) {
  return (
    <div className="flex gap-1.5">
      <dt>{label}</dt>
      <dd className={cx('text-fg-3', mono && 'font-mono text-[11.5px]')}>{children}</dd>
    </div>
  );
}

function Block({ title, action, children }: { title: string; action?: { label: string; onClick: () => void }; children: ReactNode }) {
  return (
    <div className="bg-canvas px-6 py-4">
      <div className="mb-2.5 flex items-baseline justify-between gap-3">
        <h2 className="text-[13px] font-semibold text-fg-2">{title}</h2>
        {action && (
          <button type="button" onClick={action.onClick} className="text-xs text-accent hover:underline">
            {action.label}
          </button>
        )}
      </div>
      {children}
    </div>
  );
}

function Loading() {
  return (
    <p className="flex items-center gap-2 text-xs text-muted">
      <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
      Laden…
    </p>
  );
}

function SessionLine({ tenant, signIn, onSignIn }: { tenant: Tenant; signIn: SignInControl; onSignIn: () => void }) {
  if (tenant.authMode !== 'delegated') {
    return <p className="text-xs text-fg-3">Verbindt met de app-registraties JorShell-Reader en JorShell-Operator.</p>;
  }
  if (isSigningIn(tenant, signIn)) {
    return <p className="text-xs text-fg-3">Bezig met aanmelden in je browser…</p>;
  }
  if (isSignedIn(tenant, signIn) && tenant.session) {
    return (
      <p className="text-xs text-fg-3">
        Aangemeld als <span className="font-mono text-[11.5px] text-fg-2">{tenant.session.account}</span>
        {tenant.session.access === 'change' ? ', met wijzigrechten' : ', alleen lezen'}
        {tenant.session.services.includes('exchange') ? ', met Exchange Online.' : ', zonder Exchange Online.'}
      </p>
    );
  }
  return (
    <div className="flex items-center justify-between gap-3">
      <p className="text-xs text-fg-3">Niet aangemeld.</p>
      <button
        type="button"
        onClick={onSignIn}
        disabled={signIn.signingInId !== null}
        className="h-7 rounded-md bg-accent px-3 text-xs font-medium text-on-accent transition enabled:hover:bg-accent-hover disabled:opacity-50"
      >
        Aanmelden
      </button>
    </div>
  );
}

function AssessmentSummaryView({ summary }: { summary: AssessmentSummary }) {
  const score = summary.summary.score;
  const counts = summary.summary.counts;
  const previous = summary.comparison?.previousScore ?? null;
  const delta = score !== null && previous !== null ? score - previous : null;
  return (
    <div>
      <div className="flex items-baseline gap-2">
        <span className="font-mono text-3xl font-semibold tabular-nums">{score ?? '–'}</span>
        <span className="text-xs text-muted">/ 100</span>
        {delta !== null && delta !== 0 && (
          <span className={cx('text-xs font-medium', delta > 0 ? 'text-risk-read' : 'text-risk-destructive')}>
            {delta > 0 ? '+' : ''}
            {delta} sinds vorige
          </span>
        )}
      </div>
      <p className="mt-1 text-xs text-subtle">
        {formatDate(summary.finishedAt)}
        {summary.partial && ' · niet alle onderdelen'}
      </p>
      <dl className="mt-3 grid grid-cols-3 gap-2 text-xs">
        <Count label="Niet in orde" value={counts.Fail} className="text-risk-destructive" />
        <Count label="Aandacht" value={counts.Warning} className="text-risk-change" />
        <Count label="In orde" value={counts.Pass} className="text-risk-read" />
      </dl>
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
    <div className="border-l-2 border-line pl-2">
      <dt className="text-subtle">{label}</dt>
      <dd className={cx('font-mono text-base font-semibold tabular-nums', className)}>{value}</dd>
    </div>
  );
}
