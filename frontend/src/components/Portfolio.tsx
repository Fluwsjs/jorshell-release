import { useEffect, useMemo, useState } from 'react';
import { ArrowRight, ClipboardCheck, History, Plus, Settings2 } from 'lucide-react';
import { api } from '../api';
import type { AssessmentSummary, ParameterValue, RunRecord, Tenant, View } from '../types';
import { SERVICE_LABEL, formatDate, formatDateTime, serviceStatus, servicesFor } from '../lib/connection';
import { isSignedIn, type SignInControl } from '../lib/useSignIn';
import { cx } from '../lib/util';
import { StatusDot } from './Badges';
import { TenantMark } from './ui';
import { PageContainer, PageHeader, RunStatusBadge, ScoreRing, buttonClass, scoreTone } from './ui';
import { Skeleton } from './Table';
import { MorningCheck } from './MorningCheck';
import { MORNING_ACTION } from '../lib/morningcheck';

interface Props {
  tenants: Tenant[];
  activeId: string;
  signIn: SignInControl;
  onOpen: (tenantId: string) => void;
  /** Makes the tenant active and opens one of its screens: the quick actions on a card. */
  onOpenView: (tenantId: string, view: View) => void;
  onManage: () => void;
  onOpenUser: (tenantId: string, upn: string) => void;
  onOpenAction: (tenantId: string, actionId: string, values: Record<string, ParameterValue>) => void;
}

type TenantFacts = { assessment: AssessmentSummary | null; lastRun: RunRecord | null; error: string | null };

/** All customer tenants at a glance: connection, last assessment and last activity. */
export function Portfolio({ tenants, activeId, signIn, onOpen, onOpenView, onManage, onOpenUser, onOpenAction }: Props) {
  const [facts, setFacts] = useState<Record<string, TenantFacts>>({});
  // One request per tenant: the morning check reads the same runs.
  const [runsByTenant, setRunsByTenant] = useState<Record<string, RunRecord[] | undefined>>({});

  useEffect(() => {
    let cancelled = false;
    for (const tenant of tenants) {
      Promise.all([api.assessments(tenant.id), api.runs(tenant.id)])
        .then(([assessments, runs]) => {
          if (!cancelled) {
            setFacts((current) => ({
              ...current,
              // The morning check is not activity of the admin.
              [tenant.id]: {
                assessment: assessments[0] ?? null,
                lastRun: runs.find((run) => run.action !== MORNING_ACTION) ?? null,
                error: null,
              },
            }));
            setRunsByTenant((current) => ({ ...current, [tenant.id]: runs }));
          }
        })
        .catch((error: unknown) => {
          if (!cancelled) {
            const message = error instanceof Error ? error.message : 'Onbekende fout.';
            setFacts((current) => ({ ...current, [tenant.id]: { assessment: null, lastRun: null, error: message } }));
          }
        });
    }
    return () => {
      cancelled = true;
    };
  }, [tenants]);

  const sorted = useMemo(() => [...tenants].sort((a, b) => a.displayName.localeCompare(b.displayName, 'nl')), [tenants]);
  const withFindings = sorted.filter((t) => (facts[t.id]?.assessment?.summary.counts.Fail ?? 0) > 0).length;

  return (
    <section aria-label="Alle tenants" className="flex min-w-0 flex-1 flex-col overflow-y-auto bg-page">
      <PageHeader
        title="Alle tenants"
        description={`${tenants.length} tenants${withFindings > 0 ? ` · ${withFindings} met bevindingen die niet in orde zijn` : ''}`}
        actions={
          <button type="button" onClick={onManage} className={buttonClass.secondary}>
            <Plus className="size-3.5" aria-hidden="true" />
            Tenant toevoegen
          </button>
        }
      />
      <PageContainer className="space-y-6 py-6">
        <MorningCheck tenants={sorted} runsByTenant={runsByTenant} signIn={signIn} onOpenUser={onOpenUser} onOpenAction={onOpenAction} />
        <ul className="grid gap-4 md:grid-cols-2 2xl:grid-cols-3">
          {sorted.map((tenant) => {
            const fact = facts[tenant.id];
            const assessment = fact?.assessment ?? null;
            const score = assessment?.summary.score ?? null;
            const tone = scoreTone(score);
            const signedIn = tenant.authMode === 'delegated' && isSignedIn(tenant, signIn) && tenant.session;
            return (
              // The card opens the tenant; the bar at the bottom goes straight to one of its screens.
              <li
                key={tenant.id}
                className={cx(
                  'surface group flex flex-col overflow-hidden rounded-2xl transition duration-150 hover:-translate-y-px hover:border-line-strong motion-reduce:hover:translate-y-0',
                  tenant.id === activeId && 'ring-1 ring-accent/40',
                )}
              >
                <button
                  type="button"
                  onClick={() => onOpen(tenant.id)}
                  className="relative flex w-full flex-1 flex-col text-left focus-visible:-outline-offset-2"
                >
                  <div className="relative flex items-start gap-3 px-5 pt-4">
                    <TenantMark color={tenant.accentColor} className="size-9" />
                    <div className="min-w-0 flex-1">
                      <p className="truncate text-card-title font-semibold text-fg">{tenant.displayName}</p>
                      <p className="truncate font-mono text-xs text-muted">{tenant.primaryDomain}</p>
                    </div>
                    {tenant.id === activeId && (
                      <span className="rounded-md bg-accent/15 px-1.5 py-0.5 text-micro font-medium text-accent ring-1 ring-accent/30 ring-inset">
                        Actief
                      </span>
                    )}
                  </div>

                  <dl className="relative mt-4 grid grid-cols-3 gap-px border-y border-line bg-line">
                    <div className="bg-card/95 px-5 py-3">
                      <dt className="text-meta text-subtle">Score</dt>
                      <dd className="mt-1">
                        {fact ? (
                          <ScoreRing score={score} tone={tone} size={44} label="Score" />
                        ) : (
                          <span className="text-xl font-semibold text-fg-3">…</span>
                        )}
                      </dd>
                    </div>
                    <div className="bg-card/95 px-5 py-3">
                      <dt className="text-meta text-subtle">Niet in orde</dt>
                      <dd
                        className={cx(
                          'mt-0.5 text-xl font-semibold tabular-nums',
                          assessment && assessment.summary.counts.Fail > 0 ? 'text-risk-destructive' : 'text-fg-3',
                        )}
                      >
                        {fact ? (assessment?.summary.counts.Fail ?? '–') : '…'}
                      </dd>
                    </div>
                    <div className="bg-card/95 px-5 py-3">
                      <dt className="text-meta text-subtle">Assessment</dt>
                      <dd className="mt-1.5 truncate text-xs text-fg-3">
                        {assessment ? formatDate(assessment.finishedAt) : fact ? 'Nog niet' : '…'}
                      </dd>
                    </div>
                  </dl>

                  <div className="flex flex-1 flex-col gap-2 px-5 py-3 text-xs">
                    <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-fg-3">
                      {servicesFor(tenant).map((service) => (
                        <span key={service} className="flex items-center gap-1.5" data-tip={serviceStatus(tenant, service).label}>
                          <StatusDot status={serviceStatus(tenant, service).status} />
                          {SERVICE_LABEL[service]}
                        </span>
                      ))}
                      <span className="ml-auto text-subtle">
                        {tenant.authMode !== 'delegated'
                          ? 'App-registraties'
                          : signedIn
                            ? `Aangemeld als ${tenant.session?.account}`
                            : 'Niet aangemeld'}
                      </span>
                    </div>
                    <div className="flex items-center gap-2 text-subtle">
                      {fact?.error ? (
                        <span className="text-risk-destructive">{fact.error}</span>
                      ) : fact?.lastRun ? (
                        <>
                          <span className="min-w-0 flex-1 truncate">
                            Laatst: {fact.lastRun.actionName}, {formatDateTime(fact.lastRun.startedAt)}
                          </span>
                          <RunStatusBadge status={fact.lastRun.status} />
                        </>
                      ) : fact ? (
                        <span>Nog geen runs</span>
                      ) : (
                        <Skeleton className="h-2.5 w-40" />
                      )}
                      <ArrowRight
                        className="size-3.5 shrink-0 opacity-0 transition group-focus-within:opacity-100 group-hover:opacity-100"
                        aria-hidden="true"
                      />
                    </div>
                  </div>
                </button>
                <div className="flex items-center gap-1 border-t border-line-subtle px-3 py-1.5">
                  {(
                    [
                      { label: 'Assessments', icon: ClipboardCheck, view: { kind: 'assessments' } },
                      { label: 'Run-historie', icon: History, view: { kind: 'history' } },
                      { label: 'Beheer', icon: Settings2, view: { kind: 'tenants' } },
                    ] as const
                  ).map((quick) => (
                    <button
                      key={quick.label}
                      type="button"
                      onClick={() => onOpenView(tenant.id, quick.view)}
                      aria-label={`${quick.label} van ${tenant.displayName}`}
                      className={cx(buttonClass.ghost, 'h-7 px-2')}
                    >
                      <quick.icon className="size-3.5" aria-hidden="true" />
                      {quick.label}
                    </button>
                  ))}
                </div>
              </li>
            );
          })}
        </ul>
      </PageContainer>
    </section>
  );
}
