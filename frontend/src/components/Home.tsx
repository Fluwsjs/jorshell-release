import { useEffect, useState, type ReactNode } from 'react';
import {
  Activity,
  ArrowDownRight,
  ArrowUpRight,
  BookOpen,
  CalendarCheck,
  CalendarClock,
  ChevronRight,
  CircleCheck,
  CircleX,
  ClipboardCheck,
  CreditCard,
  Eye,
  FileBadge,
  FolderOpen,
  Hourglass,
  KeyRound,
  ListChecks,
  Minus,
  PencilLine,
  Play,
  ShieldCheck,
  Trash2,
  TriangleAlert,
  UserSearch,
  X,
  Zap,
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
  Risk,
  RunRecord,
  Tenant,
  View,
} from '../types';
import { formatDate } from '../lib/connection';
import { actionIcon } from '../lib/products';
import type { SignInControl } from '../lib/useSignIn';
import { cx, dailyCounts, greeting, personName, safeColor } from '../lib/util';
import { SEVERITIES, SeverityBadge } from './AssessmentView';
import { KIND_LABEL, today } from './DossierView';
import { EmptyState } from './EmptyState';
import { ListSkeleton, clickRow, moveRowFocus, tableClass } from './Table';
import { openCounts } from '../lib/assessment';
import { MorningCheck } from './MorningCheck';
import {
  Card,
  CardLink,
  IconTile,
  PageContainer,
  RunStatusBadge,
  ScoreGauge,
  Sparkline,
  Stat,
  TenantMark,
  buttonClass,
  scoreTone,
} from './ui';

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

const TONE_BAR = { default: 'bg-raised-2', good: 'bg-risk-read', warn: 'bg-risk-change-fill', bad: 'bg-risk-destructive' };

/** What the findings on Start are narrowed to: one status, one category, or both. */
type FocusStatus = 'Fail' | 'Warning' | 'Pass';
type FindingFocus = { status?: FocusStatus; category?: string };

const reduceMotion = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches;

const time = (iso: string) => new Date(iso).toLocaleTimeString('nl-NL', { hour: '2-digit', minute: '2-digit' });

/** The start screen of a tenant: key figures, last assessment, recent runs, what expires and quick actions. */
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
  // The connection is in the top bar (and the sign-in banner above this page), so not repeated here.
  const chip = 'inline-flex items-center gap-1.5 rounded-full border border-line bg-well/40 px-2.5 py-1 text-fg-3';

  return (
    <section aria-label="Start" className="@container flex min-w-0 flex-1 flex-col overflow-y-auto">
      <PageContainer className="space-y-5 py-6">
        {/* The head of the dashboard: who, which tenant, how it is connected, and the main action. */}
        <header className="surface-hero relative overflow-hidden rounded-3xl px-6 py-5">
          <div className="flex flex-wrap items-center gap-x-6 gap-y-4">
            <TenantMark color={tenant.accentColor} className="size-14 rounded-2xl [&>svg]:size-7" />
            <div className="mr-auto min-w-0">
              <div className="flex items-center gap-2 text-xs text-muted">
                <h1 className="font-semibold tracking-[0.06em] text-accent uppercase">Start</h1>
                <span aria-hidden="true">·</span>
                <span>
                  {greeting()}, {personName(user)}
                </span>
              </div>
              <p className="mt-1 truncate text-[1.75rem] leading-tight font-semibold tracking-[-0.03em] text-fg">{tenant.displayName}</p>
              <div className="mt-2.5 flex flex-wrap items-center gap-2 text-xs">
                <span className={chip}>
                  <span className="size-2 rounded-full" style={{ backgroundColor: safeColor(tenant.accentColor) }} aria-hidden="true" />
                  {tenant.primaryDomain}
                </span>
                <span className={chip}>
                  <CalendarClock className="size-3.5 text-subtle" aria-hidden="true" />
                  {assessments.kind === 'loading'
                    ? 'Laden…'
                    : latest
                      ? `Laatste assessment ${formatDate(latest.finishedAt)}, ${time(latest.finishedAt)} · door ${personName(latest.user)}`
                      : 'Nog geen assessment'}
                </span>
              </div>
            </div>
            <div className="flex gap-2">
              <button type="button" onClick={() => onView({ kind: 'user' })} className={cx(buttonClass.secondary, 'h-9 px-3.5')}>
                <UserSearch className="size-3.5" aria-hidden="true" />
                Gebruiker zoeken
              </button>
              {onNewAssessment && (
                <button type="button" onClick={onNewAssessment} className={cx(buttonClass.primary, 'h-9 px-4')}>
                  <Play className="size-3.5" aria-hidden="true" />
                  Nieuw assessment
                </button>
              )}
            </div>
          </div>
        </header>

        {/*
          What happened lately; each opens the page behind it. The findings are not repeated here:
          they are in the security overview right below.
        */}
        <div className={cx('stagger grid gap-3', hasWorkflows ? 'grid-cols-1 @xl:grid-cols-3' : 'grid-cols-1 @xl:grid-cols-2')}>
          <Stat
            label="Runs, laatste 7 dagen"
            value={loading ? '…' : weekRuns.length}
            icon={Activity}
            chart={
              <Sparkline
                values={dailyCounts(
                  weekRuns.map((run) => run.startedAt),
                  7,
                )}
              />
            }
            onClick={() => onView({ kind: 'history' })}
            hint={weekFailed > 0 ? <span className="text-risk-destructive">{weekFailed} mislukt</span> : 'Geen mislukte runs'}
          />
          <Stat
            label="Uitgevoerde wijzigingen"
            value={loading ? '…' : changes.length}
            icon={PencilLine}
            chart={
              <Sparkline
                values={dailyCounts(
                  changes.map((run) => run.startedAt),
                  7,
                )}
                tone="warn"
              />
            }
            onClick={() => onView({ kind: 'audit', auditKind: 'Change' })}
            title="Wijzigingen die echt zijn uitgevoerd. Previews tellen niet mee."
            hint="Laatste 7 dagen, zonder previews"
          />
          {hasWorkflows && (
            <Stat
              label="Open on- en offboardings"
              value={dossiers.kind === 'loading' ? '…' : open.length}
              icon={FolderOpen}
              onClick={() => onView({ kind: 'dossiers' })}
              title="On- en offboardings die gepland zijn, of uitgevoerd met taken die nog open staan."
              hint={`${week.length} gepland deze week`}
            />
          )}
        </div>

        {/* With one tenant the morning check lives here; with more, in Alle tenants. */}
        {tenants.length === 1 && <MorningCheck tenants={tenants} signIn={signIn} onOpenUser={onOpenUser} onOpenAction={onOpenAction} />}

        {/* The state of the tenant leads; what happens around it runs alongside. */}
        <div className="grid gap-5 @5xl:grid-cols-[minmax(0,1fr)_380px]">
          <div className="flex min-w-0 flex-col gap-5">
            {assessments.kind === 'loading' ? (
              <Card title="Beveiligingsstatus" icon={ShieldCheck}>
                <Loading />
              </Card>
            ) : assessments.kind === 'error' ? (
              <Card title="Beveiligingsstatus" icon={ShieldCheck}>
                <p className="text-xs text-risk-destructive">{assessments.message}</p>
              </Card>
            ) : latest === null ? (
              <Card title="Beveiligingsstatus" icon={ShieldCheck}>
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
                onStatus={(status) => narrow({ ...focus, status: focus.status === status ? undefined : status })}
                onCategory={(category) => narrow({ ...focus, category: focus.category === category ? undefined : category })}
              />
            )}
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
          </div>

          <div className="flex min-w-0 flex-col gap-5">
            <Card
              title="Recente runs"
              icon={Activity}
              action={<CardLink onClick={() => onView({ kind: 'history' })}>Run-historie</CardLink>}
            >
              {runs.kind === 'loading' ? (
                <Loading />
              ) : runs.kind === 'error' ? (
                <p className="text-xs text-risk-destructive">{runs.message}</p>
              ) : runs.value.length === 0 ? (
                <EmptyState
                  compact
                  icon={Activity}
                  title="Nog geen runs"
                  action={<CardLink onClick={() => onView({ kind: 'all' })}>Naar Alle acties</CardLink>}
                >
                  Voer een actie uit; hier zie je wat er recent gebeurde.
                </EmptyState>
              ) : (
                <ActivityFeed runs={runs.value.slice(0, 6)} onOpen={onOpenRun} />
              )}
            </Card>
            {hasWorkflows && (
              <Card
                title="Deze week"
                description="On- en offboarding"
                icon={CalendarCheck}
                footer={<CardLink onClick={() => onView({ kind: 'dossiers' })}>Alle on- en offboardings</CardLink>}
              >
                {dossiers.kind === 'loading' ? (
                  <Loading />
                ) : dossiers.kind === 'error' ? (
                  <p className="text-xs text-risk-destructive">{dossiers.message}</p>
                ) : week.length === 0 ? (
                  <EmptyState
                    compact
                    icon={CalendarCheck}
                    title="Geen on- of offboardings gepland deze week"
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

        <Card
          title={favorites.length ? 'Favorieten en veelgebruikt' : 'Veelgebruikte acties'}
          icon={Zap}
          action={<CardLink onClick={() => onView({ kind: 'all' })}>Alle acties</CardLink>}
        >
          {quick.length === 0 && (
            <p className="text-body text-muted">Nog geen favorieten. Markeer een actie met de ster om hem hier te zien.</p>
          )}
          <ul className="stagger grid grid-cols-[repeat(auto-fit,minmax(220px,1fr))] gap-3">
            {quick.map((action) => (
              <li key={action.id}>
                <QuickAction action={action} onSelect={() => onSelectAction(action)} />
              </li>
            ))}
          </ul>
        </Card>
      </PageContainer>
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
            <span className="rounded-sm px-1.5 py-px text-micro font-medium text-fg-3 ring-1 ring-line-strong ring-inset">
              {KIND_LABEL[dossier.kind]}
            </span>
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
 * The state of the tenant at a glance: the score as a gauge with its trend over all assessments, what
 * changed since the previous one, how the findings divide (each part opens those findings), and the
 * score per category.
 */
function SecurityPosture({
  summary,
  history,
  focus,
  onAll,
  onStatus,
  onCategory,
}: {
  summary: AssessmentSummary;
  /** The scores of all assessments, oldest first. */
  history: { score: number; finishedAt: string }[];
  /** The status and category the findings below are narrowed to; those parts show as pressed. */
  focus: FindingFocus;
  onAll: () => void;
  onStatus: (status: FocusStatus) => void;
  onCategory: (name: string) => void;
}) {
  const { score, counts } = summary.summary;
  const total = counts.Fail + counts.Warning + counts.Pass;
  // Accepted risks count apart, not as not in order or attention.
  const open = openCounts(summary.summary);
  const tone = scoreTone(score);
  const comparison = summary.comparison;
  const delta = score !== null && comparison?.previousScore != null ? score - comparison.previousScore : null;
  // Lowest score first; categories without applicable checks last.
  const categories = [...summary.summary.categories].sort((a, b) => (a.score ?? 101) - (b.score ?? 101));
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
    <section className="surface-hero @container flex min-w-0 flex-col rounded-2xl" aria-labelledby="posture-title">
      <div className="flex items-center justify-between gap-3 px-5 pt-4">
        <div className="flex min-w-0 items-center gap-3">
          <ShieldCheck className="size-4 shrink-0 text-subtle" strokeWidth={1.75} aria-hidden="true" />
          <div className="min-w-0">
            <h2 id="posture-title" className="truncate text-card-title font-semibold tracking-[-0.01em] text-fg">
              Beveiligingsstatus
            </h2>
            <p className="mt-0.5 text-xs text-muted">
              Gemeten {formatDate(summary.finishedAt)}, {time(summary.finishedAt)}
              {summary.partial && ' · gedeeltelijk'}
            </p>
          </div>
        </div>
        <CardLink onClick={onAll}>Alle assessments</CardLink>
      </div>

      <div className="grid items-center gap-6 px-5 pt-4 pb-5 @2xl:grid-cols-[auto_minmax(0,1fr)]">
        {/* The score: gauge, verdict and the change since the previous assessment. */}
        <div className="flex flex-col items-center">
          <ScoreGauge score={score} tone={tone} label="Beveiligingsscore">
            <span className="mt-1 block text-xs text-subtle">van 100</span>
          </ScoreGauge>
          <p
            className={cx(
              '-mt-4 rounded-full border px-3 py-1 text-xs font-semibold',
              {
                good: 'border-risk-read/30 bg-risk-read/10 text-risk-read',
                warn: 'border-risk-change/30 bg-risk-change/10 text-risk-change',
                bad: 'border-risk-destructive/30 bg-risk-destructive/10 text-risk-destructive',
                default: 'border-line bg-raised text-muted',
              }[tone],
            )}
          >
            {verdict}
          </p>
        </div>

        <div className="flex min-w-0 flex-col gap-5">
          {/* Compared with the previous assessment; after the first one there is nothing to compare yet. */}
          {!comparison && history.length < 2 ? (
            <p className="rounded-xl border border-dashed border-line px-3 py-2.5 text-body text-muted">
              Eerste meting. Na het volgende assessment zie je hier wat er veranderde.
            </p>
          ) : (
            <div className="grid grid-cols-3 gap-3">
              <Figure label="Sinds vorige">
                {!comparison || delta === null ? (
                  <span className="text-body text-fg-3">Eerste meting</span>
                ) : (
                  <span
                    className={cx(
                      'inline-flex items-center gap-1',
                      delta > 0 ? 'text-risk-read' : delta < 0 ? 'text-risk-destructive' : 'text-fg-3',
                    )}
                  >
                    {delta > 0 ? (
                      <ArrowUpRight className="size-4" aria-hidden="true" />
                    ) : delta < 0 ? (
                      <ArrowDownRight className="size-4" aria-hidden="true" />
                    ) : (
                      <Minus className="size-4" aria-hidden="true" />
                    )}
                    {delta > 0 ? `+${delta}` : delta} punten
                  </span>
                )}
              </Figure>
              <Figure label="Nieuwe bevindingen">{comparison ? comparison.new : '–'}</Figure>
              <Figure label="Opgelost">{comparison ? comparison.resolved : '–'}</Figure>
            </div>
          )}
          {history.length >= 2 && <ScoreTrend points={history} />}

          {total > 0 && (
            <div>
              <div className="mb-2 flex items-baseline justify-between text-xs">
                <span className="font-medium text-fg-3">Verdeling van bevindingen</span>
                <span className="text-subtle tabular-nums">{total} controles</span>
              </div>
              <div
                className="grow-x flex h-2.5 gap-1 overflow-hidden rounded-full"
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
                          'rounded-full transition-opacity duration-150',
                          focus.status && focus.status !== part.status && 'opacity-35',
                        )}
                        style={{ width: `${(part.count / total) * 100}%` }}
                      />
                    ),
                )}
                {open.accepted > 0 && (
                  <span
                    data-tip={`Geaccepteerd: ${open.accepted}`}
                    className="rounded-full bg-subtle"
                    style={{ width: `${(open.accepted / total) * 100}%` }}
                  />
                )}
              </div>
              <div className="mt-3 grid grid-cols-3 gap-2">
                {parts.map((part) => (
                  // oxlint-disable-next-line jsx-a11y/control-has-associated-label -- de tekst staat in de knop, als aantal en label
                  <button
                    key={part.status}
                    type="button"
                    onClick={() => onStatus(part.status)}
                    aria-pressed={focus.status === part.status}
                    data-tip={focus.status === part.status ? 'Filter weghalen' : `Alleen ${part.label.toLowerCase()} tonen`}
                    className={cx(
                      'flex min-w-0 items-center gap-3 rounded-xl border px-3 py-2.5 text-left transition duration-150',
                      focus.status === part.status
                        ? 'border-accent/50 bg-accent/10'
                        : 'border-line bg-well/30 hover:border-line-strong hover:bg-raised/60',
                    )}
                  >
                    <part.icon className={cx('size-4.5 shrink-0', part.text)} aria-hidden="true" />
                    <span className="min-w-0 flex-1">
                      <span className="block text-lg leading-tight font-semibold tracking-tight text-fg tabular-nums">{part.count}</span>
                      <span className="block truncate text-meta text-muted">{part.label}</span>
                    </span>
                    <span className="hidden text-meta text-subtle tabular-nums @4xl:inline">{Math.round((part.count / total) * 100)}%</span>
                  </button>
                ))}
              </div>
              {open.accepted > 0 && <p className="mt-2 text-meta text-muted">Geaccepteerd: {open.accepted}</p>}
            </div>
          )}
        </div>
      </div>

      <div className="border-t border-line px-5 pt-4 pb-5">
        <p className="mb-2 text-xs font-medium text-fg-3">Per categorie, zwakste eerst</p>
        <ul className="grid gap-x-6 gap-y-0.5 @xl:grid-cols-2">
          {categories.map((category) =>
            category.score === null ? (
              <li key={category.key} className="flex items-center gap-3 px-2 py-1.5 text-xs" data-tip="Geen controles van toepassing">
                <span className="w-32 truncate text-subtle">{category.name}</span>
                <span className="h-1.5 flex-1 rounded-full border border-dashed border-line" aria-hidden="true" />
                <span className="w-8 text-right text-subtle">n.v.t.</span>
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
                      : `${category.counts.Fail} niet in orde, ${category.counts.Warning} aandacht: toon ze hieronder`
                  }
                  className={cx(
                    'group flex w-full items-center gap-3 rounded-lg px-2 py-1.5 text-left text-xs transition duration-150',
                    focus.category === category.name ? 'bg-accent/10 ring-1 ring-accent/30 ring-inset' : 'hover:bg-raised/60',
                  )}
                >
                  <span className="w-32 truncate text-fg-2 group-hover:text-fg">{category.name}</span>
                  <span className="h-1.5 flex-1 overflow-hidden rounded-full bg-raised-2" aria-hidden="true">
                    <span
                      className={cx('grow-x block h-full rounded-full', TONE_BAR[scoreTone(category.score)])}
                      style={{ width: `${category.score}%` }}
                    />
                  </span>
                  <span className="w-8 text-right text-body font-semibold text-fg tabular-nums">{category.score}</span>
                </button>
              </li>
            ),
          )}
        </ul>
      </div>
    </section>
  );
}

/** A small labelled figure in the security overview. */
function Figure({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="min-w-0 rounded-xl border border-line bg-well/30 px-3 py-2.5">
      <p className="truncate text-meta text-subtle">{label}</p>
      <div className="mt-1 flex h-7 items-center text-lg font-semibold tracking-tight text-fg tabular-nums">{children}</div>
    </div>
  );
}

const FINDING_STATUS: Record<FocusStatus, { label: string; icon: LucideIcon; className: string }> = {
  Fail: { label: 'Niet in orde', icon: CircleX, className: 'text-risk-destructive' },
  Warning: { label: 'Aandachtspunt', icon: TriangleAlert, className: 'text-risk-change' },
  Pass: { label: 'In orde', icon: CircleCheck, className: 'text-risk-read' },
};

/**
 * The five findings that weigh most: severity first, then how many objects they hit. Open findings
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
          .slice(0, 5)
      : [];
  const filtered = focus.status !== undefined || focus.category !== undefined;
  const filterLabel = [focus.status && FINDING_STATUS[focus.status].label, focus.category].filter(Boolean).join(' · ');
  return (
    <div id="top-findings" className="scroll-mt-4">
      <Card
        title="Belangrijkste bevindingen"
        description={filtered ? 'Gefilterd vanuit de beveiligingsstatus' : 'Open bevindingen, zwaarste eerst'}
        icon={ListChecks}
        action={<CardLink onClick={onAll}>{filtered ? 'Alle met dit filter' : 'Alle bevindingen'}</CardLink>}
        bodyClassName="px-0 pb-2"
      >
        {filtered && (
          <div className="mb-2 flex items-center gap-2 px-5">
            <span className="inline-flex items-center gap-1.5 rounded-md bg-accent/10 py-0.5 pr-1 pl-2 text-xs font-medium text-accent ring-1 ring-accent/30 ring-inset">
              {filterLabel}
              <button
                type="button"
                onClick={onClear}
                aria-label={`Filter ${filterLabel} weghalen`}
                data-tip="Filter weghalen"
                className="grid size-4.5 place-items-center rounded-sm transition hover:bg-accent/20"
              >
                <X className="size-3" aria-hidden="true" />
              </button>
            </span>
          </div>
        )}
        {report.kind === 'loading' ? (
          <div className="px-5">
            <Loading />
          </div>
        ) : report.kind === 'error' ? (
          <p className="px-5 text-xs text-risk-destructive">{report.message}</p>
        ) : top.length === 0 ? (
          <p className="flex items-center gap-2 px-5 py-2 text-body text-fg-3">
            <CircleCheck className="size-4 shrink-0 text-risk-read" aria-hidden="true" />
            {filtered ? 'Geen bevindingen met dit filter.' : 'Geen openstaande bevindingen'}
          </p>
        ) : (
          // oxlint-disable-next-line jsx-a11y/no-noninteractive-element-interactions -- pijltjes verplaatsen de focus tussen de knoppen in de rijen
          <table className="w-full table-fixed text-dense" onKeyDown={moveRowFocus}>
            <thead>
              <tr className="text-left text-micro tracking-[0.06em] text-subtle uppercase">
                <th className="w-28 py-2 pr-3 pl-5 font-semibold">Prioriteit</th>
                <th className="px-3 py-2 font-semibold">Bevinding</th>
                <th className="hidden w-32 px-3 py-2 font-semibold @2xl:table-cell">Status</th>
                <th className="hidden w-24 px-3 py-2 text-right font-semibold @xl:table-cell">Objecten</th>
                <th className="w-10 py-2 pr-5">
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
                    <td className="py-2.5 pr-3 pl-5">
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
                    <td className="hidden px-3 py-2.5 text-right text-xs text-muted tabular-nums @xl:table-cell">
                      {finding.affectedCount > 0 ? finding.affectedCount.toLocaleString('nl-NL') : '–'}
                    </td>
                    <td className="py-2.5 pr-5 text-right">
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
      <div className="mb-2 flex items-baseline justify-between text-xs">
        <span className="font-medium text-fg-3">Scoreverloop</span>
        <span className="text-subtle">laatste {shown.length} assessments</span>
      </div>
      <div
        className="relative h-24 rounded-xl border border-line bg-well/30"
        role="img"
        aria-label={`Scoreverloop: ${shown.map((p) => `${formatDate(p.finishedAt)} ${p.score}`).join(', ')}`}
      >
        <div className="absolute inset-y-2 right-9 left-3">
          {[80, 50].map((band) => (
            <span
              key={band}
              className="absolute inset-x-0 border-t border-dashed border-line-strong/60"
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
              strokeWidth="1.75"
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
                'absolute size-2.5 -translate-x-1/2 -translate-y-1/2 rounded-full ring-2 ring-card transition-transform duration-150 after:absolute after:-inset-2 hover:scale-150',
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

/** Reading and previews change nothing: blue and neutral. Changes amber, destructive changes red. */
const RUN_KIND: Record<
  'read' | 'preview' | 'change' | 'destructive',
  { label: string; icon: LucideIcon; tone: 'accent' | 'default' | 'warn' | 'bad' }
> = {
  read: { label: 'Lezen', icon: BookOpen, tone: 'accent' },
  preview: { label: 'Preview', icon: Eye, tone: 'default' },
  change: { label: 'Wijziging', icon: PencilLine, tone: 'warn' },
  destructive: { label: 'Wijziging', icon: Trash2, tone: 'bad' },
};

function dayLabel(iso: string): string {
  const day = new Date(iso).toLocaleDateString('sv-SE');
  const now = new Date();
  if (day === now.toLocaleDateString('sv-SE')) return 'Vandaag';
  now.setDate(now.getDate() - 1);
  if (day === now.toLocaleDateString('sv-SE')) return 'Gisteren';
  return new Date(iso).toLocaleDateString('nl-NL', { weekday: 'long', day: 'numeric', month: 'long' });
}

/** The recent runs as a timeline, grouped by day: what ran, who ran it, and how it ended. */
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
          {/* The line of the timeline runs behind the icon tiles. */}
          <ol className="relative before:absolute before:top-4 before:bottom-4 before:left-[15px] before:w-px before:bg-line">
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
    <li className="relative">
      <button
        type="button"
        onClick={onOpen}
        data-tip={run.actionName}
        className="flex w-full items-center gap-3 rounded-lg py-1.5 pr-1 text-left transition hover:bg-raised/60"
      >
        <span className="relative rounded-lg bg-card">
          <IconTile icon={kind.icon} tone={kind.tone} />
        </span>
        <span className="min-w-0 flex-1">
          <span className="block truncate text-body font-medium text-fg-2">{run.actionName}</span>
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
    <Card title="Binnenkort verlopen" icon={Hourglass} className={className}>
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

const RISK_TONE: Record<Risk, { label: string; tile: string; dot: string }> = {
  read: { label: 'Lezen', tile: 'bg-info/12 text-info', dot: 'bg-info' },
  change: { label: 'Wijzigen', tile: 'bg-risk-change/12 text-risk-change', dot: 'bg-risk-change-fill' },
  destructive: { label: 'Destructief', tile: 'bg-risk-destructive/12 text-risk-destructive', dot: 'bg-risk-destructive' },
};

function QuickAction({ action, onSelect }: { action: ActionManifest; onSelect: () => void }) {
  const Icon = actionIcon(action);
  const tone = RISK_TONE[action.risk];
  return (
    <button
      type="button"
      onClick={onSelect}
      className="flex h-full w-full items-start gap-3 rounded-lg border border-line bg-canvas p-3 text-left transition duration-150 hover:border-line-strong hover:bg-raised"
    >
      <span className={cx('grid size-9 shrink-0 place-items-center rounded-lg', tone.tile)}>
        <Icon className="size-4.5" aria-hidden="true" />
      </span>
      <span className="min-w-0 flex-1">
        <span className="block text-body leading-snug font-medium text-fg">{action.name}</span>
        <span className="mt-1 flex items-center gap-1.5 text-meta text-muted">
          <span className={cx('size-1.5 rounded-full', tone.dot)} aria-hidden="true" />
          {tone.label}
        </span>
      </span>
    </button>
  );
}
