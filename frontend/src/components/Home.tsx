import { useEffect, useState } from 'react';
import {
  Activity,
  BookOpen,
  Building2,
  CircleCheck,
  ClipboardCheck,
  CreditCard,
  Eye,
  FileBadge,
  KeyRound,
  PencilLine,
  Play,
  UserSearch,
  type LucideIcon,
} from 'lucide-react';
import { api } from '../api';
import type { ActionManifest, AssessmentSummary, Dossier, ExpiringItem, Risk, RunRecord, RunStatus, Tenant, View } from '../types';
import { formatDate, formatDateTime } from '../lib/connection';
import { actionIcon } from '../lib/products';
import { cx, personName, safeColor } from '../lib/util';
import { KIND_LABEL, today } from './DossierView';
import { EmptyState } from './EmptyState';
import { ListSkeleton } from './Table';
import { Card, CardLink, Stat, buttonClass } from './ui';

/** Actions a service desk uses most; shown on the start screen after the favorites. */
const COMMON_ACTIONS = ['entra.users.list', 'entra.users.password.reset', 'entra.users.signin.set', 'entra.users.authmethods.list'];

const WEEK_MS = 7 * 24 * 60 * 60 * 1000;

interface Props {
  tenant: Tenant;
  actions: ActionManifest[];
  favorites: string[];
  refreshKey: number;
  onView: (view: View) => void;
  onSelectAction: (action: ActionManifest) => void;
  onOpenRun: (run: RunRecord) => void;
  /** Opens the assessment action; null when it is not installed. */
  onNewAssessment: (() => void) | null;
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

const TONE_BAR = { default: 'bg-raised-2', good: 'bg-risk-read', warn: 'bg-risk-change', bad: 'bg-risk-destructive' };

const shortDate = (iso: string) => new Date(iso).toLocaleDateString('nl-NL', { day: 'numeric', month: 'short' });
const time = (iso: string) => new Date(iso).toLocaleTimeString('nl-NL', { hour: '2-digit', minute: '2-digit' });

/** The start screen of a tenant: key figures, last assessment, recent runs, what expires and quick actions. */
export function Home({ tenant, actions, favorites, refreshKey, onView, onSelectAction, onOpenRun, onNewAssessment }: Props) {
  const runs = useLoad(() => api.runs(tenant.id), [tenant.id, refreshKey]);
  const assessments = useLoad(() => api.assessments(tenant.id), [tenant.id, refreshKey]);
  const hasWorkflows = actions.some((a) => a.id === 'workflow.onboarding' || a.id === 'workflow.offboarding');
  const dossiers = useLoad(() => (hasWorkflows ? api.dossiers(tenant.id) : Promise.resolve([])), [tenant.id, refreshKey, hasWorkflows]);

  const quick = [...favorites, ...COMMON_ACTIONS.filter((id) => !favorites.includes(id))]
    .map((id) => actions.find((a) => a.id === id))
    .filter((a): a is ActionManifest => a !== undefined)
    .slice(0, 4);

  const latest = assessments.kind === 'ready' ? (assessments.value[0] ?? null) : null;
  const weekRuns = runs.kind === 'ready' ? runs.value.filter((run) => Date.now() - Date.parse(run.startedAt) < WEEK_MS) : [];
  const weekFailed = weekRuns.filter((run) => run.status === 'failed').length;
  const weekChanges = weekRuns.filter((run) => run.risk !== 'read' && !run.whatIf && run.status === 'success').length;
  const score = latest?.summary.score ?? null;
  const previous = latest?.comparison?.previousScore ?? null;
  const delta = score !== null && previous !== null ? score - previous : null;
  const loading = runs.kind === 'loading' || assessments.kind === 'loading';
  const open = dossiers.kind === 'ready' ? dossiers.value.filter((d) => d.status !== 'done') : [];
  const week = thisWeek(open);
  const late = week.filter((item) => item.date < today()).length;

  return (
    <section aria-label="Start" className="flex min-w-0 flex-1 flex-col overflow-y-auto bg-page">
      <div className="mx-auto w-full max-w-[1500px] space-y-5 p-6">
        <header className="flex flex-wrap items-end gap-x-4 gap-y-3">
          <div className="mr-auto min-w-0">
            <h1 className="text-title font-semibold tracking-tight text-fg">Start</h1>
            <p className="mt-1 text-[13px] text-muted">
              {assessments.kind === 'loading'
                ? ' '
                : latest
                  ? `Laatste assessment ${formatDate(latest.finishedAt)}, ${time(latest.finishedAt)} · door ${personName(latest.user)}`
                  : 'Nog geen assessment'}
            </p>
          </div>
          <div className="flex gap-2">
            <button type="button" onClick={() => onView({ kind: 'user' })} className={buttonClass.secondary}>
              <UserSearch className="size-3.5" aria-hidden="true" />
              Gebruiker zoeken
            </button>
            {onNewAssessment && (
              <button type="button" onClick={onNewAssessment} className={buttonClass.primary}>
                <Play className="size-3.5" aria-hidden="true" />
                Nieuw assessment
              </button>
            )}
          </div>
        </header>

        <div className="stagger grid grid-cols-[repeat(auto-fit,minmax(200px,1fr))] gap-4">
          <Stat
            label="Beveiligingsscore"
            value={loading ? '…' : (score ?? '–')}
            unit={score !== null ? '/ 100' : undefined}
            onClick={() => onView({ kind: 'assessments' })}
            hint={
              !latest ? (
                'Nog geen assessment'
              ) : delta === null ? (
                'Eerste meting · trend volgt na het volgende assessment'
              ) : delta === 0 ? (
                `Gelijk sinds ${shortDate(latest.comparison!.previousAt)}`
              ) : (
                <span className={delta > 0 ? 'text-risk-read' : 'text-risk-destructive'}>
                  {delta > 0 ? '▲' : '▼'} {Math.abs(delta)} sinds {shortDate(latest.comparison!.previousAt)}
                </span>
              )
            }
          />
          <Stat
            label={
              <>
                <span className="size-2 shrink-0 rounded-full bg-risk-destructive" aria-hidden="true" />
                Niet in orde
              </>
            }
            value={loading ? '…' : latest ? latest.summary.counts.Fail : '–'}
            onClick={() => onView({ kind: 'assessments', status: ['Fail'] })}
            hint={latest ? `+ ${latest.summary.counts.Warning} aandachtspunten · bekijk bevindingen →` : 'Uit het laatste assessment'}
          />
          <Stat
            label="Runs, laatste 7 dagen"
            value={loading ? '…' : weekRuns.length}
            onClick={() => onView({ kind: 'history' })}
            hint={weekFailed > 0 ? <span className="text-risk-destructive">{weekFailed} mislukt</span> : 'Geen mislukte runs'}
          />
          <Stat
            label="Uitgevoerde wijzigingen"
            value={loading ? '…' : weekChanges}
            onClick={() => onView({ kind: 'audit', auditKind: 'Change' })}
            title="Wijzigingen die echt zijn uitgevoerd. Previews tellen niet mee."
            hint="Laatste 7 dagen"
          />
          {hasWorkflows && (
            <Stat
              label="Lopende on/offboardings"
              value={dossiers.kind === 'loading' ? '…' : open.length}
              onClick={() => onView({ kind: 'dossiers' })}
              title="Gepland, of uitgevoerd met taken die nog open staan."
              hint={
                late > 0 ? (
                  <span className="text-risk-change">{late} over datum</span>
                ) : week.length > 0 ? (
                  `${week.length} deze week`
                ) : (
                  'Niets deze week'
                )
              }
            />
          )}
        </div>

        <div className="flex flex-wrap items-start gap-5">
          <Card
            title="Laatste assessment"
            action={<CardLink onClick={() => onView({ kind: 'assessments' })}>Alle assessments</CardLink>}
            className="flex-[999_1_480px]"
          >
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
                  onNewAssessment && (
                    <button type="button" onClick={onNewAssessment} className={buttonClass.primary}>
                      Nieuw assessment
                    </button>
                  )
                }
              >
                Leest MFA, beheerders, Conditional Access, apps, Exchange en Intune, en wijzigt niets.
              </EmptyState>
            ) : (
              <AssessmentBreakdown summary={latest} onCategory={(category) => onView({ kind: 'assessments', status: [], category })} />
            )}
          </Card>

          <div className="flex min-w-0 flex-[1_1_300px] flex-col gap-5">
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
                  {runs.value.slice(0, 5).map((run) => (
                    <RunRow key={run.runId} run={run} onOpen={() => onOpenRun(run)} />
                  ))}
                </ul>
              )}
            </Card>
            {week.length > 0 && (
              <Card
                title="On- en offboarding deze week"
                action={<CardLink onClick={() => onView({ kind: 'dossiers' })}>Alle dossiers</CardLink>}
              >
                <ul className="space-y-2.5">
                  {week.slice(0, 6).map((item) => (
                    <li key={item.key} className="min-w-0 text-[13px] leading-snug">
                      <span className={cx('block text-xs', item.date < today() ? 'font-medium text-risk-change' : 'text-muted')}>
                        {new Date(`${item.date}T00:00:00`).toLocaleDateString('nl-NL', {
                          weekday: 'short',
                          day: 'numeric',
                          month: 'short',
                        })}
                        {item.date < today() && ' · over datum'}
                      </span>
                      <span className="line-clamp-2 text-fg-2">{item.text}</span>
                    </li>
                  ))}
                </ul>
              </Card>
            )}
            <Expiring tenant={tenant} />
          </div>
        </div>

        <Card
          title={favorites.length ? 'Favorieten en veelgebruikt' : 'Veelgebruikte acties'}
          action={<CardLink onClick={() => onView({ kind: 'all' })}>Alle acties</CardLink>}
        >
          <ul className="stagger grid grid-cols-[repeat(auto-fit,minmax(200px,1fr))] gap-3">
            {quick.map((action) => (
              <li key={action.id}>
                <QuickAction action={action} onSelect={() => onSelectAction(action)} />
              </li>
            ))}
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

/** What is due up to a week from now: planned start or leaving days, and open tasks (also those that are late). */
function thisWeek(dossiers: Dossier[]): { key: string; date: string; text: string }[] {
  const end = new Date(Date.now() + 6 * 24 * 60 * 60 * 1000).toLocaleDateString('sv-SE');
  const items = dossiers.flatMap((d) => [
    ...(d.status === 'planned' && d.date && d.date <= end ? [{ key: d.id, date: d.date, text: `${KIND_LABEL[d.kind]} ${d.name}` }] : []),
    ...d.tasks
      .filter((t) => !t.done && t.due !== null && t.due <= end)
      .map((t) => ({ key: `${d.id}:${t.id}`, date: t.due!, text: `${d.name}: ${t.text}` })),
  ]);
  return items.sort((a, b) => a.date.localeCompare(b.date));
}

function Loading() {
  return <ListSkeleton rows={3} label="Laden…" className="py-1" />;
}

function AssessmentBreakdown({ summary, onCategory }: { summary: AssessmentSummary; onCategory: (name: string) => void }) {
  const { Fail, Warning, Pass } = summary.summary.counts;
  const total = Fail + Warning + Pass;
  // Lowest score first; categories without applicable checks last.
  const categories = [...summary.summary.categories].sort((a, b) => (a.score ?? 101) - (b.score ?? 101));
  const counts = `${Fail} niet in orde · ${Warning} aandacht · ${Pass} in orde`;
  return (
    <div>
      {total > 0 && (
        <div className="grow-x flex h-2 gap-0.5 overflow-hidden rounded-full" role="img" aria-label={counts}>
          {Fail > 0 && <span className="bg-risk-destructive" style={{ width: `${(Fail / total) * 100}%` }} />}
          {Warning > 0 && <span className="bg-risk-change" style={{ width: `${(Warning / total) * 100}%` }} />}
          {Pass > 0 && <span className="bg-risk-read" style={{ width: `${(Pass / total) * 100}%` }} />}
        </div>
      )}
      <p className="mt-2 text-xs text-muted" aria-hidden="true">
        <span className="text-risk-destructive">{Fail}</span> niet in orde · <span className="text-risk-change">{Warning}</span> aandacht ·{' '}
        <span className="text-risk-read">{Pass}</span> in orde
      </p>
      <ul className="-mx-2 mt-4">
        {categories.map((category) =>
          category.score === null ? (
            <li key={category.key} className="grid grid-cols-[minmax(0,11rem)_1fr_2.5rem] items-center gap-4 px-2 py-1.5 text-xs">
              <span className="truncate text-subtle">{category.name}</span>
              <span className="text-subtle">Niet van toepassing</span>
              <span className="text-right text-subtle">—</span>
            </li>
          ) : (
            <li key={category.key}>
              <button
                type="button"
                onClick={() => onCategory(category.name)}
                title={`Bevindingen van ${category.name}`}
                className="grid w-full grid-cols-[minmax(0,11rem)_1fr_2.5rem] items-center gap-4 rounded-md px-2 py-1.5 text-left text-xs transition hover:bg-raised"
              >
                <span className="truncate text-fg-2">{category.name}</span>
                <span className="h-1.5 overflow-hidden rounded-full bg-raised-2">
                  <span
                    className={cx('grow-x block h-full rounded-full', TONE_BAR[scoreTone(category.score)])}
                    style={{ width: `${category.score}%` }}
                  />
                </span>
                <span className="text-right font-medium text-fg-2 tabular-nums">{category.score}</span>
              </button>
            </li>
          ),
        )}
      </ul>
    </div>
  );
}

const RUN_KIND: Record<'read' | 'preview' | 'change', { label: string; icon: LucideIcon; className: string }> = {
  read: { label: 'Lezen', icon: BookOpen, className: 'bg-info/12 text-info' },
  preview: { label: 'Preview', icon: Eye, className: 'bg-preview/12 text-preview' },
  change: { label: 'Wijziging', icon: PencilLine, className: 'bg-risk-change/12 text-risk-change' },
};

const RUN_STATUS_TEXT: Record<RunStatus, { label: string; className: string }> = {
  running: { label: 'Bezig', className: 'text-risk-change' },
  success: { label: 'Gereed', className: 'text-risk-read' },
  failed: { label: 'Mislukt', className: 'text-risk-destructive' },
  cancelled: { label: 'Gestopt', className: 'text-muted' },
  interrupted: { label: 'Onderbroken', className: 'text-risk-change' },
};

function RunRow({ run, onOpen }: { run: RunRecord; onOpen: () => void }) {
  const kind = RUN_KIND[run.risk === 'read' ? 'read' : run.whatIf ? 'preview' : 'change'];
  const status = RUN_STATUS_TEXT[run.status];
  return (
    <li>
      <button
        type="button"
        onClick={onOpen}
        className="flex w-full items-center gap-3 rounded-md px-2 py-2 text-left transition hover:bg-raised"
      >
        <span className={cx('grid size-7 shrink-0 place-items-center rounded-md', kind.className)}>
          <kind.icon className="size-3.5" aria-hidden="true" />
        </span>
        <span className="min-w-0 flex-1">
          <span className="block truncate text-[13px] text-fg-2">{run.actionName}</span>
          <span className="block truncate text-[11px] text-subtle">
            {formatDateTime(run.startedAt)} · {personName(run.user)} · {kind.label}
          </span>
        </span>
        <span className={cx('shrink-0 text-xs font-medium', status.className)}>{status.label}</span>
      </button>
    </li>
  );
}

const EXPIRING_ICON: Record<ExpiringItem['kind'], LucideIcon> = { secret: KeyRound, certificate: FileBadge, subscription: CreditCard };

/** App secrets, certificates and subscriptions that run out within 30 days; only with a sign-in. */
function Expiring({ tenant }: { tenant: Tenant }) {
  const canRead = tenant.authMode !== 'delegated' || (tenant.session?.state === 'signed-in' && tenant.session.services.includes('graph'));
  const list = useLoad(() => (canRead ? api.expiring(tenant.id) : Promise.resolve(null)), [tenant.id, canRead]);
  return (
    <Card title="Binnenkort verlopen">
      {!canRead ? (
        <p className="text-xs text-muted">Meld je aan bij de tenant om dit te zien.</p>
      ) : list.kind === 'loading' ? (
        <Loading />
      ) : list.kind === 'error' ? (
        <p className="text-xs text-risk-destructive">{list.message}</p>
      ) : list.value === null ? null : (
        <>
          {list.value.items.length === 0 ? (
            <p className="flex items-center gap-2 text-[13px] text-fg-3">
              <CircleCheck className="size-4 shrink-0 text-risk-read" aria-hidden="true" />
              Niets verloopt binnen {list.value.days} dagen
            </p>
          ) : (
            <ul className="-mx-2">
              {list.value.items.map((item) => {
                const Icon = EXPIRING_ICON[item.kind];
                return (
                  <li key={`${item.kind}:${item.name}:${item.detail}:${item.expiresAt}`} className="flex items-center gap-3 px-2 py-2">
                    <Icon className="size-4 shrink-0 text-subtle" aria-hidden="true" />
                    <span className="min-w-0 flex-1">
                      <span className="block truncate text-[13px] text-fg-2">{item.name}</span>
                      <span className="block truncate text-[11px] text-subtle">{item.detail}</span>
                    </span>
                    <span
                      className={cx('shrink-0 text-right text-xs', item.daysLeft <= 7 ? 'text-risk-destructive' : 'text-risk-change')}
                      title={formatDate(item.expiresAt)}
                    >
                      {item.daysLeft === 0 ? 'Vandaag' : item.daysLeft === 1 ? 'Morgen' : `Over ${item.daysLeft} dagen`}
                    </span>
                  </li>
                );
              })}
            </ul>
          )}
          {list.value.problems.map((problem) => (
            <p key={problem} className="mt-2 text-[11px] text-subtle">
              {problem}
            </p>
          ))}
        </>
      )}
    </Card>
  );
}

const RISK_TONE: Record<Risk, { label: string; tile: string; dot: string }> = {
  read: { label: 'Lezen', tile: 'bg-info/12 text-info', dot: 'bg-info' },
  change: { label: 'Wijzigen', tile: 'bg-risk-change/12 text-risk-change', dot: 'bg-risk-change' },
  destructive: { label: 'Destructief', tile: 'bg-risk-destructive/12 text-risk-destructive', dot: 'bg-risk-destructive' },
};

function QuickAction({ action, onSelect }: { action: ActionManifest; onSelect: () => void }) {
  const Icon = actionIcon(action);
  const tone = RISK_TONE[action.risk];
  return (
    <button
      type="button"
      onClick={onSelect}
      className="group lift flex h-full w-full items-start gap-3 rounded-lg border border-line bg-canvas p-3 text-left hover:border-line-strong hover:bg-raised"
    >
      <span className={cx('grid size-9 shrink-0 place-items-center rounded-lg transition-transform motion-safe:group-hover:scale-105', tone.tile)}>
        <Icon className="size-4.5" aria-hidden="true" />
      </span>
      <span className="min-w-0 flex-1">
        <span className="block text-[13px] leading-snug font-medium text-fg">{action.name}</span>
        <span className="mt-1 flex items-center gap-1.5 text-[11px] text-muted">
          <span className={cx('size-1.5 rounded-full', tone.dot)} aria-hidden="true" />
          {tone.label}
        </span>
      </span>
    </button>
  );
}
