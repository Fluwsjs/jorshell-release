import { useEffect, useState } from 'react';
import {
  ArrowDownRight,
  ArrowUpRight,
  BookOpen,
  ChevronRight,
  CircleCheck,
  CircleX,
  ClipboardCheck,
  CreditCard,
  Eye,
  FileBadge,
  KeyRound,
  PencilLine,
  Play,
  Trash2,
  TriangleAlert,
  UserSearch,
  X,
  type LucideIcon,
} from 'lucide-react';
import { api } from '../api';
import type {
  ActionManifest,
  Assessment,
  AssessmentSummary,
  Dossier,
  ExpiringItem,
  FindingStatus,
  ParameterValue,
  RunRecord,
  Tenant,
  View,
} from '../types';
import { formatDate } from '../lib/connection';
import { actionIcon } from '../lib/products';
import type { SignInControl } from '../lib/useSignIn';
import { cx, greeting, personName } from '../lib/util';
import { RiskBadge } from './Badges';
import { SEVERITIES, SeverityBadge } from './AssessmentView';
import { KIND_LABEL, today } from './DossierView';
import { EmptyState } from './EmptyState';
import { ListSkeleton, clickRow, moveRowFocus, tableClass } from './Table';
import { openCounts } from '../lib/assessment';
import { MorningCheck } from './MorningCheck';
import { Card, CardLink, Meter, PageContainer, PageHeader, RunStatusBadge, ScoreFigure, buttonClass, scoreTone } from './ui';

/** Actions a service desk uses most; shown on the start screen after the favorites. */
const COMMON_ACTIONS = ['entra.users.list', 'entra.users.password.reset', 'entra.users.signin.set', 'entra.users.authmethods.list'];

const WEEK_MS = 7 * 24 * 60 * 60 * 1000;

interface Props {
  tenant: Tenant;
  /** All tenants: with only one, the morning check shows here instead of in Alle tenants. */
  tenants: Tenant[];
  onOpenUser: (tenantId: string, upn: string) => void;
  onOpenAction: (tenantId: string, actionId: string, values: Record<string, ParameterValue>) => void;
  /** The person working (DOMAIN\\user), for the welcome. */
  user: string;
  signIn: SignInControl;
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

const TONE_BAR = { default: 'bg-subtle', good: 'bg-risk-read', warn: 'bg-risk-change-fill', bad: 'bg-risk-destructive' };

/** What the findings on Start are narrowed to: one status, one category, or both. */
type FocusStatus = 'Fail' | 'Warning' | 'Pass';
type FindingFocus = { status?: FocusStatus; category?: string };

const reduceMotion = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches;

const time = (iso: string) => new Date(iso).toLocaleTimeString('nl-NL', { hour: '2-digit', minute: '2-digit' });

/** The start screen of a tenant: how it stands, what to fix first, and what happened or is about to. */
export function Home({
  tenant,
  tenants,
  user,
  signIn,
  actions,
  favorites,
  refreshKey,
  onView,
  onSelectAction,
  onOpenRun,
  onNewAssessment,
  onOpenUser,
  onOpenAction,
}: Props) {
  const runs = useLoad(() => api.runs(tenant.id), [tenant.id, refreshKey]);
  const assessments = useLoad(() => api.assessments(tenant.id), [tenant.id, refreshKey]);
  const hasWorkflows = actions.some((a) => a.id === 'workflow.onboarding' || a.id === 'workflow.offboarding');
  const onboarding = actions.find((a) => a.id === 'workflow.onboarding');
  const dossiers = useLoad(() => (hasWorkflows ? api.dossiers(tenant.id) : Promise.resolve([])), [tenant.id, refreshKey, hasWorkflows]);

  const quick = [...favorites, ...COMMON_ACTIONS.filter((id) => !favorites.includes(id))]
    .map((id) => actions.find((a) => a.id === id))
    .filter((a): a is ActionManifest => a !== undefined)
    .slice(0, 4);

  const latest = assessments.kind === 'ready' ? (assessments.value[0] ?? null) : null;
  // A status or a category of the security overview narrows the findings below it. Kept per tenant
  // and assessment: another one starts unfiltered.
  const [focusState, setFocusState] = useState<FindingFocus & { key: string }>({ key: '' });
  const focusKey = `${tenant.id}|${latest?.id ?? ''}`;
  const focus: FindingFocus = focusState.key === focusKey ? focusState : {};
  const narrow = (next: FindingFocus) => {
    setFocusState({ ...next, key: focusKey });
    document.getElementById('top-findings')?.scrollIntoView({ behavior: reduceMotion() ? 'auto' : 'smooth', block: 'nearest' });
  };
  // Oldest first, for the trend lines.
  const history = assessments.kind === 'ready' ? [...assessments.value].reverse() : [];
  // The findings of the latest assessment, read from disk (no Graph).
  const report = useLoad(() => (latest ? api.assessment(tenant.id, latest.id) : Promise.resolve(null)), [tenant.id, latest?.id]);
  const weekRuns = runs.kind === 'ready' ? runs.value.filter((run) => Date.now() - Date.parse(run.startedAt) < WEEK_MS) : [];
  const weekFailed = weekRuns.filter((run) => run.status === 'failed').length;
  const changes = weekRuns.filter((run) => run.risk !== 'read' && !run.whatIf && run.status === 'success');
  const loading = runs.kind === 'loading' || assessments.kind === 'loading';
  const open = dossiers.kind === 'ready' ? dossiers.value.filter((d) => d.status !== 'done') : [];
  const week = thisWeek(open);

  const narrowed = {
    onStatus: (status: FocusStatus) => narrow({ ...focus, status: focus.status === status ? undefined : status }),
    onCategory: (category: string) => narrow({ ...focus, category: focus.category === category ? undefined : category }),
  };

  return (
    <section aria-label="Start" className="flex min-w-0 flex-1 flex-col">
      <PageHeader
        title="Start"
        description={
          <>
            {greeting()}, {personName(user)} · <span>{tenant.primaryDomain}</span>
          </>
        }
        actions={
          <>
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
          </>
        }
      />
      <div className="@container min-h-0 flex-1 overflow-y-auto">
        <PageContainer className="space-y-4 py-5">
          {assessments.kind === 'loading' ? (
            <Card title="Beveiligingsstatus">
              <Loading />
            </Card>
          ) : assessments.kind === 'error' ? (
            <Card title="Beveiligingsstatus">
              <p className="text-xs text-risk-destructive">{assessments.message}</p>
            </Card>
          ) : latest === null ? (
            <Card title="Beveiligingsstatus">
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
            </Card>
          ) : (
            <SecurityPosture
              summary={latest}
              history={history.flatMap((a) => (a.summary.score === null ? [] : [{ score: a.summary.score, finishedAt: a.finishedAt }]))}
              focus={focus}
              onAll={() => onView({ kind: 'assessments' })}
              onStatus={narrowed.onStatus}
            />
          )}

          {/* With one tenant the morning check lives here; with more, in Alle tenants. */}
          {tenants.length === 1 && <MorningCheck tenants={tenants} signIn={signIn} onOpenUser={onOpenUser} onOpenAction={onOpenAction} />}

          {/* The work on the left; what narrows it, and what is coming up, on the right. */}
          <div className="grid items-start gap-4 @4xl:grid-cols-[minmax(0,1fr)_21rem]">
            <div className="flex min-w-0 flex-col gap-4">
              {latest && (
                <TopFindings
                  report={report}
                  focus={focus}
                  onClear={() => narrow({})}
                  onFinding={(finding) => onView({ kind: 'assessments', finding })}
                  onAll={() =>
                    onView({ kind: 'assessments', status: focus.status ? [focus.status] : ['Fail', 'Warning'], category: focus.category })
                  }
                />
              )}
              <Card
                title="Recente runs"
                description={
                  !loading && (
                    <>
                      Laatste 7 dagen: {weekRuns.length} {weekRuns.length === 1 ? 'run' : 'runs'}
                      {weekFailed > 0 && <span className="text-risk-destructive">, {weekFailed} mislukt</span>} en{' '}
                      <button
                        type="button"
                        onClick={() => onView({ kind: 'audit', auditKind: 'Change' })}
                        data-tip="Wijzigingen die echt zijn uitgevoerd, zonder previews. Opent het auditlog."
                        className="rounded-sm underline decoration-line-strong underline-offset-3 transition-colors hover:text-fg"
                      >
                        {changes.length} uitgevoerde {changes.length === 1 ? 'wijziging' : 'wijzigingen'}
                      </button>
                    </>
                  )
                }
                action={<CardLink onClick={() => onView({ kind: 'history' })}>Run-historie</CardLink>}
              >
                {runs.kind === 'loading' ? (
                  <Loading />
                ) : runs.kind === 'error' ? (
                  <p className="text-xs text-risk-destructive">{runs.message}</p>
                ) : runs.value.length === 0 ? (
                  <EmptyState
                    compact
                    icon={ClipboardCheck}
                    title="Nog geen runs. Voer een actie uit; hier zie je wat er recent gebeurde."
                    action={<CardLink onClick={() => onView({ kind: 'all' })}>Naar Alle acties</CardLink>}
                  />
                ) : (
                  <ActivityFeed runs={runs.value.slice(0, 6)} onOpen={onOpenRun} />
                )}
              </Card>
            </div>

            <div className="flex min-w-0 flex-col gap-4">
              {latest && <Categories summary={latest} focus={focus} onCategory={narrowed.onCategory} />}
              <Card
                title={favorites.length ? 'Favorieten en veelgebruikt' : 'Veelgebruikte acties'}
                action={<CardLink onClick={() => onView({ kind: 'all' })}>Alle acties</CardLink>}
              >
                {quick.length === 0 ? (
                  <p className="text-xs text-muted">Nog geen favorieten. Markeer een actie met de ster om hem hier te zien.</p>
                ) : (
                  <ul className="-mx-2">
                    {quick.map((action) => (
                      <li key={action.id}>
                        <QuickAction action={action} onSelect={() => onSelectAction(action)} />
                      </li>
                    ))}
                  </ul>
                )}
              </Card>
              {hasWorkflows && (
                <Card
                  title="On- en offboarding deze week"
                  description={dossiers.kind === 'ready' ? `${open.length} open, ${week.length} deze week` : undefined}
                  action={<CardLink onClick={() => onView({ kind: 'dossiers' })}>Alle</CardLink>}
                >
                  {dossiers.kind === 'loading' ? (
                    <Loading />
                  ) : dossiers.kind === 'error' ? (
                    <p className="text-xs text-risk-destructive">{dossiers.message}</p>
                  ) : week.length === 0 ? (
                    <EmptyState
                      compact
                      icon={ClipboardCheck}
                      title="Niets gepland"
                      action={onboarding && <CardLink onClick={() => onSelectAction(onboarding)}>Onboarding starten</CardLink>}
                    />
                  ) : (
                    <ul className="-mx-2">
                      {week.slice(0, 6).map((item) => (
                        <DossierRow key={item.dossier.id} item={item} onOpen={() => onView({ kind: 'dossiers' })} />
                      ))}
                    </ul>
                  )}
                </Card>
              )}
              <Expiring tenant={tenant} />
            </div>
          </div>
        </PageContainer>
      </div>
    </section>
  );
}

type WeekItem = { dossier: Dossier; date: string; openTasks: number };

/**
 * Open dossiers with something due up to a week from now (also when it is late): the planned
 * start or leaving day, or an open task. One row per dossier, at its earliest date.
 */
function thisWeek(dossiers: Dossier[]): WeekItem[] {
  const end = new Date(Date.now() + 6 * 24 * 60 * 60 * 1000).toLocaleDateString('sv-SE');
  return dossiers
    .flatMap((dossier) => {
      const open = dossier.tasks.filter((t) => !t.done);
      const dates = [
        ...(dossier.status === 'planned' && dossier.date ? [dossier.date] : []),
        ...open.flatMap((t) => (t.due !== null ? [t.due] : [])),
      ]
        .filter((date) => date <= end)
        .sort();
      return dates.length > 0 ? [{ dossier, date: dates[0], openTasks: open.length }] : [];
    })
    .sort((a, b) => a.date.localeCompare(b.date));
}

function DossierRow({ item, onOpen }: { item: WeekItem; onOpen: () => void }) {
  const { dossier, date, openTasks } = item;
  const late = date < today();
  return (
    <li>
      <button
        type="button"
        onClick={onOpen}
        data-tip={dossier.name}
        className="flex w-full items-start gap-3 rounded-md px-2 py-2 text-left transition hover:bg-raised"
      >
        <span className={cx('mt-px w-16 shrink-0 text-xs tabular-nums', late ? 'font-medium text-risk-change' : 'text-muted')}>
          {new Date(`${date}T00:00:00`).toLocaleDateString('nl-NL', { weekday: 'short', day: 'numeric', month: 'short' })}
        </span>
        <span className="min-w-0 flex-1">
          <span className="block truncate text-body text-fg-2">{dossier.name}</span>
          <span className="mt-1 flex items-center gap-1.5 text-meta">
            <span className="text-muted">{KIND_LABEL[dossier.kind]}</span>
            {late && <span className="font-medium text-risk-change">over datum</span>}
          </span>
        </span>
        <span className="mt-px shrink-0 text-xs text-muted">
          {dossier.status === 'planned' ? 'Gepland' : `${openTasks} ${openTasks === 1 ? 'taak' : 'taken'} open`}
        </span>
      </button>
    </li>
  );
}

function Loading() {
  return <ListSkeleton rows={3} label="Laden…" className="py-1" />;
}

/**
 * The state of the tenant at a glance, in one band: the score with what changed since the previous
 * assessment, how the findings divide (each part narrows the findings below), and the trend.
 */
function SecurityPosture({
  summary,
  history,
  focus,
  onAll,
  onStatus,
}: {
  summary: AssessmentSummary;
  /** The scores of all assessments, oldest first. */
  history: { score: number; finishedAt: string }[];
  /** The status the findings below are narrowed to; that part shows as pressed. */
  focus: FindingFocus;
  onAll: () => void;
  onStatus: (status: FocusStatus) => void;
}) {
  const { score, counts } = summary.summary;
  const total = counts.Fail + counts.Warning + counts.Pass;
  // Accepted risks count apart, not as not in order or attention.
  const open = openCounts(summary.summary);
  const tone = scoreTone(score);
  const comparison = summary.comparison;
  const delta = score !== null && comparison?.previousScore != null ? score - comparison.previousScore : null;
  const parts = [
    { status: 'Fail', label: 'Niet in orde', count: open.fail, bar: 'bg-risk-destructive', text: 'text-risk-destructive', icon: CircleX },
    {
      status: 'Warning',
      label: 'Aandachtspunt',
      count: open.warning,
      bar: 'bg-risk-change-fill',
      text: 'text-risk-change',
      icon: TriangleAlert,
    },
    { status: 'Pass', label: 'In orde', count: counts.Pass, bar: 'bg-risk-read', text: 'text-risk-read', icon: CircleCheck },
  ] as const;
  const verdict = { good: 'Op orde', warn: 'Vraagt aandacht', bad: 'Kwetsbaar', default: 'Geen score' }[tone];

  return (
    <section className="surface @container min-w-0 rounded-xl" aria-labelledby="posture-title">
      <div className="flex items-center justify-between gap-3 border-b border-line-subtle px-4 py-2.5">
        <div className="flex min-w-0 flex-wrap items-baseline gap-x-2.5">
          <h2 id="posture-title" className="text-card-title font-semibold text-fg">
            Beveiligingsstatus
          </h2>
          <p className="text-xs text-muted">
            Gemeten {formatDate(summary.finishedAt)}, {time(summary.finishedAt)} door {personName(summary.user)}
            {summary.partial && ' · gedeeltelijk'}
          </p>
        </div>
        <CardLink onClick={onAll}>Alle assessments</CardLink>
      </div>

      <div
        className={cx(
          'grid divide-y divide-line-subtle @3xl:divide-x @3xl:divide-y-0',
          history.length >= 2 ? '@3xl:grid-cols-[15rem_minmax(0,1.25fr)_minmax(0,1fr)]' : '@3xl:grid-cols-[15rem_minmax(0,1fr)]',
        )}
      >
        <div className="px-4 py-4">
          <ScoreFigure score={score} label="Beveiligingsscore" />
          <p className="mt-3 text-dense font-medium text-fg">{verdict}</p>
          {delta === null ? (
            <p className="mt-0.5 text-xs text-muted">
              {history.length < 2 ? 'Eerste meting. Een volgende toont wat er veranderde.' : 'Niet te vergelijken met de vorige meting.'}
            </p>
          ) : (
            <p className="mt-0.5 flex flex-wrap items-center gap-x-1.5 text-xs text-muted">
              <span
                className={cx(
                  'inline-flex items-center gap-0.5 font-medium',
                  delta > 0 ? 'text-risk-read' : delta < 0 ? 'text-risk-destructive' : 'text-fg-3',
                )}
              >
                {delta > 0 && <ArrowUpRight className="size-3.5" aria-hidden="true" />}
                {delta < 0 && <ArrowDownRight className="size-3.5" aria-hidden="true" />}
                {delta === 0 ? 'Gelijk' : `${delta > 0 ? '+' : ''}${delta} punten`}
              </span>
              sinds vorige · {comparison?.new ?? 0} nieuw · {comparison?.resolved ?? 0} opgelost
            </p>
          )}
        </div>

        <div className="min-w-0 px-4 py-4">
          <div className="mb-2.5 flex items-baseline justify-between text-xs">
            <span className="text-muted">Bevindingen</span>
            <span className="text-muted tabular-nums">
              {total} controles{open.accepted > 0 && ` · ${open.accepted} geaccepteerd`}
            </span>
          </div>
          <div
            className="grow-x flex h-2 gap-0.5 overflow-hidden rounded-sm"
            role="img"
            aria-label={
              parts.map((part) => `${part.count} ${part.label.toLowerCase()}`).join(', ') +
              (open.accepted > 0 ? `, ${open.accepted} geaccepteerd` : '')
            }
          >
            {parts.map(
              (part) =>
                part.count > 0 && (
                  <span
                    key={part.status}
                    data-tip={`${part.label}: ${part.count} (${Math.round((part.count / total) * 100)}%)`}
                    className={cx(
                      part.bar,
                      'transition-opacity duration-(--duration-base)',
                      focus.status && focus.status !== part.status && 'opacity-30',
                    )}
                    style={{ width: `${(part.count / total) * 100}%` }}
                  />
                ),
            )}
            {open.accepted > 0 && (
              <span
                data-tip={`Geaccepteerd: ${open.accepted}`}
                className="bg-line-strong"
                style={{ width: `${(open.accepted / total) * 100}%` }}
              />
            )}
          </div>
          <div className="mt-3 -ml-2.5 grid grid-cols-3 gap-1">
            {parts.map((part) => (
              // oxlint-disable-next-line jsx-a11y/control-has-associated-label -- de tekst staat in de knop, als aantal en label
              <button
                key={part.status}
                type="button"
                onClick={() => onStatus(part.status)}
                aria-pressed={focus.status === part.status}
                data-tip={focus.status === part.status ? 'Filter weghalen' : `Alleen ${part.label.toLowerCase()} tonen`}
                className={cx(
                  'min-w-0 rounded-md px-2.5 py-1.5 text-left transition-colors duration-(--duration-fast)',
                  focus.status === part.status ? 'bg-raised-2' : 'hover:bg-raised',
                )}
              >
                <span className="block text-xl leading-tight font-semibold tracking-[-0.02em] text-fg tabular-nums">{part.count}</span>
                <span className="mt-0.5 flex items-center gap-1.5 text-xs text-fg-3">
                  <part.icon className={cx('size-3.5 shrink-0', part.text)} aria-hidden="true" />
                  <span className="truncate">{part.label}</span>
                </span>
              </button>
            ))}
          </div>
        </div>

        {history.length >= 2 && (
          <div className="min-w-0 px-4 py-4">
            <ScoreTrend points={history} />
          </div>
        )}
      </div>
    </section>
  );
}

/** The score per category, weakest first; a click narrows the findings beside it. */
function Categories({
  summary,
  focus,
  onCategory,
}: {
  summary: AssessmentSummary;
  focus: FindingFocus;
  onCategory: (name: string) => void;
}) {
  // Lowest score first; categories without applicable checks last.
  const categories = [...summary.summary.categories].sort((a, b) => (a.score ?? 101) - (b.score ?? 101));
  return (
    <Card title="Per categorie" description="Zwakste eerst; klik om de bevindingen te filteren">
      <ul className="-mx-2">
        {categories.map((category) =>
          category.score === null ? (
            <li
              key={category.key}
              className="flex h-8 items-center gap-3 px-2 text-dense text-subtle"
              data-tip="Geen controles van toepassing"
            >
              <span className="flex-1 truncate">{category.name}</span>
              n.v.t.
            </li>
          ) : (
            <li key={category.key}>
              {/* oxlint-disable-next-line jsx-a11y/control-has-associated-label -- de tekst staat in de knop, als naam en score */}
              <button
                type="button"
                onClick={() => onCategory(category.name)}
                aria-pressed={focus.category === category.name}
                data-tip={
                  focus.category === category.name
                    ? 'Filter weghalen'
                    : `${category.counts.Fail} niet in orde, ${category.counts.Warning} aandacht`
                }
                className={cx(
                  'flex h-8 w-full items-center gap-3 rounded-md px-2 text-left text-dense transition-colors duration-(--duration-fast)',
                  focus.category === category.name ? 'bg-raised-2 text-fg' : 'text-fg-2 hover:bg-raised',
                )}
              >
                <span className="flex-1 truncate">{category.name}</span>
                <Meter score={category.score} className="w-24" />
                <span className="w-6 text-right font-medium text-fg tabular-nums">{category.score}</span>
              </button>
            </li>
          ),
        )}
      </ul>
    </Card>
  );
}

const FINDING_STATUS: Record<FocusStatus, { label: string; icon: LucideIcon; className: string }> = {
  Fail: { label: 'Niet in orde', icon: CircleX, className: 'text-risk-destructive' },
  Warning: { label: 'Aandachtspunt', icon: TriangleAlert, className: 'text-risk-change' },
  Pass: { label: 'In orde', icon: CircleCheck, className: 'text-risk-read' },
};

/**
 * The eight findings that weigh most: severity first, then how many objects they hit. Open findings
 * by default; narrowed by focus when a status or category above is chosen. A click anywhere on a
 * row opens the finding; arrow keys move between the rows.
 */
function TopFindings({
  report,
  focus,
  onClear,
  onFinding,
  onAll,
}: {
  report: Load<Assessment | null>;
  focus: FindingFocus;
  onClear: () => void;
  onFinding: (id: string) => void;
  onAll: () => void;
}) {
  if (report.kind === 'ready' && report.value === null) return null;
  const statuses: FindingStatus[] = focus.status ? [focus.status] : ['Fail', 'Warning'];
  const top =
    report.kind === 'ready' && report.value
      ? report.value.findings
          .filter(
            (f) =>
              statuses.includes(f.status) &&
              // Open findings of severity Info are no work; checks that are in order show all.
              (f.status === 'Pass' || f.severity !== 'Info') &&
              (!focus.category || f.category === focus.category),
          )
          .sort(
            (a, b) =>
              SEVERITIES[a.severity].rank - SEVERITIES[b.severity].rank || b.affectedCount - a.affectedCount || a.id.localeCompare(b.id),
          )
          .slice(0, 8)
      : [];
  const filtered = focus.status !== undefined || focus.category !== undefined;
  const filterLabel = [focus.status && FINDING_STATUS[focus.status].label, focus.category].filter(Boolean).join(' · ');
  return (
    <div id="top-findings" className="scroll-mt-4">
      <Card
        title="Belangrijkste bevindingen"
        description={filtered ? 'Gefilterd vanuit de beveiligingsstatus' : 'Open bevindingen, zwaarste eerst'}
        action={<CardLink onClick={onAll}>{filtered ? 'Alle met dit filter' : 'Alle bevindingen'}</CardLink>}
        bodyClassName="px-0! pb-2"
      >
        {filtered && (
          <div className="mb-2 flex items-center gap-2 px-4">
            <span className="inline-flex items-center gap-1.5 rounded-md bg-raised-2 py-0.5 pr-1 pl-2 text-xs font-medium text-fg">
              {filterLabel}
              <button
                type="button"
                onClick={onClear}
                aria-label={`Filter ${filterLabel} weghalen`}
                data-tip="Filter weghalen"
                className="grid size-4.5 place-items-center rounded-sm transition hover:bg-line-strong"
              >
                <X className="size-3" aria-hidden="true" />
              </button>
            </span>
          </div>
        )}
        {report.kind === 'loading' ? (
          <div className="px-4">
            <Loading />
          </div>
        ) : report.kind === 'error' ? (
          <p className="px-4 text-xs text-risk-destructive">{report.message}</p>
        ) : top.length === 0 ? (
          <p className="flex items-center gap-2 px-4 py-2 text-dense text-fg-3">
            <CircleCheck className="size-4 shrink-0 text-risk-read" aria-hidden="true" />
            {filtered ? 'Geen bevindingen met dit filter.' : 'Geen openstaande bevindingen'}
          </p>
        ) : (
          // oxlint-disable-next-line jsx-a11y/no-noninteractive-element-interactions -- pijltjes verplaatsen de focus tussen de knoppen in de rijen
          <table className="w-full table-fixed text-dense" onKeyDown={moveRowFocus}>
            <thead>
              <tr className="border-b border-line text-left text-xs text-muted">
                <th className="w-28 py-2 pr-3 pl-4 font-medium">Prioriteit</th>
                <th className="px-3 py-2 font-medium">Bevinding</th>
                <th className="hidden w-32 px-3 py-2 font-medium @2xl:table-cell">Status</th>
                <th className="hidden w-24 px-3 py-2 text-right font-medium @xl:table-cell">Objecten</th>
                <th className="w-10 py-2 pr-4">
                  <span className="sr-only">Openen</span>
                </th>
              </tr>
            </thead>
            {/* oxlint-disable-next-line jsx-a11y/no-noninteractive-element-interactions, jsx-a11y/click-events-have-key-events -- een klik op de rij doet wat de knop in de rij doet; met het toetsenbord is dat de knop zelf */}
            <tbody onClick={clickRow}>
              {top.map((finding) => {
                // The filter above keeps only these three.
                const status = FINDING_STATUS[finding.status as FocusStatus];
                return (
                  <tr key={finding.id} className={cx('group border-t border-line-subtle', tableClass.row, tableClass.rowClickable)}>
                    <td className="py-2.5 pr-3 pl-4">
                      <SeverityBadge severity={finding.severity} />
                    </td>
                    <td className="px-3 py-2.5">
                      <button
                        type="button"
                        data-row-focus
                        onClick={() => onFinding(finding.id)}
                        data-tip={finding.title}
                        className={cx(tableClass.rowButton, 'block max-w-full truncate font-medium text-fg-2 group-hover:text-fg')}
                      >
                        {finding.title}
                      </button>
                      <span className="block truncate text-meta text-subtle">{finding.category}</span>
                    </td>
                    <td className="hidden px-3 py-2.5 @2xl:table-cell">
                      <span className={cx('inline-flex items-center gap-1.5 text-xs whitespace-nowrap', status.className)}>
                        <status.icon className="size-3.5" aria-hidden="true" />
                        {status.label}
                      </span>
                    </td>
                    <td className="hidden px-3 py-2.5 text-right text-muted tabular-nums @xl:table-cell">
                      {finding.affectedCount > 0 ? finding.affectedCount.toLocaleString('nl-NL') : '–'}
                    </td>
                    <td className="py-2.5 pr-4 text-right">
                      <ChevronRight
                        className="ml-auto size-4 text-subtle opacity-0 transition group-focus-within:opacity-100 group-hover:translate-x-0.5 group-hover:opacity-100 motion-reduce:group-hover:translate-x-0"
                        aria-hidden="true"
                      />
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        )}
      </Card>
    </div>
  );
}

/**
 * The score of the last (up to 12) assessments as a line with a point per assessment; the dashed
 * lines are the bands (80 good, 50 attention). Each point shows its date and score on hover; the
 * whole is read out as one list.
 */
function ScoreTrend({ points }: { points: { score: number; finishedAt: string }[] }) {
  const shown = points.slice(-12);
  const x = (index: number) => (index / (shown.length - 1)) * 100;
  // Room above and below, so the points at 0 and 100 are not cut off.
  const y = (score: number) => 6 + (100 - score) * 0.88;
  return (
    <div>
      <div className="mb-2.5 flex items-baseline justify-between text-xs text-muted">
        <span>Scoreverloop</span>
        <span>laatste {shown.length} assessments</span>
      </div>
      <div
        className="relative h-20"
        role="img"
        aria-label={`Scoreverloop: ${shown.map((p) => `${formatDate(p.finishedAt)} ${p.score}`).join(', ')}`}
      >
        <div className="absolute inset-y-0 right-7 left-1.5">
          {[80, 50].map((band) => (
            <span
              key={band}
              className="absolute inset-x-0 border-t border-dashed border-line"
              style={{ top: `${y(band)}%` }}
              aria-hidden="true"
            >
              <span className="absolute left-full -translate-y-1/2 pl-2 text-micro leading-none text-subtle">{band}</span>
            </span>
          ))}
          <svg className="absolute inset-0 size-full overflow-visible" viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">
            <polyline
              points={shown.map((p, i) => `${x(i)},${y(p.score)}`).join(' ')}
              fill="none"
              stroke="var(--color-accent)"
              strokeWidth="1.5"
              strokeLinejoin="round"
              strokeLinecap="round"
              vectorEffect="non-scaling-stroke"
            />
          </svg>
          {shown.map((p, i) => (
            <span
              key={`${p.finishedAt}-${i}`}
              data-tip={`${formatDate(p.finishedAt)}, ${time(p.finishedAt)}: ${p.score} van 100`}
              className={cx(
                'absolute size-2 -translate-x-1/2 -translate-y-1/2 rounded-full ring-2 ring-card transition-transform duration-150 after:absolute after:-inset-2 hover:scale-150',
                TONE_BAR[scoreTone(p.score)],
              )}
              style={{ left: `${x(i)}%`, top: `${y(p.score)}%` }}
            />
          ))}
        </div>
      </div>
    </div>
  );
}

/** Reading is neutral and a preview blue: they change nothing. Changes amber, destructive changes red. */
const RUN_KIND: Record<'read' | 'preview' | 'change' | 'destructive', { label: string; icon: LucideIcon; className: string }> = {
  read: { label: 'Lezen', icon: BookOpen, className: 'text-subtle' },
  preview: { label: 'Preview', icon: Eye, className: 'text-preview' },
  change: { label: 'Wijziging', icon: PencilLine, className: 'text-risk-change' },
  destructive: { label: 'Wijziging', icon: Trash2, className: 'text-risk-destructive' },
};

function dayLabel(iso: string): string {
  const day = new Date(iso).toLocaleDateString('sv-SE');
  const now = new Date();
  if (day === now.toLocaleDateString('sv-SE')) return 'Vandaag';
  now.setDate(now.getDate() - 1);
  if (day === now.toLocaleDateString('sv-SE')) return 'Gisteren';
  return new Date(iso).toLocaleDateString('nl-NL', { weekday: 'long', day: 'numeric', month: 'long' });
}

/** The recent runs grouped by day: what ran, who ran it, and how it ended. */
function ActivityFeed({ runs, onOpen }: { runs: RunRecord[]; onOpen: (run: RunRecord) => void }) {
  const days: { label: string; runs: RunRecord[] }[] = [];
  for (const run of runs) {
    const label = dayLabel(run.startedAt);
    const last = days[days.length - 1];
    if (last?.label === label) last.runs.push(run);
    else days.push({ label, runs: [run] });
  }
  return (
    <div className="space-y-3">
      {days.map((day) => (
        <div key={day.label}>
          <p className="mb-1 text-meta font-medium text-subtle first-letter:uppercase">{day.label}</p>
          <ol className="-mx-2">
            {day.runs.map((run) => (
              <RunRow key={run.runId} run={run} onOpen={() => onOpen(run)} />
            ))}
          </ol>
        </div>
      ))}
    </div>
  );
}

function RunRow({ run, onOpen }: { run: RunRecord; onOpen: () => void }) {
  const kind = RUN_KIND[run.risk === 'read' ? 'read' : run.whatIf ? 'preview' : run.risk === 'destructive' ? 'destructive' : 'change'];
  return (
    <li>
      <button
        type="button"
        onClick={onOpen}
        data-tip={run.actionName}
        className="flex w-full items-center gap-3 rounded-md px-2 py-1.5 text-left transition-colors hover:bg-raised"
      >
        <kind.icon className={cx('size-4 shrink-0', kind.className)} strokeWidth={1.75} aria-hidden="true" />
        <span className="min-w-0 flex-1">
          <span className="block truncate text-dense font-medium text-fg-2">{run.actionName}</span>
          <span className="block truncate text-meta text-subtle">
            {time(run.startedAt)} · {personName(run.user)} · {kind.label}
          </span>
        </span>
        <RunStatusBadge status={run.status} />
      </button>
    </li>
  );
}

const EXPIRING_ICON: Record<ExpiringItem['kind'], LucideIcon> = { secret: KeyRound, certificate: FileBadge, subscription: CreditCard };

/** App secrets, certificates and subscriptions that run out within 30 days; only with a sign-in. */
function Expiring({ tenant, className }: { tenant: Tenant; className?: string }) {
  const canRead = tenant.authMode !== 'delegated' || (tenant.session?.state === 'signed-in' && tenant.session.services.includes('graph'));
  const list = useLoad(() => (canRead ? api.expiring(tenant.id) : Promise.resolve(null)), [tenant.id, canRead]);
  return (
    <Card title="Binnenkort verlopen" className={className}>
      {!canRead ? (
        <p className="text-xs text-muted">Meld je aan bij de tenant om dit te zien.</p>
      ) : list.kind === 'loading' ? (
        <Loading />
      ) : list.kind === 'error' ? (
        <p className="text-xs text-risk-destructive">{list.message}</p>
      ) : list.value === null ? null : (
        <>
          {list.value.items.length === 0 ? (
            <p className="flex items-center gap-2 text-body text-fg-3">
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
                      <span className="block truncate text-body text-fg-2">{item.name}</span>
                      <span className="block truncate text-meta text-subtle">{item.detail}</span>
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
            <p key={problem} className="mt-2 text-meta text-subtle">
              {problem}
            </p>
          ))}
        </>
      )}
    </Card>
  );
}

function QuickAction({ action, onSelect }: { action: ActionManifest; onSelect: () => void }) {
  const Icon = actionIcon(action);
  return (
    <button
      type="button"
      onClick={onSelect}
      className="flex min-h-8 w-full items-center gap-2.5 rounded-md px-2 py-1 text-left text-dense text-fg-2 transition-colors hover:bg-raised hover:text-fg"
    >
      <Icon className="size-4 shrink-0 text-subtle" strokeWidth={1.75} aria-hidden="true" />
      <span className="min-w-0 flex-1 truncate">{action.name}</span>
      <RiskBadge risk={action.risk} />
    </button>
  );
}
