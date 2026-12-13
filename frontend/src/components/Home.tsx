import { useEffect, useState } from 'react';
import {
  Activity,
  BookOpen,
  Building2,
  CalendarCheck,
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
  Risk,
  RunRecord,
  Tenant,
  View,
} from '../types';
import { formatDate, formatDateTime } from '../lib/connection';
import { actionIcon } from '../lib/products';
import { cx, personName, safeColor } from '../lib/util';
import { SEVERITIES, SeverityBadge } from './AssessmentView';
import { KIND_LABEL, today } from './DossierView';
import { EmptyState } from './EmptyState';
import { ListSkeleton } from './Table';
import { Card, CardLink, CountUp, PageContainer, RunStatusBadge, Stat, buttonClass } from './ui';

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
  const onboarding = actions.find((a) => a.id === 'workflow.onboarding');
  const dossiers = useLoad(() => (hasWorkflows ? api.dossiers(tenant.id) : Promise.resolve([])), [tenant.id, refreshKey, hasWorkflows]);

  const quick = [...favorites, ...COMMON_ACTIONS.filter((id) => !favorites.includes(id))]
    .map((id) => actions.find((a) => a.id === id))
    .filter((a): a is ActionManifest => a !== undefined)
    .slice(0, 4);

  const latest = assessments.kind === 'ready' ? (assessments.value[0] ?? null) : null;
  // The findings of the latest assessment, read from disk (no Graph).
  const report = useLoad(() => (latest ? api.assessment(tenant.id, latest.id) : Promise.resolve(null)), [tenant.id, latest?.id]);
  const weekRuns = runs.kind === 'ready' ? runs.value.filter((run) => Date.now() - Date.parse(run.startedAt) < WEEK_MS) : [];
  const weekFailed = weekRuns.filter((run) => run.status === 'failed').length;
  const weekChanges = weekRuns.filter((run) => run.risk !== 'read' && !run.whatIf && run.status === 'success').length;
  const loading = runs.kind === 'loading' || assessments.kind === 'loading';
  const open = dossiers.kind === 'ready' ? dossiers.value.filter((d) => d.status !== 'done') : [];
  const week = thisWeek(open);

  return (
    <section aria-label="Start" className="@container flex min-w-0 flex-1 flex-col overflow-y-auto bg-page">
      <PageContainer className="space-y-6 py-6">
        <header className="flex flex-wrap items-end gap-x-4 gap-y-3">
          <div className="mr-auto min-w-0">
            <p className="flex min-w-0 items-center gap-1.5 text-xs text-muted">
              <span
                className="size-2 shrink-0 rounded-full"
                style={{ backgroundColor: safeColor(tenant.accentColor) }}
                aria-hidden="true"
              />
              <span className="truncate font-medium text-fg-3">{tenant.displayName}</span>
              <span aria-hidden="true">·</span>
              <span className="truncate">{tenant.primaryDomain}</span>
            </p>
            <h1 className="mt-1 text-title font-semibold tracking-tight text-fg">Start</h1>
            <p className="mt-0.5 text-body text-muted">
              {assessments.kind === 'loading'
                ? '\u00a0'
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

        {/* The score has its own block below; these are the figures that call for work. */}
        <div className={cx('stagger grid gap-3', hasWorkflows ? 'grid-cols-2 @3xl:grid-cols-4' : 'grid-cols-1 @xl:grid-cols-3')}>
          <Stat
            label={
              <>
                <span className="size-2 shrink-0 rounded-[1px] bg-risk-destructive" aria-hidden="true" />
                Niet in orde
              </>
            }
            value={loading ? '…' : latest ? latest.summary.counts.Fail : '–'}
            onClick={() => onView({ kind: 'assessments', status: ['Fail'] })}
            title="Bevindingen van het laatste assessment die niet in orde zijn"
            hint={
              latest
                ? `+${latest.summary.counts.Warning} ${latest.summary.counts.Warning === 1 ? 'aandachtspunt' : 'aandachtspunten'}`
                : 'Nog geen assessment'
            }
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
              label="Open dossiers"
              value={dossiers.kind === 'loading' ? '…' : open.length}
              onClick={() => onView({ kind: 'dossiers' })}
              title="On- en offboardings die gepland zijn, of uitgevoerd met taken die nog open staan."
              hint={`${week.length} gepland deze week`}
            />
          )}
        </div>

        {/* Main column with the state of the tenant, a narrower column with what happens around it. */}
        <div className="grid gap-5 @5xl:grid-cols-[minmax(0,1fr)_360px]">
          <div className="flex min-w-0 flex-col gap-5">
            <Card title="Beveiligingsstatus" action={<CardLink onClick={() => onView({ kind: 'assessments' })}>Alle assessments</CardLink>}>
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
                <SecurityPosture
                  summary={latest}
                  onStatus={(status) => onView({ kind: 'assessments', status: [status] })}
                  onCategory={(category) => onView({ kind: 'assessments', status: [], category })}
                />
              )}
            </Card>
            {latest && (
              <TopFindings
                report={report}
                onFinding={(finding) => onView({ kind: 'assessments', finding })}
                onAll={() => onView({ kind: 'assessments', status: ['Fail', 'Warning'] })}
              />
            )}
          </div>

          <div className="flex min-w-0 flex-col gap-5">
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
                    <RunRow key={run.runId} run={run} onOpen={() => onOpenRun(run)} />
                  ))}
                </ul>
              )}
            </Card>
            {hasWorkflows && (
              <Card
                title="Deze week"
                description="On- en offboarding"
                footer={<CardLink onClick={() => onView({ kind: 'dossiers' })}>Alle dossiers</CardLink>}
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
      </PageContainer>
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
        title={dossier.name}
        className="flex w-full items-start gap-3 rounded-md px-2 py-2 text-left transition hover:bg-raised"
      >
        <span className={cx('mt-px w-16 shrink-0 text-xs tabular-nums', late ? 'font-medium text-risk-change' : 'text-muted')}>
          {new Date(`${date}T00:00:00`).toLocaleDateString('nl-NL', { weekday: 'short', day: 'numeric', month: 'short' })}
        </span>
        <span className="min-w-0 flex-1">
          <span className="block truncate text-body text-fg-2">{dossier.name}</span>
          <span className="mt-1 flex items-center gap-1.5 text-meta">
            <span className="rounded px-1.5 py-px text-micro font-medium text-fg-3 ring-1 ring-line-strong ring-inset">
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

const SCORE_TEXT = { default: 'text-fg', good: 'text-risk-read', warn: 'text-risk-change', bad: 'text-risk-destructive' };

/**
 * The state of the tenant at a glance: the score with its change since the previous assessment, how
 * the findings divide (each part opens those findings), and the score per category.
 */
function SecurityPosture({
  summary,
  onStatus,
  onCategory,
}: {
  summary: AssessmentSummary;
  onStatus: (status: FindingStatus) => void;
  onCategory: (name: string) => void;
}) {
  const { score, counts } = summary.summary;
  const total = counts.Fail + counts.Warning + counts.Pass;
  const tone = scoreTone(score);
  const comparison = summary.comparison;
  const delta = score !== null && comparison?.previousScore != null ? score - comparison.previousScore : null;
  // Lowest score first; categories without applicable checks last.
  const categories = [...summary.summary.categories].sort((a, b) => (a.score ?? 101) - (b.score ?? 101));
  const parts = [
    { status: 'Fail', label: 'Niet in orde', count: counts.Fail, bar: 'bg-risk-destructive', text: 'text-risk-destructive', icon: CircleX },
    { status: 'Warning', label: 'Aandacht', count: counts.Warning, bar: 'bg-risk-change', text: 'text-risk-change', icon: TriangleAlert },
    { status: 'Pass', label: 'In orde', count: counts.Pass, bar: 'bg-risk-read', text: 'text-risk-read', icon: CircleCheck },
  ] as const;

  return (
    <div>
      <div className="flex flex-wrap items-start gap-x-10 gap-y-5">
        <div className="min-w-40">
          <p className="eyebrow">Beveiligingsscore</p>
          <p className="mt-2 flex items-baseline gap-1.5">
            <span className={cx('text-[40px] leading-none font-semibold tracking-tight tabular-nums', SCORE_TEXT[tone])}>
              {score === null ? '–' : <CountUp value={score} />}
            </span>
            {score !== null && <span className="text-body text-muted">/ 100</span>}
          </p>
          <p className="mt-2 text-xs text-muted">
            {!comparison || delta === null ? (
              'Eerste meting'
            ) : delta === 0 ? (
              `Gelijk sinds ${shortDate(comparison.previousAt)}`
            ) : (
              <span className={delta > 0 ? 'text-risk-read' : 'text-risk-destructive'}>
                {delta > 0 ? '▲' : '▼'} {Math.abs(delta)} sinds {shortDate(comparison.previousAt)}
              </span>
            )}
          </p>
          <p className="mt-0.5 text-xs text-subtle">
            Gemeten {formatDate(summary.finishedAt)}, {time(summary.finishedAt)}
            {summary.partial && ' · gedeeltelijk'}
          </p>
        </div>

        <div className="min-w-60 flex-1 space-y-5 pt-1">
          {score !== null && (
            <div>
              <div className="mb-1.5 flex justify-between text-meta text-subtle">
                <span>Score</span>
                <span className="tabular-nums">{score} / 100</span>
              </div>
              <div
                className="h-1.5 overflow-hidden rounded-full bg-raised-2"
                role="progressbar"
                aria-label="Beveiligingsscore"
                aria-valuemin={0}
                aria-valuemax={100}
                aria-valuenow={score}
              >
                <span className={cx('grow-x block h-full rounded-full', TONE_BAR[tone])} style={{ width: `${score}%` }} />
              </div>
            </div>
          )}
          {total > 0 && (
            <div>
              <div className="mb-1.5 flex justify-between text-meta text-subtle">
                <span>Bevindingen</span>
                <span className="tabular-nums">{total} controles</span>
              </div>
              <div
                className="grow-x flex h-1.5 gap-0.5 overflow-hidden rounded-full"
                role="img"
                aria-label={parts.map((part) => `${part.count} ${part.label.toLowerCase()}`).join(', ')}
              >
                {parts.map(
                  (part) =>
                    part.count > 0 && <span key={part.status} className={part.bar} style={{ width: `${(part.count / total) * 100}%` }} />,
                )}
              </div>
              <div className="mt-3 grid grid-cols-3 gap-2">
                {parts.map((part) => (
                  // oxlint-disable-next-line jsx-a11y/control-has-associated-label -- de tekst staat in de knop, als aantal en label
                  <button
                    key={part.status}
                    type="button"
                    onClick={() => onStatus(part.status)}
                    title={`Bevindingen: ${part.label.toLowerCase()}`}
                    className="flex min-w-0 items-center gap-2 rounded-md border border-line px-2.5 py-2 text-left transition hover:border-line-strong hover:bg-raised"
                  >
                    <part.icon className={cx('size-4 shrink-0', part.text)} aria-hidden="true" />
                    <span className="min-w-0">
                      <span className="block text-sm leading-tight font-semibold text-fg tabular-nums">{part.count}</span>
                      <span className="block truncate text-meta text-muted">{part.label}</span>
                    </span>
                  </button>
                ))}
              </div>
            </div>
          )}
        </div>
      </div>

      <div className="mt-5 border-t border-line pt-4">
        <p className="eyebrow mb-1.5">Per categorie</p>
        <ul className="-mx-2 grid gap-x-6 @2xl:grid-cols-2">
          {categories.map((category) =>
            category.score === null ? (
              <li key={category.key} className="grid grid-cols-[minmax(0,9rem)_1fr_2rem] items-center gap-3 px-2 py-1.5 text-xs">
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
                  className="grid w-full grid-cols-[minmax(0,9rem)_1fr_2rem] items-center gap-3 rounded-md px-2 py-1.5 text-left text-xs transition hover:bg-raised"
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
    </div>
  );
}

/** The five open findings that weigh most: severity first, then how many objects they hit. */
function TopFindings({
  report,
  onFinding,
  onAll,
}: {
  report: Load<Assessment | null>;
  onFinding: (id: string) => void;
  onAll: () => void;
}) {
  if (report.kind === 'ready' && report.value === null) return null;
  const top =
    report.kind === 'ready' && report.value
      ? report.value.findings
          .filter((f) => (f.status === 'Fail' || f.status === 'Warning') && f.severity !== 'Info')
          .sort(
            (a, b) =>
              SEVERITIES[a.severity].rank - SEVERITIES[b.severity].rank || b.affectedCount - a.affectedCount || a.id.localeCompare(b.id),
          )
          .slice(0, 5)
      : [];
  return (
    <Card
      title="Belangrijkste bevindingen"
      description="Open bevindingen, zwaarste eerst"
      action={<CardLink onClick={onAll}>Alle bevindingen</CardLink>}
    >
      {report.kind === 'loading' ? (
        <Loading />
      ) : report.kind === 'error' ? (
        <p className="text-xs text-risk-destructive">{report.message}</p>
      ) : top.length === 0 ? (
        <p className="flex items-center gap-2 text-body text-fg-3">
          <CircleCheck className="size-4 shrink-0 text-risk-read" aria-hidden="true" />
          Geen openstaande bevindingen
        </p>
      ) : (
        <ul className="-mx-2 divide-y divide-line-subtle">
          {top.map((finding) => (
            <li key={finding.id}>
              <button
                type="button"
                onClick={() => onFinding(finding.id)}
                className="group flex w-full items-center gap-3 rounded-md px-2 py-2 text-left transition hover:bg-raised"
              >
                <SeverityBadge severity={finding.severity} />
                <span className="min-w-0 flex-1">
                  <span className="block truncate text-body text-fg-2 group-hover:text-fg" title={finding.title}>
                    {finding.title}
                  </span>
                  <span className="block truncate text-meta text-subtle">{finding.category}</span>
                </span>
                {finding.affectedCount > 0 && (
                  <span className="shrink-0 text-xs text-muted tabular-nums">
                    {finding.affectedCount.toLocaleString('nl-NL')} {finding.affectedCount === 1 ? 'object' : 'objecten'}
                  </span>
                )}
                <ChevronRight className="size-4 shrink-0 text-subtle transition group-hover:text-fg-3" aria-hidden="true" />
              </button>
            </li>
          ))}
        </ul>
      )}
    </Card>
  );
}

/** Reading and previews change nothing: neutral grey. Changes amber, destructive changes red. */
const RUN_KIND: Record<'read' | 'preview' | 'change' | 'destructive', { label: string; icon: LucideIcon; tile: string }> = {
  read: { label: 'Lezen', icon: BookOpen, tile: 'bg-raised-2 text-muted' },
  preview: { label: 'Preview', icon: Eye, tile: 'bg-raised-2 text-muted' },
  change: { label: 'Wijziging', icon: PencilLine, tile: 'bg-risk-change/12 text-risk-change' },
  destructive: { label: 'Wijziging', icon: Trash2, tile: 'bg-risk-destructive/12 text-risk-destructive' },
};

function RunRow({ run, onOpen }: { run: RunRecord; onOpen: () => void }) {
  const kind = RUN_KIND[run.risk === 'read' ? 'read' : run.whatIf ? 'preview' : run.risk === 'destructive' ? 'destructive' : 'change'];
  return (
    <li>
      <button
        type="button"
        onClick={onOpen}
        title={run.actionName}
        className="flex w-full items-center gap-3 rounded-md px-2 py-1.5 text-left transition hover:bg-raised"
      >
        <span className={cx('grid size-7 shrink-0 place-items-center rounded-md', kind.tile)} title={kind.label}>
          <kind.icon className="size-3.5" aria-hidden="true" />
        </span>
        <span className="min-w-0 flex-1">
          <span className="block truncate text-body text-fg-2">{run.actionName}</span>
          <span className="block truncate text-meta text-subtle">
            {formatDateTime(run.startedAt)} · {personName(run.user)} · {kind.label}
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
