import { useEffect, useMemo, useRef, useState } from 'react';
import {
  Ban,
  ChevronDown,
  ChevronRight,
  CircleCheck,
  CircleDot,
  CircleMinus,
  CircleSlash,
  CircleX,
  ClipboardCheck,
  Download,
  ExternalLink,
  KeyRound,
  LoaderCircle,
  Play,
  RefreshCw,
  Search,
  ShieldCheck,
  SkipForward,
  Trash2,
  TriangleAlert,
  X,
  type LucideIcon,
} from 'lucide-react';
import {
  Banner,
  buttonClass,
  chipClass,
  Dialog,
  fieldClass,
  PageHeader,
  Meter,
  ScoreFigure,
  scoreTone,
  segmentClass,
  segmentedClass,
  Sparkline,
  menuItemClass,
  popoverClass,
} from './ui';
import { api } from '../api';
import type {
  Assessment,
  AssessmentException,
  AssessmentReportFormat,
  AssessmentSummary,
  ComparisonItem,
  Assessment as AssessmentRecord,
  Finding,
  FindingSeverity,
  FindingStatus,
  NotAssessedStatus,
  Tenant,
} from '../types';
import { cx, flash, formatDuration } from '../lib/util';
import { EmptyState } from './EmptyState';
import { ErrorState, ListSkeleton } from './Table';
import { ExceptionDialog, ExceptionList, formatDay, SEVERITY_NAME } from './AssessmentExceptions';
import {
  assessmentFrameworks,
  EFFORT_LABEL,
  findingFrameworks,
  FRAMEWORK_LABEL,
  isAccepted,
  openCounts,
  trendScores,
  type FrameworkKey,
} from '../lib/assessment';
import { toast } from '../lib/toast';
import { usePopover } from '../lib/usePopover';

interface Props {
  tenant: Tenant;
  /** Changes whenever a run finishes in this page: the list reloads. */
  refreshKey: number;
  /** Opens the assessment action; null when it is not installed. */
  onNewAssessment: (() => void) | null;
  /** Opens the findings with these statuses (default: not in order and attention). */
  initialStatus?: FindingStatus[];
  /** Opens the findings of this category only. */
  initialCategory?: string;
  /** Opens this finding of the newest assessment. */
  initialFinding?: string;
}

export const SEVERITIES: Record<FindingSeverity, { label: string; className: string; rank: number }> = {
  // Critical is the only filled label, so it stands out at a glance; the rest are tints.
  Critical: { label: 'Kritiek', className: 'bg-risk-destructive text-on-risk', rank: 0 },
  High: { label: 'Hoog', className: 'bg-risk-destructive/15 text-risk-destructive', rank: 1 },
  Medium: { label: 'Gemiddeld', className: 'bg-risk-change/15 text-risk-change', rank: 2 },
  Low: { label: 'Laag', className: 'bg-info/15 text-info', rank: 3 },
  Info: { label: 'Info', className: 'bg-raised-2 text-fg-3', rank: 4 },
};

export const STATUSES: Record<FindingStatus, { label: string; icon: LucideIcon; className: string }> = {
  Fail: { label: 'Niet in orde', icon: CircleX, className: 'text-risk-destructive' },
  Warning: { label: 'Aandachtspunt', icon: TriangleAlert, className: 'text-risk-change' },
  Partial: { label: 'Gedeeltelijk', icon: CircleDot, className: 'text-risk-change' },
  Pass: { label: 'In orde', icon: CircleCheck, className: 'text-risk-read' },
  NotApplicable: { label: 'Niet van toepassing', icon: CircleMinus, className: 'text-subtle' },
  NotLicensed: { label: 'Geen licentie', icon: Ban, className: 'text-subtle' },
  PermissionDenied: { label: 'Geen recht', icon: KeyRound, className: 'text-subtle' },
  Skipped: { label: 'Overgeslagen', icon: SkipForward, className: 'text-subtle' },
  Unsupported: { label: 'Niet ondersteund', icon: CircleSlash, className: 'text-subtle' },
  Error: { label: 'Fout', icon: TriangleAlert, className: 'text-risk-destructive' },
};

const STATUS_ORDER: FindingStatus[] = [
  'Fail',
  'Warning',
  'Partial',
  'Pass',
  'NotApplicable',
  'NotLicensed',
  'PermissionDenied',
  'Skipped',
  'Unsupported',
  'Error',
];
// Always shown as a filter; the other statuses only when the assessment has them.
const MAIN_STATUSES: FindingStatus[] = ['Fail', 'Warning', 'Pass'];
const NOT_ASSESSED: NotAssessedStatus[] = ['NotLicensed', 'PermissionDenied', 'Skipped', 'Unsupported', 'Error'];

/** "2 geen licentie, 1 geen recht": why checks of a coverage count could not judge the tenant. */
export function coverageGaps(notAssessed: Record<NotAssessedStatus, number> | undefined): string {
  return NOT_ASSESSED.filter((status) => (notAssessed?.[status] ?? 0) > 0)
    .map((status) => `${notAssessed?.[status]} ${STATUSES[status].label.toLowerCase()}`)
    .join(', ');
}

function categoryCoverage(assessment: AssessmentRecord, key: string) {
  return assessment.coverage?.categories.find((item) => item.key === key) ?? null;
}

const dateTime = new Intl.DateTimeFormat('nl-NL', { dateStyle: 'medium', timeStyle: 'short' });
const shortDate = new Intl.DateTimeFormat('nl-NL', { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' });

function scoreClass(score: number | null): string {
  if (score === null) return 'text-subtle';
  if (score >= 80) return 'text-risk-read';
  if (score >= 50) return 'text-risk-change';
  return 'text-risk-destructive';
}

type ListLoad = { kind: 'loading' } | { kind: 'error'; message: string } | { kind: 'ready'; items: AssessmentSummary[] };
type DetailLoad = { kind: 'idle' } | { kind: 'loading' } | { kind: 'error'; message: string } | { kind: 'ready'; assessment: Assessment };

/** The stored assessments of the active tenant: scores, comparison and findings, with the reports to download. */
export function AssessmentView({ tenant, refreshKey, onNewAssessment, initialStatus, initialCategory, initialFinding }: Props) {
  const [list, setList] = useState<ListLoad>({ kind: 'loading' });
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [detail, setDetail] = useState<DetailLoad>({ kind: 'idle' });
  const [reloadCount, setReloadCount] = useState(0);
  const [reloading, setReloading] = useState(false);
  // Deep links (initialFinding, initialStatus) always open the assessments.
  const [section, setSection] = useState<'assessments' | 'exceptions'>('assessments');
  const [exceptions, setExceptions] = useState<AssessmentException[] | null>(null);
  const [exceptionsError, setExceptionsError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    setExceptions(null);
    setExceptionsError(null);
    api
      .assessmentExceptions(tenant.id)
      .then((items) => {
        if (!cancelled) setExceptions(items);
      })
      .catch((error: unknown) => {
        if (!cancelled) setExceptionsError(error instanceof Error ? error.message : 'Uitzonderingen laden is mislukt.');
      });
    return () => {
      cancelled = true;
    };
  }, [tenant.id, reloadCount]);
  const saveException = (item: AssessmentException) =>
    setExceptions((current) =>
      [...(current ?? []).filter((e) => e.checkId !== item.checkId), item].sort((a, b) => a.checkId.localeCompare(b.checkId)),
    );

  useEffect(() => {
    let cancelled = false;
    setReloading(true);
    api
      .assessments(tenant.id)
      .then((items) => {
        if (cancelled) return;
        setList({ kind: 'ready', items });
        setSelectedId((current) => (current && items.some((item) => item.id === current) ? current : (items[0]?.id ?? null)));
      })
      .catch((error: unknown) => {
        if (!cancelled) setList({ kind: 'error', message: error instanceof Error ? error.message : 'Laden is mislukt.' });
      })
      .finally(() => {
        if (!cancelled) setReloading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [tenant.id, refreshKey, reloadCount]);

  // A newer assessment (after a run) becomes the selected one.
  const newestId = list.kind === 'ready' ? (list.items[0]?.id ?? null) : null;
  // The newest complete assessment cannot be removed: the next one compares with it (Remove-JorAssessment).
  const keptId = list.kind === 'ready' ? (list.items.find((item) => !item.partial)?.id ?? null) : null;
  const removed = (id: string) => {
    if (list.kind !== 'ready') return;
    const items = list.items.filter((item) => item.id !== id);
    setList({ kind: 'ready', items });
    setSelectedId(items[0]?.id ?? null);
  };
  useEffect(() => {
    if (newestId) setSelectedId(newestId);
  }, [newestId]);

  useEffect(() => {
    if (!selectedId) {
      setDetail({ kind: 'idle' });
      return;
    }
    let cancelled = false;
    setDetail({ kind: 'loading' });
    api
      .assessment(tenant.id, selectedId)
      .then((assessment) => {
        if (!cancelled) setDetail({ kind: 'ready', assessment });
      })
      .catch((error: unknown) => {
        if (!cancelled) setDetail({ kind: 'error', message: error instanceof Error ? error.message : 'Laden is mislukt.' });
      });
    return () => {
      cancelled = true;
    };
  }, [tenant.id, selectedId]);

  return (
    <section aria-label="Assessments" className="flex min-w-0 flex-1 flex-col">
      <PageHeader
        title="Assessments"
        description={<>{tenant.displayName} · controles die alleen lezen, met rapport in PDF, HTML, Excel en JSON</>}
        actions={
          <>
            <div role="radiogroup" aria-label="Onderdeel" className={cx(segmentedClass, 'h-8')}>
              {(
                [
                  ['assessments', 'Assessments'],
                  ['exceptions', 'Uitzonderingen'],
                ] as const
              ).map(([value, label]) => (
                <button
                  key={value}
                  type="button"
                  role="radio"
                  aria-checked={section === value}
                  onClick={() => setSection(value)}
                  className={segmentClass(section === value)}
                >
                  {label}
                  {value === 'exceptions' && exceptions && exceptions.length > 0 && (
                    <span className="text-micro text-subtle tabular-nums">{exceptions.length}</span>
                  )}
                </button>
              ))}
            </div>
            <button
              type="button"
              onClick={() => setReloadCount((count) => count + 1)}
              disabled={reloading}
              className={buttonClass.secondary}
            >
              <RefreshCw className={cx('size-3.5', reloading && 'animate-spin')} aria-hidden="true" />
              Vernieuwen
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

      {section === 'exceptions' ? (
        <div className="min-h-0 flex-1 overflow-auto">
          <ExceptionList
            tenantId={tenant.id}
            items={exceptions}
            error={exceptionsError}
            onRemoved={(checkId) => setExceptions((current) => (current ?? []).filter((e) => e.checkId !== checkId))}
            onShowFindings={() => setSection('assessments')}
          />
        </div>
      ) : list.kind === 'loading' ? (
        <ListSkeleton rows={5} label="Assessments laden…" className="max-w-xl px-6 py-6" />
      ) : list.kind === 'error' ? (
        <ErrorState title="Assessments niet geladen" message={list.message} onRetry={() => setReloadCount((count) => count + 1)} />
      ) : list.items.length === 0 ? (
        <EmptyState
          icon={ClipboardCheck}
          title={`Nog geen assessment voor ${tenant.displayName}`}
          action={
            onNewAssessment && (
              <button type="button" onClick={onNewAssessment} className={buttonClass.primary}>
                <Play className="size-3.5" aria-hidden="true" />
                Nieuw assessment
              </button>
            )
          }
        >
          Start een assessment met <strong className="text-fg-2">Nieuw assessment</strong>. Het controleert identiteit, Conditional Access,
          apps, licenties, Exchange, Intune, SharePoint en Secure Score, en wijzigt niets.
        </EmptyState>
      ) : (
        <div className="flex min-h-0 flex-1 flex-col lg:flex-row">
          <AssessmentList items={list.items} selectedId={selectedId} onSelect={setSelectedId} />
          <div className="min-w-0 flex-1 overflow-auto">
            {detail.kind === 'loading' || detail.kind === 'idle' ? (
              <ListSkeleton rows={6} label="Assessment laden…" className="max-w-3xl px-6 py-6" />
            ) : detail.kind === 'error' ? (
              <EmptyState icon={TriangleAlert} title="Assessment niet geladen">
                {detail.message}
              </EmptyState>
            ) : (
              <AssessmentReport
                key={detail.assessment.id}
                tenant={tenant}
                assessment={detail.assessment}
                initialStatus={initialStatus}
                initialCategory={initialCategory}
                initialFinding={initialFinding}
                exceptions={exceptions ?? []}
                onExceptionSaved={saveException}
                kept={detail.assessment.id === keptId}
                onRemoved={removed}
              />
            )}
          </div>
        </div>
      )}
    </section>
  );
}

function AssessmentList({
  items,
  selectedId,
  onSelect,
}: {
  items: AssessmentSummary[];
  selectedId: string | null;
  onSelect: (id: string) => void;
}) {
  return (
    <nav aria-label="Eerdere assessments" className="shrink-0 overflow-auto border-b border-line p-2 lg:w-60 lg:border-r lg:border-b-0">
      <ul className="flex gap-1 lg:block lg:space-y-px">
        {items.map((item) => {
          const active = item.id === selectedId;
          const score = item.summary.score;
          const open = openCounts(item.summary);
          return (
            <li key={item.id} className="shrink-0">
              <button
                type="button"
                aria-current={active ? 'true' : undefined}
                onClick={() => onSelect(item.id)}
                className={cx(
                  'flex w-full items-center gap-2 rounded-md px-2.5 py-2 text-left transition',
                  active ? 'bg-raised-2' : 'hover:bg-raised',
                )}
              >
                <span className={cx('w-9 text-lg font-semibold tabular-nums', scoreClass(score))}>{score ?? '–'}</span>
                <span className="min-w-0 flex-1">
                  <span className="block truncate text-xs font-medium text-fg">{shortDate.format(new Date(item.startedAt))}</span>
                  <span className="block text-meta text-subtle">
                    {open.fail} niet in orde · {open.warning} aandacht
                    {open.accepted > 0 ? ` · ${open.accepted} geaccepteerd` : ''}
                    {item.partial ? ' · deels' : ''}
                  </span>
                </span>
              </button>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

function AssessmentReport({
  tenant,
  assessment,
  initialStatus,
  initialCategory,
  initialFinding,
  exceptions,
  onExceptionSaved,
  kept,
  onRemoved,
}: {
  tenant: Tenant;
  assessment: Assessment;
  initialStatus?: FindingStatus[];
  initialCategory?: string;
  initialFinding?: string;
  exceptions: AssessmentException[];
  onExceptionSaved: (item: AssessmentException) => void;
  /** The newest complete assessment: kept, so removing it is explained instead of done. */
  kept: boolean;
  onRemoved: (id: string) => void;
}) {
  const [confirmRemove, setConfirmRemove] = useState(false);
  const [framework, setFramework] = useState<FrameworkKey | null>(null);
  const [editing, setEditing] = useState<Finding | null>(null);
  const [savedNotice, setSavedNotice] = useState<string | null>(null);
  const frameworks = useMemo(() => assessmentFrameworks(assessment.findings), [assessment.findings]);
  const trend = trendScores(assessment.trend);
  const [statusFilter, setStatusFilter] = useState<FindingStatus[]>(initialStatus ?? ['Fail', 'Warning']);
  const [category, setCategory] = useState<string | null>(initialCategory ?? null);
  const findingsRef = useRef<HTMLDivElement>(null);
  // Opened from the start screen with a filter: go straight to the findings.
  useEffect(() => {
    if (initialStatus || initialCategory) findingsRef.current?.scrollIntoView({ block: 'start' });
  }, [initialStatus, initialCategory]);
  const [search, setSearch] = useState('');
  const [openIds, setOpenIds] = useState<Set<string>>(() => new Set());
  const [downloadError, setDownloadError] = useState<string | null>(null);

  const counts = assessment.summary.counts;
  const open = openCounts(assessment.summary);
  const shownCount = (status: FindingStatus) =>
    status === 'Fail' ? open.fail : status === 'Warning' ? open.warning : (counts[status] ?? 0);
  const needle = search.trim().toLowerCase();
  const visible = useMemo(
    () =>
      assessment.findings.filter(
        (f) =>
          (statusFilter.length === 0 || statusFilter.includes(f.status)) &&
          (!category || f.category === category) &&
          (!framework || findingFrameworks(f).includes(framework)) &&
          (!needle || `${f.id} ${f.title} ${f.detail ?? ''} ${f.affectedObjects.join(' ')}`.toLowerCase().includes(needle)),
      ),
    [assessment.findings, statusFilter, category, framework, needle],
  );
  const top = useMemo(
    () =>
      assessment.findings
        .filter((f) => (f.status === 'Fail' || f.status === 'Warning') && f.severity !== 'Info' && !isAccepted(f))
        .sort(
          (a, b) =>
            SEVERITIES[a.severity].rank - SEVERITIES[b.severity].rank ||
            (a.status === 'Fail' ? 0 : 1) - (b.status === 'Fail' ? 0 : 1) ||
            a.id.localeCompare(b.id),
        )
        .slice(0, 10),
    [assessment.findings],
  );

  const toggle = (id: string) =>
    setOpenIds((current) => {
      const next = new Set(current);
      if (next.has(id)) next.delete(id);
      else next.add(id);
      return next;
    });
  const showFinding = (id: string) => {
    setStatusFilter([]);
    setCategory(null);
    setFramework(null);
    setSearch('');
    setOpenIds((current) => new Set(current).add(id));
    window.setTimeout(() => {
      const element = document.getElementById(`finding-${id}`);
      element?.scrollIntoView({ behavior: 'smooth', block: 'center' });
      flash(element);
    }, 50);
  };
  // Opened from a finding on the start screen: show and open that one.
  useEffect(() => {
    if (initialFinding && assessment.findings.some((f) => f.id === initialFinding)) showFinding(initialFinding);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [initialFinding]);
  const [downloading, setDownloading] = useState<AssessmentReportFormat | null>(null);
  const exportMenu = usePopover();
  const download = (format: AssessmentReportFormat) => {
    setDownloadError(null);
    setDownloading(format);
    api
      .downloadAssessment(tenant.id, assessment.id, format)
      .catch((error: unknown) => {
        setDownloadError(error instanceof Error ? error.message : 'Downloaden is mislukt.');
      })
      .finally(() => setDownloading(null));
  };

  return (
    <div className="@container max-w-[1200px] space-y-6 px-6 py-5">
      <div className="flex flex-wrap items-start gap-4">
        <div className="mr-auto min-w-0">
          <h2 className="text-card-title font-semibold text-fg">Assessment van {dateTime.format(new Date(assessment.startedAt))}</h2>
          <p className="mt-0.5 text-xs text-muted">
            Door {assessment.user.split('\\').pop()} · {formatDuration(assessment.durationMs)} · JorShell {assessment.version}
          </p>
          {/* The account can be an app id (a GUID): useful for support, not as a headline. */}
          {assessment.account && (
            <details className="mt-1">
              <summary className="w-fit cursor-pointer text-meta text-subtle hover:text-muted">Technische details</summary>
              <p className="mt-1 font-mono text-meta break-all text-subtle">Account: {assessment.account}</p>
            </details>
          )}
          {(assessment.partial || !assessment.exchange) && (
            <p className="mt-1 text-xs text-risk-change">
              {assessment.partial ? `Gedeeltelijk: alleen ${assessment.categories.join(', ')}. ` : ''}
              {!assessment.exchange ? 'Exchange Online was niet verbonden; de Exchange-controles zijn niet uitgevoerd.' : ''}
            </p>
          )}
        </div>
        <div className="flex items-center gap-1.5">
          <div ref={exportMenu.ref} className="relative">
            <button
              type="button"
              onClick={() => exportMenu.setOpen((value) => !value)}
              disabled={downloading !== null}
              aria-busy={downloading !== null || undefined}
              aria-expanded={exportMenu.open}
              aria-haspopup="menu"
              className={buttonClass.secondary}
            >
              {downloading ? (
                <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
              ) : (
                <Download className="size-3.5" aria-hidden="true" />
              )}
              Exporteren
              <ChevronDown className={cx('size-3.5 text-subtle transition', exportMenu.open && 'rotate-180')} aria-hidden="true" />
            </button>
            {exportMenu.open && (
              <div
                role="menu"
                aria-label="Rapport downloaden"
                className={cx(popoverClass, 'top-full right-0 mt-1.5 w-40 origin-top-right p-1.5')}
              >
                {(
                  [
                    ['pdf', 'PDF'],
                    ['html', 'HTML'],
                    ['xlsx', 'Excel'],
                    ['json', 'JSON'],
                  ] as [AssessmentReportFormat, string][]
                ).map(([format, label]) => (
                  <button
                    key={format}
                    type="button"
                    role="menuitem"
                    onClick={() => {
                      exportMenu.setOpen(false);
                      download(format);
                    }}
                    className={menuItemClass}
                  >
                    {label}
                  </button>
                ))}
              </div>
            )}
          </div>
          <button
            type="button"
            onClick={() => setConfirmRemove(true)}
            aria-label="Verwijderen"
            data-tip="Assessment verwijderen"
            className={cx(buttonClass.secondary, 'px-2! enabled:hover:border-risk-destructive/60 enabled:hover:text-risk-destructive')}
          >
            <Trash2 className="size-3.5" aria-hidden="true" />
          </button>
        </div>
      </div>
      {confirmRemove && (
        <RemoveAssessmentDialog
          tenantId={tenant.id}
          assessment={assessment}
          kept={kept}
          onClose={() => setConfirmRemove(false)}
          onRemoved={() => onRemoved(assessment.id)}
        />
      )}
      {downloadError && (
        <p role="alert" className="text-xs text-risk-destructive">
          {downloadError}
        </p>
      )}

      {/* The total on the left, the categories it is made of beside it. */}
      <div className="surface grid rounded-xl @3xl:grid-cols-[15rem_minmax(0,1fr)]">
        <div className="border-b border-line-subtle p-4 @3xl:border-r @3xl:border-b-0">
          <p className="mb-1 text-dense font-medium text-fg-2">Totaalscore</p>
          <ScoreFigure score={assessment.summary.score} label="Totaalscore" />
          <dl className="mt-4 space-y-1.5 text-xs">
            {assessment.comparison?.previousScore != null && assessment.summary.score !== null && (
              <div className="flex justify-between gap-2">
                <dt className="text-muted">Vorige keer</dt>
                <dd className="text-fg-2 tabular-nums">
                  {assessment.comparison.previousScore} ({assessment.summary.score - assessment.comparison.previousScore >= 0 ? '+' : ''}
                  {assessment.summary.score - assessment.comparison.previousScore})
                </dd>
              </div>
            )}
            {assessment.coverage && assessment.coverage.percent !== null && (
              <div className="flex justify-between gap-2" data-tip={coverageGaps(assessment.coverage.notAssessed) || undefined}>
                <dt className="text-muted">Dekking</dt>
                <dd className="text-fg-2 tabular-nums">
                  {assessment.coverage.percent}%
                  <span className="sr-only">
                    : {assessment.coverage.assessed} van {assessment.coverage.total} controles beoordeeld
                  </span>
                </dd>
              </div>
            )}
          </dl>
          {trend && (
            <div className="mt-4">
              <Sparkline values={trend} width={200} height={36} tone={scoreTone(assessment.summary.score) === 'bad' ? 'bad' : 'accent'} />
              <span className="mt-1.5 block text-xs text-muted">Laatste {trend.length} assessments</span>
              <span className="sr-only">Scoreverloop: {trend.join(', ')}</span>
            </div>
          )}
        </div>
        <div className="grid content-start gap-x-4 p-2 @2xl:grid-cols-2">
          {assessment.summary.categories.map((item) => {
            const active = category === item.name;
            const gaps = coverageGaps(categoryCoverage(assessment, item.key)?.notAssessed);
            const row = 'flex w-full items-center gap-3 rounded-md px-2.5 py-2 text-left';
            const body = (
              <>
                <span className="min-w-0 flex-1">
                  <span className={cx('block truncate text-dense', item.score === null ? 'text-muted' : 'font-medium text-fg')}>
                    {item.name}
                  </span>
                  <span className="block truncate text-xs text-muted">
                    {item.score === null ? 'Niet van toepassing' : `${item.counts.Fail} niet in orde · ${item.counts.Warning} aandacht`}
                    {gaps && ` · niet beoordeeld: ${gaps}`}
                  </span>
                </span>
                {item.score !== null && <Meter score={item.score} className="w-20 shrink-0" />}
                <span className="w-7 shrink-0 text-right text-dense font-semibold text-fg tabular-nums">{item.score ?? '–'}</span>
              </>
            );
            // A category without applicable checks has no findings to show.
            if (item.score === null) {
              return (
                <div key={item.key} className={row} data-tip={gaps ? `Niet beoordeeld: ${gaps}` : undefined}>
                  {body}
                </div>
              );
            }
            return (
              <button
                key={item.key}
                type="button"
                aria-pressed={active}
                data-tip={gaps ? `Niet beoordeeld: ${gaps}` : active ? 'Filter weghalen' : `Bevindingen van ${item.name} tonen`}
                onClick={() => {
                  setCategory(active ? null : item.name);
                  findingsRef.current?.scrollIntoView({
                    behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth',
                    block: 'start',
                  });
                }}
                className={cx(row, 'transition-colors duration-(--duration-fast)', active ? 'bg-raised-2' : 'hover:bg-raised')}
              >
                {body}
              </button>
            );
          })}
        </div>
      </div>

      {(assessment.frameworks ?? []).length > 0 && (
        <div>
          <h3 className="mb-2 text-card-title font-semibold text-fg">Frameworks</h3>
          <ul className="surface divide-y divide-line-subtle rounded-xl px-4">
            {(assessment.frameworks ?? []).map((item) => (
              <li key={item.key} className="flex flex-wrap items-center gap-x-4 gap-y-1 py-2.5 text-dense">
                <span className="min-w-0 flex-1 basis-60 text-fg">
                  {item.label}: {item.passed} van {item.total} gecontroleerde punten in orde
                </span>
                <span className="block h-1 w-40 overflow-hidden rounded-full bg-raised-2" aria-hidden="true">
                  <span
                    className="grow-x block h-full rounded-full bg-accent"
                    style={{ width: `${item.total ? (100 * item.passed) / item.total : 0}%` }}
                  />
                </span>
              </li>
            ))}
          </ul>
          <p className="mt-1.5 text-xs text-muted">Geen volledige audit: alleen de punten die JorShell controleert.</p>
        </div>
      )}

      {assessment.comparison && <Comparison comparison={assessment.comparison} onShow={showFinding} />}

      {/* Top risks */}
      <div>
        <h3 className="mb-2 text-card-title font-semibold text-fg">Top 10 risico&apos;s</h3>
        {top.length === 0 ? (
          <p className="text-xs text-muted">Geen openstaande risico&apos;s gevonden.</p>
        ) : (
          <ol className="surface divide-y divide-line-subtle overflow-hidden rounded-xl">
            {top.map((finding, index) => (
              <li key={finding.id}>
                <button
                  type="button"
                  onClick={() => showFinding(finding.id)}
                  className="flex w-full items-center gap-3 px-3 py-2 text-left text-dense transition-colors hover:bg-raised"
                >
                  <span className="w-5 text-right text-xs text-subtle tabular-nums">{index + 1}</span>
                  <SeverityBadge severity={finding.severity} />
                  <StatusLabel status={finding.status} compact />
                  <span className="min-w-0 flex-1 truncate text-fg">{finding.title}</span>
                  <span className="hidden w-[42%] shrink-0 truncate text-xs text-muted @3xl:block">{finding.detail}</span>
                </button>
              </li>
            ))}
          </ol>
        )}
      </div>

      {/* All findings */}
      <div ref={findingsRef} className="scroll-mt-4">
        <div className="mb-2 flex flex-wrap items-center gap-2">
          <h3 className="mr-2 text-card-title font-semibold text-fg">Bevindingen</h3>
          {STATUS_ORDER.filter((status) => MAIN_STATUSES.includes(status) || shownCount(status) > 0 || statusFilter.includes(status)).map(
            (status) => {
              const active = statusFilter.includes(status);
              const meta = STATUSES[status];
              return (
                <button
                  key={status}
                  type="button"
                  aria-pressed={active}
                  onClick={() => setStatusFilter((current) => (active ? current.filter((s) => s !== status) : [...current, status]))}
                  className={chipClass(active)}
                >
                  <meta.icon className={cx('size-3.5', meta.className)} aria-hidden="true" />
                  {meta.label}
                  <span className="text-subtle tabular-nums">{shownCount(status)}</span>
                </button>
              );
            },
          )}
          {open.accepted > 0 && <span className="text-xs text-muted">Geaccepteerd: {open.accepted}</span>}
          {frameworks.length > 0 && (
            <div role="radiogroup" aria-label="Filter op framework" className={cx(segmentedClass, 'h-7')}>
              {([null, ...frameworks] as (FrameworkKey | null)[]).map((key) => (
                <button
                  key={key ?? 'all'}
                  type="button"
                  role="radio"
                  aria-checked={framework === key}
                  onClick={() => setFramework(key)}
                  className={segmentClass(framework === key)}
                >
                  {key ? FRAMEWORK_LABEL[key] : 'Alle'}
                </button>
              ))}
            </div>
          )}
          {category && (
            <button
              type="button"
              onClick={() => setCategory(null)}
              aria-label={`Filter op categorie ${category} weghalen`}
              className="flex h-7 items-center gap-1.5 rounded-md border border-line-strong bg-raised-2 px-2.5 text-xs text-fg transition-colors hover:bg-line-strong"
            >
              {category}
              <X className="size-3.5 text-muted" aria-hidden="true" />
            </button>
          )}
          <div className="relative ml-auto w-64">
            <Search className="pointer-events-none absolute top-1/2 left-2 size-3.5 -translate-y-1/2 text-subtle" aria-hidden="true" />
            <input
              type="search"
              value={search}
              onChange={(event) => setSearch(event.target.value)}
              placeholder="Zoek in bevindingen en objecten"
              aria-label="Zoeken in bevindingen"
              className={cx(fieldClass, 'w-full pr-2 pl-7')}
            />
          </div>
        </div>
        {visible.length === 0 ? (
          <p className="py-6 text-center text-xs text-muted">Geen bevindingen bij deze filters.</p>
        ) : (
          assessment.summary.categories
            .map((category) => ({ category, findings: visible.filter((f) => f.category === category.name) }))
            .filter((group) => group.findings.length > 0)
            .map(({ category, findings }) => (
              <div key={category.key} className="mb-4">
                <h4 className="mb-1.5 text-dense font-medium text-fg-2">{category.name}</h4>
                <ul className="surface divide-y divide-line-subtle overflow-hidden rounded-xl">
                  {findings.map((finding) => (
                    <FindingRow
                      key={finding.id}
                      finding={finding}
                      open={openIds.has(finding.id)}
                      onToggle={() => toggle(finding.id)}
                      onException={() => setEditing(finding)}
                      hasException={exceptions.some((e) => e.checkId === finding.id)}
                    />
                  ))}
                </ul>
              </div>
            ))
        )}
      </div>
      {editing && (
        <ExceptionDialog
          tenantId={tenant.id}
          finding={editing}
          existing={exceptions.find((e) => e.checkId === editing.id)}
          onClose={() => setEditing(null)}
          onSaved={(item) => {
            onExceptionSaved(item);
            setSavedNotice(`Uitzondering voor ${item.checkId} opgeslagen. Die geldt vanaf het volgende assessment.`);
            setEditing(null);
          }}
        />
      )}
      {savedNotice && (
        <p role="status" className="text-xs text-risk-read">
          {savedNotice}
        </p>
      )}
    </div>
  );
}

function Comparison({ comparison, onShow }: { comparison: NonNullable<Assessment['comparison']>; onShow: (id: string) => void }) {
  const parts: { key: 'new' | 'resolved' | 'unchanged'; label: string; className: string }[] = [
    { key: 'new', label: 'Nieuw', className: 'text-risk-destructive' },
    { key: 'resolved', label: 'Opgelost', className: 'text-risk-read' },
    { key: 'unchanged', label: 'Nog open', className: 'text-risk-change' },
  ];
  return (
    <div>
      <h3 className="mb-2 text-card-title font-semibold text-fg">
        Sinds het vorige assessment{' '}
        <span className="text-xs font-normal text-muted">({dateTime.format(new Date(comparison.previousAt))})</span>
      </h3>
      <div className="surface grid divide-y divide-line-subtle rounded-xl md:grid-cols-3 md:divide-x md:divide-y-0">
        {parts.map((part) => {
          const items: ComparisonItem[] = comparison[part.key];
          return (
            <div key={part.key} className="min-w-0 p-3">
              <div className="flex items-baseline gap-2">
                <span className={cx('text-xl font-semibold tabular-nums', part.className)}>{items.length}</span>
                <span className="text-xs text-fg-3">{part.label}</span>
              </div>
              <ul className="mt-1.5 max-h-40 space-y-0.5 overflow-y-auto">
                {items.map((item) => (
                  <li key={item.id}>
                    <button
                      type="button"
                      onClick={() => onShow(item.id)}
                      className="flex w-full min-w-0 items-center gap-2 rounded-sm px-1 py-0.5 text-left text-xs text-fg-2 hover:bg-raised"
                    >
                      <span className="w-12 shrink-0 font-mono text-meta text-subtle">{item.id}</span>
                      <span className="truncate">{item.title}</span>
                      {item.accepted && <span className="shrink-0 rounded-sm bg-raised-2 px-1 text-micro text-fg-3">Geaccepteerd</span>}
                      {item.affectedDelta !== 0 && part.key === 'unchanged' && (
                        <span
                          className={cx(
                            'ml-auto shrink-0 tabular-nums',
                            item.affectedDelta > 0 ? 'text-risk-destructive' : 'text-risk-read',
                          )}
                        >
                          {item.affectedDelta > 0 ? '+' : ''}
                          {item.affectedDelta}
                        </span>
                      )}
                    </button>
                  </li>
                ))}
              </ul>
            </div>
          );
        })}
      </div>
    </div>
  );
}

const OBJECT_PAGE = 50;

function FindingRow({
  finding,
  open,
  onToggle,
  onException,
  hasException,
}: {
  finding: Finding;
  open: boolean;
  onToggle: () => void;
  onException: () => void;
  hasException: boolean;
}) {
  const canExcept = finding.status === 'Fail' || finding.status === 'Warning';
  const [showAll, setShowAll] = useState(false);
  const objects = showAll ? finding.affectedObjects : finding.affectedObjects.slice(0, OBJECT_PAGE);
  const hidden = finding.affectedCount - objects.length;
  return (
    <li id={`finding-${finding.id}`}>
      <button
        type="button"
        aria-expanded={open}
        onClick={onToggle}
        className={cx(
          'flex w-full items-center gap-3 px-3 py-2 text-left text-dense transition-colors',
          open ? 'bg-raised' : 'hover:bg-raised/60',
        )}
      >
        {open ? (
          <ChevronDown className="size-3.5 shrink-0 text-subtle" aria-hidden="true" />
        ) : (
          <ChevronRight className="size-3.5 shrink-0 text-subtle" aria-hidden="true" />
        )}
        <span className="w-14 shrink-0 font-mono text-meta text-subtle">{finding.id}</span>
        <SeverityBadge severity={finding.severity} />
        <span className="min-w-0 flex-1 truncate text-fg">
          {finding.title}
          {finding.defaultSeverity && (
            <span className="ml-1.5 text-meta text-subtle">(was {SEVERITY_NAME[finding.defaultSeverity].toLowerCase()})</span>
          )}
        </span>
        {finding.exception && (
          <span
            className={cx(
              'shrink-0 rounded-sm px-1.5 py-px text-meta font-medium',
              finding.exception.expired ? 'bg-risk-change/15 text-risk-change' : 'bg-raised-2 text-fg-3',
            )}
          >
            {finding.exception.expired ? 'Uitzondering verlopen' : `Geaccepteerd tot ${formatDay(finding.exception.until)}`}
          </span>
        )}
        {finding.affectedCount > 0 && <span className="shrink-0 text-xs text-subtle tabular-nums">{finding.affectedCount}</span>}
        <StatusLabel status={finding.status} />
      </button>
      {open && (
        <div className="space-y-2.5 border-t border-line-subtle bg-canvas px-10 py-3 text-xs leading-relaxed">
          {((finding.tags ?? []).length > 0 || finding.effort) && (
            <div className="flex flex-wrap items-center gap-1.5">
              {finding.effort && (
                <span className="rounded-sm bg-accent/10 px-1.5 py-px text-meta font-medium text-accent">
                  {EFFORT_LABEL[finding.effort]}
                </span>
              )}
              {(finding.tags ?? []).map((tag) => (
                <span key={tag} className="rounded-sm bg-raised-2 px-1.5 py-px font-mono text-micro text-fg-3">
                  {tag.replace(/^SCuBA:/, 'CISA SCuBA ').replace(/^CIS:/, 'CIS ')}
                </span>
              ))}
            </div>
          )}
          {finding.impact && <p className="text-fg-3">{finding.impact}</p>}
          {finding.detail && <p className="text-fg-2">{finding.detail}</p>}
          {finding.evidence && (
            <dl className="grid grid-cols-[auto_minmax(0,1fr)] gap-x-2 text-fg-3">
              <dt className="text-subtle">Gemeten</dt>
              <dd className="font-mono text-meta break-words">{finding.evidence.observed}</dd>
              <dt className="text-subtle">Verwacht</dt>
              <dd className="font-mono text-meta break-words">{finding.evidence.expected}</dd>
            </dl>
          )}
          {finding.exception && <p className="text-fg-3">Reden van de uitzondering: {finding.exception.reason}</p>}
          {finding.recommendation && (finding.status === 'Fail' || finding.status === 'Warning') && (
            <p className="text-fg-3">
              <strong className="font-semibold text-accent">Aanbeveling: </strong>
              {finding.recommendation}
            </p>
          )}
          {finding.affectedObjects.length > 0 && (
            <div>
              <div className="mb-1 text-subtle">Objecten ({finding.affectedCount.toLocaleString('nl-NL')})</div>
              <ul className="max-h-72 overflow-auto rounded-md border border-line bg-well px-2.5 py-1.5 font-mono text-meta leading-5 text-fg-3">
                {objects.map((item, index) => (
                  <li key={index} className="break-words">
                    {item}
                  </li>
                ))}
              </ul>
              {hidden > 0 && (
                <div className="mt-1 text-subtle">
                  {showAll || finding.affectedObjects.length <= OBJECT_PAGE ? (
                    `En nog ${hidden.toLocaleString('nl-NL')} (alleen de eerste ${finding.affectedObjects.length} zijn bewaard).`
                  ) : (
                    <button type="button" onClick={() => setShowAll(true)} className="text-accent hover:underline">
                      Toon alle {finding.affectedObjects.length}
                    </button>
                  )}
                </div>
              )}
            </div>
          )}
          {finding.reference && (
            <a
              href={finding.reference}
              target="_blank"
              rel="noreferrer noopener"
              className="inline-flex items-center gap-1 text-accent hover:underline"
            >
              Documentatie van Microsoft
              <ExternalLink className="size-3" aria-hidden="true" />
            </a>
          )}
          {canExcept && (
            <div>
              <button type="button" onClick={onException} className={buttonClass.secondary}>
                <ShieldCheck className="size-3.5" aria-hidden="true" />
                {hasException ? 'Uitzondering wijzigen' : 'Uitzondering'}
              </button>
            </div>
          )}
        </div>
      )}
    </li>
  );
}

export function SeverityBadge({ severity }: { severity: FindingSeverity }) {
  const meta = SEVERITIES[severity] ?? SEVERITIES.Info;
  return (
    <span className={cx('w-[4.5rem] shrink-0 rounded-sm px-1.5 py-px text-center text-meta font-semibold', meta.className)}>
      {meta.label}
    </span>
  );
}

function StatusLabel({ status, compact = false }: { status: FindingStatus; compact?: boolean }) {
  const meta = STATUSES[status] ?? STATUSES.Error;
  const Icon = meta.icon;
  return (
    <span className={cx('flex shrink-0 items-center gap-1 text-xs', meta.className, compact ? 'w-30' : 'w-36 justify-end')}>
      <Icon className="size-3.5 shrink-0" aria-hidden="true" />
      {meta.label}
    </span>
  );
}

/**
 * Asks before an assessment is removed with its reports and snapshot (Remove-JorAssessment). The
 * newest complete assessment is kept: then the dialog only explains why.
 */
function RemoveAssessmentDialog({
  tenantId,
  assessment,
  kept,
  onClose,
  onRemoved,
}: {
  tenantId: string;
  assessment: Assessment;
  kept: boolean;
  onClose: () => void;
  onRemoved: () => void;
}) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const when = dateTime.format(new Date(assessment.startedAt));
  const remove = () => {
    setBusy(true);
    setError(null);
    api
      .removeAssessment(tenantId, assessment.id)
      .then(() => {
        toast('Assessment verwijderd, met de rapporten en de snapshot');
        onClose();
        onRemoved();
      })
      .catch((reason: unknown) => {
        setError(reason instanceof Error ? reason.message : 'Verwijderen is mislukt.');
        setBusy(false);
      });
  };

  if (kept) {
    return (
      <Dialog
        title="Dit assessment blijft bewaard"
        description={`Assessment van ${when}`}
        onClose={onClose}
        footer={
          <button type="button" onClick={onClose} className={buttonClass.secondary}>
            Begrepen
          </button>
        }
      >
        <p className="text-sm text-fg-3">
          Dit is het nieuwste volledige assessment. Het volgende assessment vergelijkt ermee (nieuw, opgelost, nog open), daarom kan het
          niet worden verwijderd. Voer eerst een nieuw assessment uit; daarna kan dit weg.
        </p>
      </Dialog>
    );
  }
  return (
    <Dialog
      title="Assessment verwijderen?"
      description={`Assessment van ${when} · score ${assessment.summary.score ?? '–'}`}
      tone="danger"
      onClose={onClose}
      footer={
        <>
          <button type="button" onClick={onClose} className={buttonClass.secondary}>
            Annuleren
          </button>
          <button type="button" disabled={busy} onClick={remove} className={buttonClass.danger}>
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
      <div className="space-y-3 text-sm text-fg-3">
        <p>
          Het assessment, de rapporten (PDF, HTML, Excel en JSON) en de opgeslagen gegevens worden verwijderd. Dit kan niet ongedaan worden
          gemaakt. In het auditlog blijft staan dat het is verwijderd.
        </p>
        {error && <Banner tone="danger">{error}</Banner>}
      </div>
    </Dialog>
  );
}
