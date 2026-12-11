import { useEffect, useMemo, useRef, useState } from 'react';
import {
  Ban,
  ChevronDown,
  ChevronUp,
  CircleCheck,
  CircleX,
  Columns3,
  Copy,
  Eye,
  FileDown,
  KeyRound,
  Download,
  Filter,
  FlaskConical,
  ListChecks,
  LoaderCircle,
  OctagonX,
  Square,
  Table2,
  Terminal,
  TriangleAlert,
  type LucideIcon,
} from 'lucide-react';
import { api } from '../api';
import type {
  ChangeStatus,
  ChangeSummary,
  ExportFormat,
  LogEntry,
  Row,
  RunChange,
  RunRecord,
  RunSecret,
  RunStatus,
  Tenant,
} from '../types';
import type { RunView } from '../lib/useRun';
import { useLocalStorage } from '../lib/useLocalStorage';
import { cx, formatDuration, formatTime } from '../lib/util';
import { ChangeStatusBadge, TenantChip, WhatIfBadge } from './Badges';
import { DataTable } from './DataTable';
import { EmptyState } from './EmptyState';
import { TableSkeleton } from './Table';
import { Banner, buttonClass } from './ui';

export type ResultTab = 'result' | 'changes' | 'log';

interface Props {
  run: RunView | null;
  tenant: Tenant;
  tab: ResultTab;
  onTabChange: (tab: ResultTab) => void;
  height: number;
  collapsed: boolean;
  onToggleCollapsed: () => void;
  onCancel: () => void;
  /** Opens a user from the result table in Gebruiker 360°. */
  onOpenUser?: (upn: string) => void;
  /** Opens an action with values filled in, for the next step a workflow left open. */
  onOpenAction?: (actionId: string, values: Record<string, unknown>) => void;
}

const EXPORTS: { format: ExportFormat; label: string }[] = [
  { format: 'csv', label: 'CSV' },
  { format: 'xlsx', label: 'Excel' },
  { format: 'json', label: 'JSON' },
];

const isColumnChoice = (value: unknown): value is Record<string, string[]> =>
  typeof value === 'object' &&
  value !== null &&
  !Array.isArray(value) &&
  Object.values(value).every((list) => Array.isArray(list) && list.every((item) => typeof item === 'string'));

export function ResultPanel({
  run,
  tenant,
  tab,
  onTabChange,
  height,
  collapsed,
  onToggleCollapsed,
  onCancel,
  onOpenUser,
  onOpenAction,
}: Props) {
  const [filter, setFilter] = useState('');
  const [exporting, setExporting] = useState<ExportFormat | null>(null);
  const [exportError, setExportError] = useState<string | null>(null);
  // Chosen columns per action, kept between runs.
  const [columnChoice, setColumnChoice] = useLocalStorage<Record<string, string[]>>('jorshell.columns', {}, isColumnChoice);

  const runId = run?.record.runId;
  useEffect(() => {
    setFilter('');
    setExportError(null);
  }, [runId]);

  const record = run?.record ?? null;
  const allColumns = useMemo(() => run?.result?.columns ?? [], [run?.result]);
  const defaultColumns = useMemo(() => {
    const preferred = (record?.defaultColumns ?? []).filter((c) => allColumns.includes(c));
    return preferred.length > 0 ? preferred : allColumns;
  }, [record?.defaultColumns, allColumns]);
  const chosen = record ? columnChoice[record.action] : undefined;
  const visibleColumns = useMemo(() => {
    const picked = (chosen ?? []).filter((c) => allColumns.includes(c));
    return picked.length > 0 ? allColumns.filter((c) => picked.includes(c)) : defaultColumns;
  }, [chosen, allColumns, defaultColumns]);

  const setColumns = (columns: string[] | null) => {
    if (!record) return;
    setColumnChoice((current) => {
      const next = { ...current };
      if (columns === null) {
        delete next[record.action];
      } else {
        next[record.action] = columns;
      }
      return next;
    });
  };

  const selectTab = (next: ResultTab) => {
    onTabChange(next);
    if (collapsed) {
      onToggleCollapsed();
    }
  };

  const exportAs = (format: ExportFormat) => {
    if (!record || exporting) return;
    setExporting(format);
    setExportError(null);
    api
      .exportRun(record.tenant, record.runId, format)
      .catch((error: unknown) => setExportError(error instanceof Error ? error.message : 'Exporteren is mislukt.'))
      .finally(() => setExporting(null));
  };

  const canExport = record?.status === 'success';
  const rows = run?.result?.rows ?? [];
  const changes = useMemo(
    () =>
      (run?.events ?? []).flatMap((entry) => (entry.change ? [{ seq: entry.seq, timestamp: entry.timestamp, change: entry.change }] : [])),
    [run?.events],
  );
  const showChanges = record !== null && record.risk !== 'read';

  return (
    <section
      aria-label="Resultaat en log"
      style={collapsed ? undefined : { height }}
      className={cx(
        'panel-enter @container flex flex-col border-t border-line/60 bg-panel',
        collapsed ? 'h-10 shrink-0' : 'min-h-30 shrink',
      )}
    >
      <div className="flex h-10 shrink-0 items-center gap-1 border-b border-line/60 px-2">
        <div role="tablist" aria-label="Resultaatweergave" className="flex shrink-0 items-center gap-1">
          <TabButton
            icon={Table2}
            label="Resultaat"
            count={record?.rowCount ?? undefined}
            active={tab === 'result'}
            onClick={() => selectTab('result')}
          />
          {showChanges && (
            <TabButton
              icon={ListChecks}
              label="Wijzigingen"
              count={changes.length}
              active={tab === 'changes'}
              onClick={() => selectTab('changes')}
            />
          )}
          <TabButton icon={Terminal} label="Log" count={run?.events.length} active={tab === 'log'} onClick={() => selectTab('log')} />
        </div>

        {run && <RunStatusLine run={run} tenant={tenant} />}

        {record?.status === 'running' && record.active && (
          <button
            type="button"
            onClick={onCancel}
            disabled={run?.cancelling}
            className="ml-2 flex h-7 shrink-0 items-center gap-1.5 rounded-md border border-risk-destructive/50 px-2.5 text-xs font-medium text-risk-destructive transition enabled:hover:bg-risk-destructive/10 disabled:opacity-60"
          >
            {run?.cancelling ? (
              <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
            ) : (
              <Square className="size-3.5" aria-hidden="true" />
            )}
            {run?.cancelling ? 'Stoppen…' : 'Stoppen'}
          </button>
        )}

        <div className="flex-1" />

        {exportError && (
          <span role="alert" className="mr-2 max-w-72 truncate text-xs text-risk-destructive" title={exportError}>
            {exportError}
          </span>
        )}

        {!collapsed && tab === 'result' && rows.length > 0 && (
          <>
            <ColumnPicker
              columns={allColumns}
              visible={visibleColumns}
              onChange={(columns) => setColumns(columns)}
              onReset={() => setColumns(null)}
            />
            <div className="relative mr-1 w-36 shrink-0 @5xl:w-52">
              <Filter className="pointer-events-none absolute top-1/2 left-2 size-3.5 -translate-y-1/2 text-subtle" aria-hidden="true" />
              <input
                type="search"
                value={filter}
                onChange={(event) => setFilter(event.target.value)}
                placeholder="Filter rijen"
                aria-label="Filter resultaatrijen"
                className="h-7 w-full rounded-md border border-line-input bg-canvas pr-2 pl-7 text-xs text-fg placeholder:text-subtle focus:border-accent/70 focus:outline-none"
              />
            </div>
          </>
        )}

        {EXPORTS.map(({ format, label }) => (
          <button
            key={format}
            type="button"
            disabled={!canExport || exporting !== null}
            onClick={() => exportAs(format)}
            title={canExport ? `Alle rijen en kolommen exporteren als ${label}` : 'Exporteren kan na een geslaagde run'}
            className="flex h-7 shrink-0 items-center gap-1 rounded-md px-2 text-xs text-muted transition enabled:hover:bg-raised enabled:hover:text-fg disabled:opacity-40"
          >
            {exporting === format ? (
              <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
            ) : (
              <Download className="size-3.5 @max-5xl:hidden" aria-hidden="true" />
            )}
            {label}
          </button>
        ))}

        <button
          type="button"
          onClick={onToggleCollapsed}
          aria-label={collapsed ? 'Resultaatpaneel uitklappen' : 'Resultaatpaneel inklappen'}
          aria-expanded={!collapsed}
          className="ml-1 shrink-0 rounded-md p-1.5 text-muted transition hover:bg-raised hover:text-fg"
        >
          {collapsed ? <ChevronUp className="size-4" aria-hidden="true" /> : <ChevronDown className="size-4" aria-hidden="true" />}
        </button>
      </div>

      {!collapsed && (
        <div role="tabpanel" className="min-h-0 flex-1 overflow-auto">
          {tab === 'result' ? (
            <>
              {record && <RunOutputs key={record.runId} record={record} />}
              {record && onOpenAction && <FollowUp record={record} rows={rows} onOpenAction={onOpenAction} />}
              <ResultView run={run} columns={visibleColumns} filter={filter} onOpenUser={onOpenUser} />
            </>
          ) : tab === 'changes' && showChanges && run ? (
            <ChangesView run={run} changes={changes} />
          ) : (
            <LogView entries={run?.events ?? []} />
          )}
        </div>
      )}
    </section>
  );
}

function TabButton({
  icon: Icon,
  label,
  count,
  active,
  onClick,
}: {
  icon: LucideIcon;
  label: string;
  count?: number;
  active: boolean;
  onClick: () => void;
}) {
  return (
    <button
      type="button"
      role="tab"
      aria-selected={active}
      title={label}
      onClick={onClick}
      className={cx(
        'relative flex h-8 items-center gap-1.5 rounded-md px-2.5 text-[13px] transition',
        active ? 'bg-raised font-medium text-fg' : 'text-muted hover:text-fg-2',
      )}
    >
      <Icon className={cx('size-4', active ? 'text-accent' : 'text-subtle')} aria-hidden="true" />
      <span className="@max-3xl:sr-only">{label}</span>
      {count !== undefined && count > 0 && (
        <span className="rounded bg-line px-1.5 text-[11px] text-fg-3 tabular-nums">{count.toLocaleString('nl-NL')}</span>
      )}
    </button>
  );
}

const STATUS: Record<RunStatus, { icon: LucideIcon; className: string; label: string }> = {
  running: { icon: LoaderCircle, className: 'animate-spin text-accent', label: 'bezig…' },
  success: { icon: CircleCheck, className: 'text-risk-read', label: 'gereed' },
  failed: { icon: CircleX, className: 'text-risk-destructive', label: 'mislukt' },
  cancelled: { icon: Ban, className: 'text-muted', label: 'gestopt' },
  interrupted: { icon: OctagonX, className: 'text-risk-change', label: 'onderbroken' },
};

export function RunStatusIcon({ status, className }: { status: RunStatus; className?: string }) {
  const { icon: Icon, className: tone } = STATUS[status];
  return <Icon className={cx('size-3.5 shrink-0', tone, className)} aria-hidden="true" />;
}

export function runStatusLabel(status: RunStatus): string {
  return STATUS[status].label;
}

function RunStatusLine({ run, tenant }: { run: RunView; tenant: Tenant }) {
  const { record } = run;
  const running = record.status === 'running';
  const [now, setNow] = useState(() => Date.now());

  useEffect(() => {
    if (!running) return;
    const timer = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(timer);
  }, [running]);

  const elapsed = running ? Math.max(0, now - Date.parse(record.startedAt)) : (record.durationMs ?? 0);
  const label =
    record.status === 'success'
      ? `gereed in ${formatDuration(elapsed)}`
      : running
        ? `bezig… ${Math.floor(elapsed / 1000)} s`
        : runStatusLabel(record.status);

  return (
    <div className="ml-3 flex min-w-0 items-center gap-2 border-l border-line/60 pl-3 text-xs text-muted">
      <RunStatusIcon key={record.status} status={record.status} className={running ? undefined : 'pop'} />
      <span className="truncate text-fg-3">{record.actionName}</span>
      {record.whatIf && <WhatIfBadge />}
      <span className="shrink-0 tabular-nums">{label}</span>
      {record.tenant === tenant.id && <TenantChip tenant={tenant} className="shrink-0 @max-5xl:hidden" />}
      {record.source === 'console' && (
        <span className="shrink-0 rounded border border-line px-1.5 py-px text-[10px] text-muted">console</span>
      )}
    </div>
  );
}

function ColumnPicker({
  columns,
  visible,
  onChange,
  onReset,
}: {
  columns: string[];
  visible: string[];
  onChange: (columns: string[]) => void;
  onReset: () => void;
}) {
  const [open, setOpen] = useState(false);
  const box = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!open) return;
    const onDown = (event: MouseEvent) => {
      if (box.current && !box.current.contains(event.target as Node)) setOpen(false);
    };
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') setOpen(false);
    };
    document.addEventListener('mousedown', onDown);
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('mousedown', onDown);
      document.removeEventListener('keydown', onKey);
    };
  }, [open]);

  const toggle = (column: string) => {
    const next = visible.includes(column) ? visible.filter((c) => c !== column) : [...visible, column];
    if (next.length > 0) onChange(columns.filter((c) => next.includes(c)));
  };

  return (
    <div ref={box} className="relative mr-1 shrink-0">
      <button
        type="button"
        onClick={() => setOpen((value) => !value)}
        aria-expanded={open}
        aria-haspopup="true"
        className="flex h-7 items-center gap-1.5 rounded-md px-2 text-xs text-muted transition hover:bg-raised hover:text-fg"
      >
        <Columns3 className="size-3.5" aria-hidden="true" />
        <span className="@max-4xl:sr-only">Kolommen</span>
        <span className="text-subtle tabular-nums">
          {visible.length}/{columns.length}
        </span>
      </button>
      {open && (
        <div className="pop-in absolute right-0 bottom-full z-30 mb-1 w-64 origin-bottom-right rounded-md border border-line bg-canvas py-1.5 shadow-xl shadow-black/40 [--pop-y:4px]">
          <div className="flex gap-1 border-b border-line/60 px-2 pb-1.5">
            <button type="button" onClick={onReset} className="rounded px-2 py-1 text-xs text-fg-3 hover:bg-raised">
              Standaard
            </button>
            <button type="button" onClick={() => onChange(columns)} className="rounded px-2 py-1 text-xs text-fg-3 hover:bg-raised">
              Alle
            </button>
          </div>
          <ul className="max-h-72 overflow-y-auto pt-1">
            {columns.map((column) => (
              <li key={column}>
                <label className="flex cursor-pointer items-center gap-2 px-3 py-1 text-xs text-fg-2 hover:bg-raised">
                  <input type="checkbox" checked={visible.includes(column)} onChange={() => toggle(column)} className="accent-accent" />
                  <span className="truncate">{column}</span>
                </label>
              </li>
            ))}
          </ul>
        </div>
      )}
    </div>
  );
}

function ResultView({
  run,
  columns,
  filter,
  onOpenUser,
}: {
  run: RunView | null;
  columns: string[];
  filter: string;
  onOpenUser?: (upn: string) => void;
}) {
  if (!run) {
    return (
      <EmptyState icon={Table2} title="Nog geen resultaat">
        Kies een actie, vul de parameters in en klik op Uitvoeren. Het resultaat verschijnt hier als tabel.
      </EmptyState>
    );
  }
  const { record } = run;
  if (record.status === 'running') {
    return (
      <EmptyState icon={LoaderCircle} title="Bezig met uitvoeren…">
        Volg de voortgang live op het tabblad Log.
      </EmptyState>
    );
  }
  if (record.status === 'cancelled') {
    return (
      <EmptyState icon={Ban} title="Run gestopt">
        Deze run is gestopt voordat er een resultaat was.
      </EmptyState>
    );
  }
  const partial = (record.status === 'failed' || record.status === 'interrupted') && (run.result?.rows.length ?? 0) > 0;
  if ((record.status === 'failed' || record.status === 'interrupted') && !partial) {
    return (
      <EmptyState icon={CircleX} title={record.status === 'failed' ? 'Run mislukt' : 'Run onderbroken'}>
        <span className="break-words whitespace-pre-wrap">{record.error ?? 'Onbekende fout.'}</span> Bekijk het tabblad Log voor details.
      </EmptyState>
    );
  }
  if (run.resultError) {
    return (
      <EmptyState icon={TriangleAlert} title="Resultaat niet geladen">
        {run.resultError}
      </EmptyState>
    );
  }
  if (!run.result) {
    return <TableSkeleton columns={['\u00a0', '\u00a0', '\u00a0', '\u00a0']} rows={6} label="Resultaat laden…" />;
  }
  if (run.result.rows.length === 0) {
    return (
      <EmptyState icon={Table2} title="Geen rijen">
        Deze run leverde geen resultaatrijen op. Bekijk het tabblad Log voor details.
      </EmptyState>
    );
  }
  return (
    <>
      {partial && (
        <p role="alert" className="flex items-start gap-2 border-b border-raised px-3 py-2 text-xs text-risk-destructive">
          <CircleX className="mt-px size-3.5 shrink-0" aria-hidden="true" />
          <span className="break-words whitespace-pre-wrap">{record.error ?? 'De run is mislukt.'}</span>
        </p>
      )}
      {record.truncated && (
        <p className="flex items-center gap-2 border-b border-raised px-3 py-2 text-xs text-risk-change">
          <TriangleAlert className="size-3.5 shrink-0" aria-hidden="true" />
          Het resultaat is ingekort tot {run.result.rows.length.toLocaleString('nl-NL')} rijen. Verfijn de parameters voor een volledig
          beeld.
        </p>
      )}
      <DataTable columns={columns} rows={run.result.rows} filter={filter} onOpenUser={onOpenUser} />
    </>
  );
}

const formatSize = (bytes: number) =>
  bytes < 1024 ? `${bytes} B` : bytes < 1024 * 1024 ? `${(bytes / 1024).toFixed(0)} kB` : `${(bytes / 1024 / 1024).toFixed(1)} MB`;

/**
 * What a workflow leaves besides its rows: files to download (the offboarding report) and values
 * it shows once (the temporary password of onboarding). The server forgets those after one fetch.
 */
function RunOutputs({ record }: { record: RunRecord }) {
  const [secrets, setSecrets] = useState<RunSecret[] | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [copied, setCopied] = useState<number | null>(null);
  const files = record.files ?? [];
  const waiting = (record.secrets ?? 0) > 0 && secrets === null;
  if (files.length === 0 && !waiting && secrets === null && !error) {
    return null;
  }

  const reveal = () => {
    setBusy('secrets');
    setError(null);
    api
      .runSecrets(record.tenant, record.runId)
      .then(setSecrets)
      .catch((e: unknown) => setError(e instanceof Error ? e.message : 'Ophalen is mislukt.'))
      .finally(() => setBusy(null));
  };

  const download = (name: string) => {
    setBusy(name);
    setError(null);
    api
      .downloadRunFile(record.tenant, record.runId, name)
      .catch((e: unknown) => setError(e instanceof Error ? e.message : 'Downloaden is mislukt.'))
      .finally(() => setBusy(null));
  };

  const copy = (index: number, value: string) => {
    navigator.clipboard
      .writeText(value)
      .then(() => {
        setCopied(index);
        window.setTimeout(() => setCopied((c) => (c === index ? null : c)), 2000);
      })
      .catch(() => setError('Kopiëren lukte niet; selecteer de tekst en kopieer hem zelf.'));
  };

  return (
    <div className="space-y-2 border-b border-raised px-3 py-2.5">
      {waiting && (
        <div className="flex flex-wrap items-center gap-3 rounded-md border border-risk-change/45 bg-risk-change/8 px-3 py-2 text-xs text-fg-2">
          <KeyRound className="size-4 shrink-0 text-risk-change" aria-hidden="true" />
          <span className="flex-1">
            Deze run heeft inloggegevens klaargezet. Ze worden <strong>één keer</strong> getoond en niet bewaard.
          </span>
          <button
            type="button"
            onClick={reveal}
            disabled={busy !== null}
            className="flex h-7 items-center gap-1.5 rounded-md bg-accent px-2.5 text-xs font-medium text-on-accent transition enabled:hover:brightness-110 disabled:opacity-60"
          >
            {busy === 'secrets' ? (
              <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
            ) : (
              <Eye className="size-3.5" aria-hidden="true" />
            )}
            Inloggegevens tonen
          </button>
        </div>
      )}
      {secrets && (
        <div className="rounded-md border border-risk-change/45 bg-risk-change/8 px-3 py-2 text-xs text-fg-2">
          <p className="mb-2 flex items-center gap-2">
            <KeyRound className="size-4 shrink-0 text-risk-change" aria-hidden="true" />
            Geef dit veilig door. JorShell heeft het nu vergeten: na verversen is het weg.
          </p>
          {secrets.length === 0 && <p className="text-muted">Er waren geen gegevens meer.</p>}
          <dl className="grid grid-cols-[auto_1fr_auto] items-center gap-x-3 gap-y-1.5">
            {secrets.map((secret, index) => (
              <div key={`${secret.target}-${secret.name}`} className="contents">
                <dt className="text-muted">
                  {secret.name} <span className="text-subtle">voor</span> <span className="font-mono text-fg-3">{secret.target}</span>
                </dt>
                <dd className="font-mono text-sm text-fg select-all">{secret.value}</dd>
                <button
                  type="button"
                  onClick={() => copy(index, secret.value)}
                  className="flex h-7 items-center gap-1 rounded-md px-2 text-muted transition hover:bg-raised hover:text-fg"
                  aria-label={`${secret.name} kopiëren`}
                >
                  {copied === index ? (
                    <CircleCheck className="size-3.5 text-risk-read" aria-hidden="true" />
                  ) : (
                    <Copy className="size-3.5" aria-hidden="true" />
                  )}
                  {copied === index ? 'Gekopieerd' : 'Kopiëren'}
                </button>
              </div>
            ))}
          </dl>
        </div>
      )}
      {files.length > 0 && (
        <div className="flex flex-wrap items-center gap-2 text-xs">
          <span className="text-subtle">Bestanden van deze run:</span>
          {files.map((file) => (
            <button
              key={file.name}
              type="button"
              onClick={() => download(file.name)}
              disabled={busy !== null}
              className="flex h-7 items-center gap-1.5 rounded-md border border-line px-2.5 text-fg-3 transition enabled:hover:border-accent/60 enabled:hover:text-fg disabled:opacity-60"
            >
              {busy === file.name ? (
                <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
              ) : (
                <FileDown className="size-3.5" aria-hidden="true" />
              )}
              {file.name}
              <span className="text-subtle tabular-nums">{formatSize(file.size)}</span>
            </button>
          ))}
        </div>
      )}
      {error && (
        <p role="alert" className="text-xs text-risk-destructive">
          {error}
        </p>
      )}
    </div>
  );
}

/** An onboarding whose mailbox was not there yet: a button that opens 'Onboarding afronden' for that account. */
function FollowUp({
  record,
  rows,
  onOpenAction,
}: {
  record: RunRecord;
  rows: Row[];
  onOpenAction: (actionId: string, values: Record<string, unknown>) => void;
}) {
  if (record.action !== 'workflow.onboarding' || record.whatIf || record.status !== 'success') return null;
  const waiting = rows.some((row) => row.Onderdeel === 'Wachten op mailbox' && String(row.Details ?? '').includes('Onboarding afronden'));
  // The first step of the onboarding names the account: "UPN jan@contoso.nl, profiel ...".
  const upn = /^UPN (\S+?),/.exec(String(rows[0]?.Details ?? ''))?.[1];
  if (!waiting || !upn) return null;
  return (
    <div className="border-b border-raised px-3 py-2.5">
      <Banner
        tone="info"
        action={
          <button
            type="button"
            onClick={() => onOpenAction('workflow.onboarding.complete', { User: upn, RoleTemplate: record.parameters.RoleTemplate })}
            className={buttonClass.secondary}
          >
            Onboarding afronden
          </button>
        }
      >
        De mailbox van {upn} was er nog niet. Distributielijsten en gedeelde mailboxen volgen met Onboarding afronden.
      </Banner>
    </div>
  );
}

const LEVEL_CLASS: Record<LogEntry['level'], string> = {
  Info: 'text-muted',
  Warn: 'text-risk-change',
  Error: 'text-risk-destructive',
};

function LogView({ entries }: { entries: LogEntry[] }) {
  const endRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    endRef.current?.scrollIntoView({ block: 'end' });
  }, [entries.length]);

  if (entries.length === 0) {
    return (
      <EmptyState icon={Terminal} title="Nog geen logregels">
        Tijdens een run verschijnt de log hier live.
      </EmptyState>
    );
  }

  return (
    <div className="px-4 py-2 font-mono text-xs leading-6" aria-live="polite">
      {entries.map((entry, index) => (
        <div key={index} className="flex gap-3">
          <span className="shrink-0 text-subtle tabular-nums">{formatTime(entry.timestamp)}</span>
          <span className={cx('w-12 shrink-0 font-semibold', LEVEL_CLASS[entry.level])}>{entry.level.toUpperCase()}</span>
          <span className="whitespace-pre-wrap text-fg-2">{entry.message}</span>
        </div>
      ))}
      <div ref={endRef} />
    </div>
  );
}

const SUMMARY_ORDER: ChangeStatus[] = ['planned', 'done', 'skipped', 'failed', 'declined'];
const SUMMARY_WORD: Record<ChangeStatus, string> = {
  planned: 'gepland',
  done: 'uitgevoerd',
  skipped: 'overgeslagen',
  failed: 'mislukt',
  declined: 'niet uitgevoerd',
};

function summarize(changes: ChangeSummary | null): string {
  if (!changes) return '';
  return SUMMARY_ORDER.filter((status) => (changes[status] ?? 0) > 0)
    .map((status) => `${changes[status]} ${SUMMARY_WORD[status]}`)
    .join(' · ');
}

/** The changes of a preview or an execution, one line per Invoke-JorChange. */
function ChangesView({ run, changes }: { run: RunView; changes: { seq: number; timestamp: string; change: RunChange }[] }) {
  const { record } = run;
  const preview = record.whatIf;
  const summary = summarize(record.changes);
  return (
    <div className="flex min-h-full flex-col">
      <div
        className={cx(
          'flex items-start gap-2 border-b px-4 py-2 text-xs leading-relaxed',
          preview ? 'border-preview/25 bg-preview/6 text-fg-2' : 'border-raised text-fg-3',
        )}
      >
        {preview ? (
          <FlaskConical className="mt-px size-4 shrink-0 text-preview" aria-hidden="true" />
        ) : (
          <ListChecks className="mt-px size-4 shrink-0 text-muted" aria-hidden="true" />
        )}
        <span>
          {preview
            ? record.status === 'running'
              ? 'Preview loopt: JorShell plant de wijzigingen en wijzigt nog niets.'
              : `Preview: er is niets gewijzigd. ${changes.length === 0 ? 'Er zijn geen wijzigingen nodig.' : 'Dit zou er gebeuren bij Uitvoeren.'}`
            : record.previewRunId
              ? `Uitgevoerd op basis van preview ${record.previewRunId}. Alleen wijzigingen uit die preview zijn uitgevoerd.`
              : 'Uitgevoerd vanuit de console.'}
          {summary && <span className="ml-1 font-medium text-fg">{summary}</span>}
        </span>
      </div>
      {changes.length === 0 ? (
        <EmptyState icon={ListChecks} title={record.status === 'running' ? 'Nog geen wijzigingen' : 'Geen wijzigingen'}>
          {record.status === 'running'
            ? 'Wijzigingen verschijnen hier zodra de actie ze plant of uitvoert.'
            : 'Deze run plande of voerde geen wijzigingen uit. Bekijk het tabblad Resultaat of Log voor details.'}
        </EmptyState>
      ) : (
        <table className="w-full border-collapse text-left text-xs">
          <thead className="sticky top-0 bg-panel text-muted">
            <tr className="border-b border-raised">
              <th scope="col" className="w-36 px-4 py-2 font-medium">
                Status
              </th>
              <th scope="col" className="px-3 py-2 font-medium">
                Wijziging
              </th>
              <th scope="col" className="px-3 py-2 font-medium">
                Doel
              </th>
              <th scope="col" className="w-20 px-3 py-2 text-right font-medium">
                Tijd
              </th>
            </tr>
          </thead>
          <tbody>
            {changes.map(({ seq, timestamp, change }) => (
              <tr key={seq} className="border-b border-raised/70 align-top">
                <td className="px-4 py-1.5">
                  <ChangeStatusBadge status={change.status} />
                </td>
                <td className="px-3 py-1.5 text-fg-2">
                  {change.operation}
                  {change.error && <p className="mt-0.5 break-words text-risk-destructive">{change.error}</p>}
                </td>
                <td className="px-3 py-1.5 font-mono break-all text-fg">{change.target}</td>
                <td className="px-3 py-1.5 text-right text-subtle tabular-nums">{formatTime(timestamp)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </div>
  );
}
