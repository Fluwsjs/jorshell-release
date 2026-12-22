import { useEffect, useMemo, useState } from 'react';
import { ClipboardCheck, History, Plus, Settings2 } from 'lucide-react';
import { api } from '../api';
import type { AssessmentSummary, ParameterValue, RunRecord, Tenant, View } from '../types';
import { SERVICE_LABEL, formatDate, formatDateTime, serviceStatus, servicesFor } from '../lib/connection';
import { isSignedIn, type SignInControl } from '../lib/useSignIn';
import { cx } from '../lib/util';
import { StatusDot } from './Badges';
import { Meter, PageContainer, PageHeader, RunStatusBadge, TenantMark, badgeClass, buttonClass, toneClass } from './ui';
import { Skeleton } from './Table';
import { MorningCheck } from './MorningCheck';
import { MORNING_ACTION } from '../lib/morningcheck';

interface Props {
  tenants: Tenant[];
  activeId: string;
  signIn: SignInControl;
  onOpen: (tenantId: string) => void;
  /** Makes the tenant active and opens one of its screens: the quick actions in a row. */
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
      <PageContainer className="space-y-4 py-5">
        <MorningCheck tenants={sorted} runsByTenant={runsByTenant} signIn={signIn} onOpenUser={onOpenUser} onOpenAction={onOpenAction} />
        <div className="surface overflow-x-auto rounded-xl">
          <table className="w-full min-w-[56rem] text-dense">
            <thead>
              <tr className="border-b border-line text-left text-xs text-muted">
                <th scope="col" className="py-2.5 pr-3 pl-4 font-medium">
                  Tenant
                </th>
                <th scope="col" className="px-3 py-2.5 font-medium">
                  Verbinding
                </th>
                <th scope="col" className="px-3 py-2.5 font-medium">
                  Beveiligingsscore
                </th>
                <th scope="col" className="px-3 py-2.5 text-right font-medium">
                  Niet in orde
                </th>
                <th scope="col" className="px-3 py-2.5 font-medium">
                  Laatste activiteit
                </th>
                <th scope="col" className="py-2.5 pr-4 pl-3">
                  <span className="sr-only">Openen</span>
                </th>
              </tr>
            </thead>
            <tbody className="divide-y divide-line-subtle">
              {sorted.map((tenant) => {
                const fact = facts[tenant.id];
                const assessment = fact?.assessment ?? null;
                const score = assessment?.summary.score ?? null;
                const fails = assessment?.summary.counts.Fail ?? 0;
                const signedIn = tenant.authMode === 'delegated' && isSignedIn(tenant, signIn) && tenant.session;
                return (
                  // The whole row opens the tenant for the mouse; its name is the button for the keyboard.
                  <tr
                    key={tenant.id}
                    onClick={() => onOpen(tenant.id)}
                    className="cursor-pointer transition-colors duration-(--duration-fast) hover:bg-raised"
                  >
                    <td className="py-3 pr-3 pl-4">
                      <div className="flex items-center gap-3">
                        <TenantMark tenant={tenant} className="size-8" />
                        <div className="min-w-0">
                          <div className="flex items-center gap-2">
                            <button
                              type="button"
                              onClick={(event) => {
                                event.stopPropagation();
                                onOpen(tenant.id);
                              }}
                              className="truncate rounded-sm font-medium text-fg hover:underline"
                            >
                              {tenant.displayName}
                            </button>
                            {tenant.id === activeId && <span className={cx(badgeClass, toneClass.neutral)}>Actief</span>}
                          </div>
                          <p className="truncate text-xs text-muted">{tenant.primaryDomain}</p>
                        </div>
                      </div>
                    </td>
                    <td className="px-3 py-3 text-xs">
                      <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-fg-3">
                        {servicesFor(tenant).map((service) => (
                          <span
                            key={service}
                            className="flex items-center gap-1.5 whitespace-nowrap"
                            data-tip={serviceStatus(tenant, service).label}
                          >
                            <StatusDot status={serviceStatus(tenant, service).status} />
                            {SERVICE_LABEL[service]}
                          </span>
                        ))}
                      </div>
                      <p className="mt-0.5 max-w-56 truncate text-muted">
                        {tenant.authMode !== 'delegated'
                          ? 'App-registraties'
                          : signedIn
                            ? `Aangemeld als ${tenant.session?.account}`
                            : 'Niet aangemeld'}
                      </p>
                    </td>
                    <td className="px-3 py-3">
                      {!fact ? (
                        <Skeleton className="h-2.5 w-28" />
                      ) : assessment ? (
                        <>
                          <div className="flex items-center gap-2.5">
                            <span className="w-7 font-semibold text-fg tabular-nums">{score ?? '–'}</span>
                            <Meter score={score} className="w-24" />
                          </div>
                          <p className="mt-0.5 text-xs text-muted">{formatDate(assessment.finishedAt)}</p>
                        </>
                      ) : (
                        <span className="text-xs text-muted">{fact.error ? '–' : 'Nog geen assessment'}</span>
                      )}
                    </td>
                    <td
                      className={cx('px-3 py-3 text-right tabular-nums', fails > 0 ? 'font-semibold text-risk-destructive' : 'text-muted')}
                    >
                      {assessment ? fails : '–'}
                    </td>
                    <td className="px-3 py-3 text-xs">
                      {!fact ? (
                        <Skeleton className="h-2.5 w-40" />
                      ) : fact.error ? (
                        <span className="text-risk-destructive">{fact.error}</span>
                      ) : fact.lastRun ? (
                        <>
                          <div className="flex items-center gap-2">
                            <span className="max-w-52 truncate text-fg-2">{fact.lastRun.actionName}</span>
                            <RunStatusBadge status={fact.lastRun.status} />
                          </div>
                          <p className="mt-0.5 text-muted">{formatDateTime(fact.lastRun.startedAt)}</p>
                        </>
                      ) : (
                        <span className="text-muted">Nog geen runs</span>
                      )}
                    </td>
                    <td className="py-3 pr-4 pl-3">
                      <div className="flex justify-end gap-0.5">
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
                            onClick={(event) => {
                              event.stopPropagation();
                              onOpenView(tenant.id, quick.view);
                            }}
                            aria-label={`${quick.label} van ${tenant.displayName}`}
                            data-tip={quick.label}
                            className={buttonClass.icon}
                          >
                            <quick.icon className="size-4" strokeWidth={1.75} aria-hidden="true" />
                          </button>
                        ))}
                      </div>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </PageContainer>
    </section>
  );
}
