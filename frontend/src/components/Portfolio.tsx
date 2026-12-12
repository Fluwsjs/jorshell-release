import { useEffect, useState } from 'react';
import { ArrowRight, LayoutDashboard, Plus } from 'lucide-react';
import { api } from '../api';
import type { AssessmentSummary, RunRecord, Tenant } from '../types';
import { SERVICE_LABEL, formatDate, formatDateTime, serviceStatus, servicesFor } from '../lib/connection';
import { isSignedIn, type SignInControl } from '../lib/useSignIn';
import { cx, safeColor } from '../lib/util';
import { StatusDot } from './Badges';
import { TenantMark, scoreTone } from './Home';
import { PageContainer, PageHeader, RunStatusBadge, buttonClass } from './ui';
import { Skeleton } from './Table';

interface Props {
  tenants: Tenant[];
  activeId: string;
  signIn: SignInControl;
  onOpen: (tenantId: string) => void;
  onManage: () => void;
}

type TenantFacts = { assessment: AssessmentSummary | null; lastRun: RunRecord | null; error: string | null };

/** All customer tenants at a glance: connection, last assessment and last activity. */
export function Portfolio({ tenants, activeId, signIn, onOpen, onManage }: Props) {
  const [facts, setFacts] = useState<Record<string, TenantFacts>>({});

  useEffect(() => {
    let cancelled = false;
    for (const tenant of tenants) {
      Promise.all([api.assessments(tenant.id), api.runs(tenant.id)])
        .then(([assessments, runs]) => {
          if (!cancelled) {
            setFacts((current) => ({
              ...current,
              [tenant.id]: { assessment: assessments[0] ?? null, lastRun: runs[0] ?? null, error: null },
            }));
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

  const sorted = [...tenants].sort((a, b) => a.displayName.localeCompare(b.displayName, 'nl'));
  const withFindings = sorted.filter((t) => (facts[t.id]?.assessment?.summary.counts.Fail ?? 0) > 0).length;

  return (
    <section aria-label="Alle tenants" className="flex min-w-0 flex-1 flex-col overflow-y-auto bg-page">
      <PageHeader
        title="Alle tenants"
        icon={LayoutDashboard}
        description={`${tenants.length} tenants${withFindings > 0 ? ` · ${withFindings} met bevindingen die niet in orde zijn` : ''}`}
        actions={
          <button type="button" onClick={onManage} className={buttonClass.secondary}>
            <Plus className="size-3.5" aria-hidden="true" />
            Tenant toevoegen
          </button>
        }
      />
      <PageContainer className="py-6">
        <ul className="grid gap-4 md:grid-cols-2 2xl:grid-cols-3">
          {sorted.map((tenant) => {
            const fact = facts[tenant.id];
            const assessment = fact?.assessment ?? null;
            const score = assessment?.summary.score ?? null;
            const tone = scoreTone(score);
            const signedIn = tenant.authMode === 'delegated' && isSignedIn(tenant, signIn) && tenant.session;
            return (
              <li key={tenant.id}>
                <button
                  type="button"
                  onClick={() => onOpen(tenant.id)}
                  className={cx(
                    'group flex h-full w-full flex-col rounded-xl border bg-card text-left shadow-(--shadow-card) transition hover:border-line-strong',
                    tenant.id === activeId ? 'border-line-strong' : 'border-line',
                  )}
                >
                  <div className="h-1 w-full rounded-t-xl" style={{ backgroundColor: safeColor(tenant.accentColor) }} aria-hidden="true" />
                  <div className="flex items-start gap-3 px-5 pt-4">
                    <TenantMark color={tenant.accentColor} className="size-9" />
                    <div className="min-w-0 flex-1">
                      <p className="truncate text-[15px] font-semibold text-fg">{tenant.displayName}</p>
                      <p className="truncate font-mono text-xs text-muted">{tenant.primaryDomain}</p>
                    </div>
                    {tenant.id === activeId && (
                      <span className="rounded-md bg-raised-2 px-1.5 py-0.5 text-[10.5px] font-medium text-fg-3">Actief</span>
                    )}
                  </div>

                  <dl className="mt-4 grid grid-cols-3 gap-px border-y border-line bg-line">
                    <div className="bg-card px-5 py-3">
                      <dt className="text-[11px] text-subtle">Score</dt>
                      <dd
                        className={cx(
                          'mt-0.5 text-xl font-semibold tabular-nums',
                          tone === 'good'
                            ? 'text-risk-read'
                            : tone === 'warn'
                              ? 'text-risk-change'
                              : tone === 'bad'
                                ? 'text-risk-destructive'
                                : 'text-fg-3',
                        )}
                      >
                        {fact ? (score ?? '–') : '…'}
                      </dd>
                    </div>
                    <div className="bg-card px-5 py-3">
                      <dt className="text-[11px] text-subtle">Niet in orde</dt>
                      <dd
                        className={cx(
                          'mt-0.5 text-xl font-semibold tabular-nums',
                          assessment && assessment.summary.counts.Fail > 0 ? 'text-risk-destructive' : 'text-fg-3',
                        )}
                      >
                        {fact ? (assessment?.summary.counts.Fail ?? '–') : '…'}
                      </dd>
                    </div>
                    <div className="bg-card px-5 py-3">
                      <dt className="text-[11px] text-subtle">Assessment</dt>
                      <dd className="mt-1.5 truncate text-xs text-fg-3">
                        {assessment ? formatDate(assessment.finishedAt) : fact ? 'Nog niet' : '…'}
                      </dd>
                    </div>
                  </dl>

                  <div className="flex flex-1 flex-col gap-2 px-5 py-3 text-xs">
                    <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-fg-3">
                      {servicesFor(tenant).map((service) => (
                        <span key={service} className="flex items-center gap-1.5" title={serviceStatus(tenant, service).label}>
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
                      <ArrowRight className="size-3.5 shrink-0 opacity-0 transition group-hover:opacity-100" aria-hidden="true" />
                    </div>
                  </div>
                </button>
              </li>
            );
          })}
        </ul>
      </PageContainer>
    </section>
  );
}
