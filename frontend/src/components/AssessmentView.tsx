import { useEffect, useMemo, useRef, useState } from 'react';
import {
  ChevronDown,
  ChevronRight,
  CircleCheck,
  CircleMinus,
  CircleX,
  ClipboardCheck,
  Download,
  ExternalLink,
  Play,
  RefreshCw,
  Search,
  TriangleAlert,
  X,
  type LucideIcon,
} from 'lucide-react';
import { buttonClass, fieldClass, PageHeader, ScoreRing, scoreTone } from './ui';
import { api } from '../api';
import type {
  Assessment,
  AssessmentReportFormat,
  AssessmentSummary,
  ComparisonItem,
  Finding,
  FindingSeverity,
  FindingStatus,
  Tenant,
} from '../types';
import { cx, flash, formatDuration } from '../lib/util';
import { EmptyState } from './EmptyState';
import { ErrorState, ListSkeleton } from './Table';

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
  Pass: { label: 'In orde', icon: CircleCheck, className: 'text-risk-read' },
  NotApplicable: { label: 'Niet van toepassing', icon: CircleMinus, className: 'text-subtle' },
  Error: { label: 'Fout', icon: TriangleAlert, className: 'text-risk-destructive' },
};

const STATUS_ORDER: FindingStatus[] = ['Fail', 'Warning', 'Pass', 'NotApplicable', 'Error'];

const dateTime = new Intl.DateTimeFormat('nl-NL', { dateStyle: 'medium', timeStyle: 'short' });
const shortDate = new Intl.DateTimeFormat('nl-NL', { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' });

function scoreClass(score: number | null): string {
  if (score === null) return 'text-subtle';
  if (score >= 80) return 'text-risk-read';
  if (score >= 50) return 'text-risk-change';
  return 'text-risk-destructive';
}

function scoreBar(score: number | null): string {
  if (score === null) return 'bg-subtle';
  if (score >= 80) return 'bg-risk-read';
  if (score >= 50) return 'bg-risk-change';
  return 'bg-risk-destructive';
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
        description={<>{tenant.displayName} · controles die alleen lezen, met rapport in HTML, Excel en JSON</>}
        actions={
          <>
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

      {list.kind === 'loading' ? (
        <ListSkeleton rows={5} label="Assessments laden…" className="max-w-xl px-6 py-6" />
      ) : list.kind === 'error' ? (
        <ErrorState title="Assessments niet geladen" message={list.message} onRetry={() => setReloadCount((count) => count + 1)} />
      ) : list.items.length === 0 ? (
        <EmptyState icon={ClipboardCheck} title={`Nog geen assessment voor ${tenant.displayName}`}>
          Start een assessment met <strong className="text-fg-2">Nieuw assessment</strong>. Het controleert identiteit, Conditional Access,
          apps, licenties, Exchange, Intune, SharePoint en Secure Score, en wijzigt niets.
        </EmptyState>
      ) : (
        <div className="flex min-h-0 flex-1">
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
    <nav aria-label="Eerdere assessments" className="w-60 shrink-0 overflow-y-auto border-r border-line-subtle bg-panel/60 p-2">
      <ul className="space-y-1">
        {items.map((item) => {
          const active = item.id === selectedId;
          const score = item.summary.score;
          return (
            <li key={item.id}>
              <button
                type="button"
                aria-current={active ? 'true' : undefined}
                onClick={() => onSelect(item.id)}
                className={cx(
                  'flex w-full items-center gap-3 rounded-md px-2.5 py-2 text-left transition',
                  active ? 'bg-raised' : 'hover:bg-raised/60',
                )}
              >
                <span className={cx('w-11 text-lg font-semibold tabular-nums', scoreClass(score))}>
                  {score === null ? '–' : `${score}%`}
                </span>
                <span className="min-w-0 flex-1">
                  <span className="block truncate text-xs font-medium text-fg">{shortDate.format(new Date(item.startedAt))}</span>
                  <span className="block truncate text-meta text-subtle">
                    {item.summary.counts.Fail} niet in orde · {item.summary.counts.Warning} aandacht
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
}: {
  tenant: Tenant;
  assessment: Assessment;
  initialStatus?: FindingStatus[];
  initialCategory?: string;
  initialFinding?: string;
}) {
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
  const needle = search.trim().toLowerCase();
  const visible = useMemo(
    () =>
      assessment.findings.filter(
        (f) =>
          (statusFilter.length === 0 || statusFilter.includes(f.status)) &&
          (!category || f.category === category) &&
          (!needle || `${f.id} ${f.title} ${f.detail ?? ''} ${f.affectedObjects.join(' ')}`.toLowerCase().includes(needle)),
      ),
    [assessment.findings, statusFilter, category, needle],
  );
  const top = useMemo(
    () =>
      assessment.findings
        .filter((f) => (f.status === 'Fail' || f.status === 'Warning') && f.severity !== 'Info')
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
  const download = (format: AssessmentReportFormat) => {
    setDownloadError(null);
    api.downloadAssessment(tenant.id, assessment.id, format).catch((error: unknown) => {
      setDownloadError(error instanceof Error ? error.message : 'Downloaden is mislukt.');
    });
  };

  return (
    <div className="space-y-6 px-6 py-5">
      <div className="flex flex-wrap items-start gap-4">
        <div className="mr-auto min-w-0">
          <h2 className="text-sm font-semibold text-fg">Assessment van {dateTime.format(new Date(assessment.startedAt))}</h2>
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
        <div className="flex items-center gap-1.5" role="group" aria-label="Rapport downloaden">
          {(
            [
              ['html', 'HTML-rapport'],
              ['xlsx', 'Excel'],
              ['json', 'JSON'],
            ] as [AssessmentReportFormat, string][]
          ).map(([format, label]) => (
            <button key={format} type="button" onClick={() => download(format)} className={buttonClass.secondary}>
              <Download className="size-3.5" aria-hidden="true" />
              {label}
            </button>
          ))}
        </div>
      </div>
      {downloadError && (
        <p role="alert" className="text-xs text-risk-destructive">
          {downloadError}
        </p>
      )}

      {/* Scores */}
      <div className="grid grid-cols-[repeat(auto-fill,minmax(10.5rem,1fr))] gap-3">
        <div className="flex items-center gap-3 rounded-lg border border-line bg-canvas p-3.5">
          <ScoreRing score={assessment.summary.score} tone={scoreTone(assessment.summary.score)} size={64} label="Totaalscore" />
          <div className="min-w-0">
            <div className="text-meta text-muted">Totaalscore</div>
            {assessment.comparison?.previousScore != null && assessment.summary.score !== null && (
              <div className="mt-0.5 text-meta text-muted">
                vorige keer {assessment.comparison.previousScore}% (
                {assessment.summary.score - assessment.comparison.previousScore >= 0 ? '+' : ''}
                {assessment.summary.score - assessment.comparison.previousScore})
              </div>
            )}
          </div>
        </div>
        {assessment.summary.categories.map((category) => (
          <div key={category.key} className="rounded-lg border border-line bg-canvas p-3.5">
            <div className={cx('truncate text-meta', category.score === null ? 'text-subtle' : 'text-muted')}>{category.name}</div>
            <div className={cx('text-xl font-semibold tabular-nums', category.score === null ? 'text-subtle' : 'text-fg')}>
              {category.score === null ? '–' : `${category.score}%`}
            </div>
            <div className="mt-1.5 h-1.5 overflow-hidden rounded-full bg-raised-2">
              <div className={cx('grow-x h-full', scoreBar(category.score))} style={{ width: `${category.score ?? 0}%` }} />
            </div>
            <div className="mt-1.5 text-meta text-subtle">
              {category.score === null
                ? 'Niet van toepassing'
                : `${category.counts.Fail} niet in orde · ${category.counts.Warning} aandacht`}
            </div>
          </div>
        ))}
      </div>

      {assessment.comparison && <Comparison comparison={assessment.comparison} onShow={showFinding} />}

      {/* Top risks */}
      <div>
        <h3 className="eyebrow mb-2">Top 10 risico&apos;s</h3>
        {top.length === 0 ? (
          <p className="text-xs text-muted">Geen openstaande risico&apos;s gevonden.</p>
        ) : (
          <ol className="divide-y divide-raised overflow-hidden rounded-lg border border-line bg-canvas">
            {top.map((finding, index) => (
              <li key={finding.id}>
                <button
                  type="button"
                  onClick={() => showFinding(finding.id)}
                  className="flex w-full items-center gap-3 px-3 py-2 text-left text-body transition hover:bg-raised"
                >
                  <span className="w-5 text-right text-xs text-subtle tabular-nums">{index + 1}</span>
                  <SeverityBadge severity={finding.severity} />
                  <StatusLabel status={finding.status} compact />
                  <span className="min-w-0 flex-1 truncate text-fg">{finding.title}</span>
                  <span className="hidden max-w-[40%] truncate text-xs text-muted lg:block">{finding.detail}</span>
                </button>
              </li>
            ))}
          </ol>
        )}
      </div>

      {/* All findings */}
      <div ref={findingsRef} className="scroll-mt-4">
        <div className="mb-2 flex flex-wrap items-center gap-2">
          <h3 className="eyebrow mr-2">Bevindingen</h3>
          {STATUS_ORDER.map((status) => {
            const active = statusFilter.includes(status);
            const meta = STATUSES[status];
            return (
              <button
                key={status}
                type="button"
                aria-pressed={active}
                onClick={() => setStatusFilter((current) => (active ? current.filter((s) => s !== status) : [...current, status]))}
                className={cx(
                  'flex h-7 items-center gap-1.5 rounded-full border px-2.5 text-xs transition',
                  active ? 'border-accent/60 bg-raised text-fg' : 'border-line text-muted hover:bg-raised/60',
                )}
              >
                <meta.icon className={cx('size-3.5', meta.className)} aria-hidden="true" />
                {meta.label}
                <span className="text-subtle tabular-nums">{counts[status]}</span>
              </button>
            );
          })}
          {category && (
            <button
              type="button"
              onClick={() => setCategory(null)}
              aria-label={`Filter op categorie ${category} weghalen`}
              className="flex h-7 items-center gap-1.5 rounded-full border border-accent/60 bg-raised px-2.5 text-xs text-fg transition hover:bg-raised-2"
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
                <h4 className="mb-1.5 text-body font-semibold text-fg-2">{category.name}</h4>
                <ul className="divide-y divide-raised overflow-hidden rounded-lg border border-line bg-canvas">
                  {findings.map((finding) => (
                    <FindingRow key={finding.id} finding={finding} open={openIds.has(finding.id)} onToggle={() => toggle(finding.id)} />
                  ))}
                </ul>
              </div>
            ))
        )}
      </div>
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
      <h3 className="eyebrow mb-2">
        Sinds het vorige assessment <span className="font-normal normal-case">({dateTime.format(new Date(comparison.previousAt))})</span>
      </h3>
      <div className="grid gap-3 md:grid-cols-3">
        {parts.map((part) => {
          const items: ComparisonItem[] = comparison[part.key];
          return (
            <div key={part.key} className="rounded-lg border border-line bg-canvas p-3">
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

function FindingRow({ finding, open, onToggle }: { finding: Finding; open: boolean; onToggle: () => void }) {
  const [showAll, setShowAll] = useState(false);
  const objects = showAll ? finding.affectedObjects : finding.affectedObjects.slice(0, OBJECT_PAGE);
  const hidden = finding.affectedCount - objects.length;
  return (
    <li id={`finding-${finding.id}`}>
      <button
        type="button"
        aria-expanded={open}
        onClick={onToggle}
        className={cx('flex w-full items-center gap-3 px-3 py-2 text-left text-body transition', open ? 'bg-raised' : 'hover:bg-raised/60')}
      >
        {open ? (
          <ChevronDown className="size-3.5 shrink-0 text-subtle" aria-hidden="true" />
        ) : (
          <ChevronRight className="size-3.5 shrink-0 text-subtle" aria-hidden="true" />
        )}
        <span className="w-14 shrink-0 font-mono text-meta text-subtle">{finding.id}</span>
        <SeverityBadge severity={finding.severity} />
        <span className="min-w-0 flex-1 truncate text-fg">{finding.title}</span>
        {finding.affectedCount > 0 && <span className="shrink-0 text-xs text-subtle tabular-nums">{finding.affectedCount}</span>}
        <StatusLabel status={finding.status} />
      </button>
      {open && (
        <div className="space-y-2.5 border-t border-raised bg-panel/50 px-10 py-3 text-xs leading-relaxed">
          {finding.detail && <p className="text-fg-2">{finding.detail}</p>}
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
    <span className={cx('flex shrink-0 items-center gap-1 text-xs', meta.className, !compact && 'w-36 justify-end')}>
      <Icon className="size-3.5 shrink-0" aria-hidden="true" />
      {meta.label}
    </span>
  );
}
