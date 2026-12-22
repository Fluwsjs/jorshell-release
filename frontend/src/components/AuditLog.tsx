import { Fragment, useEffect, useState } from 'react';
import {
  Ban,
  ChevronRight,
  CircleCheck,
  CircleX,
  RefreshCw,
  ScrollText,
  Search,
  ShieldX,
  TriangleAlert,
  type LucideIcon,
} from 'lucide-react';
import { buttonClass, fieldClass, PageHeader } from './ui';
import { personName } from '../lib/util';
import { api } from '../api';
import type { ActionManifest, AuditEntry, AuditKind, AuditPage, AuditResult, ChangeStatus, Tenant } from '../types';
import { cx, formatDuration } from '../lib/util';
import { RiskBadge, TenantChip, WhatIfBadge } from './Badges';
import { EmptyState } from './EmptyState';
import { ErrorState, moveRowFocus, tableClass, TableSkeleton } from './Table';

const COLUMNS = ['', 'Tijd', 'Tenant', 'Actie', 'Soort', 'Resultaat', 'Duur', 'Door', 'Detail'];

interface Props {
  tenants: Tenant[];
  activeTenant: Tenant;
  actions: ActionManifest[];
  /** Changes whenever a run finishes in this page: the log reloads. */
  refreshKey: number;
  /** Opens the log filtered on this kind of entry. */
  initialKind?: AuditKind;
}

type Period = '24h' | '7d' | '30d' | 'all';

const PERIODS: { value: Period; label: string; hours: number | null }[] = [
  { value: '24h', label: 'Laatste 24 uur', hours: 24 },
  { value: '7d', label: 'Laatste 7 dagen', hours: 24 * 7 },
  { value: '30d', label: 'Laatste 30 dagen', hours: 24 * 30 },
  { value: 'all', label: 'Alles', hours: null },
];

const KINDS: { value: AuditKind; label: string }[] = [
  { value: 'Read', label: 'Lezen' },
  { value: 'Preview', label: 'Preview' },
  { value: 'Change', label: 'Wijziging' },
  { value: 'Admin', label: 'Beheer van JorShell' },
];

export const RESULTS: Record<AuditResult, { label: string; icon: LucideIcon; className: string }> = {
  Success: { label: 'Geslaagd', icon: CircleCheck, className: 'text-risk-read' },
  Failed: { label: 'Mislukt', icon: CircleX, className: 'text-risk-destructive' },
  Cancelled: { label: 'Gestopt', icon: Ban, className: 'text-muted' },
  Blocked: { label: 'Geweigerd', icon: ShieldX, className: 'text-risk-change' },
};

/** Names for JorShell's own audit records (tenant profiles, sign-ins, exports). */
const ADMIN_ACTIONS: Record<string, string> = {
  'jorshell.tenant.add': 'Tenant toegevoegd',
  'jorshell.tenant.update': 'Tenant gewijzigd',
  'jorshell.tenant.remove': 'Tenant verwijderd',
  'jorshell.tenant.test': 'Verbindingstest',
  'jorshell.tenant.discover': 'Tenant opgezocht via aanmelding',
  'jorshell.session.signin': 'Aangemeld',
  'jorshell.session.signout': 'Afgemeld',
  'jorshell.run.export': 'Resultaat geëxporteerd',
  'jorshell.run.secret': 'Inloggegevens eenmalig getoond',
  'jorshell.run.file': 'Bestand van run gedownload',
  'jorshell.roletemplates.update': 'Functieprofielen opgeslagen',
  'jorshell.retention.cleanup': 'Oude runs opgeruimd',
  'jorshell.assessment.export': 'Assessmentrapport gedownload',
  'jorshell.users.view': 'Gebruiker 360° bekeken',
  'jorshell.packages.remove': 'Pakket verwijderd',
  'jorshell.update.channel': 'Updatekanaal gewijzigd',
  'jorshell.update.install': 'Update geïnstalleerd',
  'jorshell.dossier.create': 'On- of offboarding gepland',
  'jorshell.dossier.update': 'On- of offboarding gewijzigd',
  'jorshell.dossier.remove': 'On- of offboarding verwijderd',
  'jorshell.case.create': 'Dossier aangemaakt',
  'jorshell.case.update': 'Dossier gewijzigd',
  'jorshell.case.note': 'Notitie bij dossier',
  'jorshell.case.link': 'Gekoppeld aan dossier',
};

const CHANGE_WORDS: [ChangeStatus, string][] = [
  ['planned', 'gepland'],
  ['done', 'uitgevoerd'],
  ['skipped', 'overgeslagen'],
  ['failed', 'mislukt'],
  ['declined', 'niet uitgevoerd'],
];

const dateTime = new Intl.DateTimeFormat('nl-NL', { dateStyle: 'short', timeStyle: 'medium' });

type Load = { kind: 'loading' } | { kind: 'error'; message: string } | { kind: 'ready'; page: AuditPage };

/** The audit log of every tenant: who did what, where, with which result. Newest first. */
export function AuditLog({ tenants, activeTenant, actions, refreshKey, initialKind }: Props) {
  const [tenantId, setTenantId] = useState<string>(activeTenant.id);
  const [period, setPeriod] = useState<Period>('7d');
  const [kind, setKind] = useState<AuditKind | 'all'>(initialKind ?? 'all');
  const [result, setResult] = useState<AuditResult | 'all'>('all');
  const [searchText, setSearchText] = useState('');
  const [search, setSearch] = useState('');
  const [load, setLoad] = useState<Load>({ kind: 'loading' });
  const [reloadCount, setReloadCount] = useState(0);
  const [reloading, setReloading] = useState(false);
  const [openKey, setOpenKey] = useState<string | null>(null);

  // Search while typing, without a request per key press.
  useEffect(() => {
    const timer = window.setTimeout(() => setSearch(searchText.trim()), 300);
    return () => window.clearTimeout(timer);
  }, [searchText]);

  useEffect(() => {
    let cancelled = false;
    setReloading(true);
    const hours = PERIODS.find((p) => p.value === period)?.hours ?? null;
    api
      .audit({
        tenant: tenantId === 'all' ? undefined : tenantId,
        kind: kind === 'all' ? undefined : [kind],
        result: result === 'all' ? undefined : [result],
        search: search || undefined,
        from: hours === null ? undefined : new Date(Date.now() - hours * 3_600_000).toISOString(),
        limit: 500,
      })
      .then((page) => {
        if (!cancelled) setLoad({ kind: 'ready', page });
      })
      .catch((error: unknown) => {
        if (!cancelled) setLoad({ kind: 'error', message: error instanceof Error ? error.message : 'Laden is mislukt.' });
      })
      .finally(() => {
        if (!cancelled) setReloading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [tenantId, period, kind, result, search, refreshKey, reloadCount]);

  const actionName = (entry: AuditEntry) => actions.find((a) => a.id === entry.action)?.name ?? ADMIN_ACTIONS[entry.action] ?? entry.action;
  const tenantOf = (id: string | null) => (id ? tenants.find((t) => t.id === id) : undefined);

  // Back to the defaults: this tenant, last 7 days, everything.
  const filtered = tenantId !== activeTenant.id || period !== '7d' || kind !== 'all' || result !== 'all' || searchText !== '';
  const resetFilters = () => {
    setTenantId(activeTenant.id);
    setPeriod('7d');
    setKind('all');
    setResult('all');
    setSearchText('');
  };

  const selectClass = cx(fieldClass, 'px-2 text-fg-2');

  return (
    <section aria-label="Auditlog" className="flex min-w-0 flex-1 flex-col">
      <PageHeader
        title="Auditlog"
        description="Elke run, preview, weigering en beheeractie, met wie en waar · zonder geheimen"
        actions={
          <button type="button" onClick={() => setReloadCount((count) => count + 1)} disabled={reloading} className={buttonClass.secondary}>
            <RefreshCw className={cx('size-3.5', reloading && 'animate-spin')} aria-hidden="true" />
            Vernieuwen
          </button>
        }
      >
        <div className="flex flex-wrap items-center gap-2">
          <select aria-label="Tenant" value={tenantId} onChange={(event) => setTenantId(event.target.value)} className={selectClass}>
            <option value="all">Alle tenants</option>
            {tenants.map((t) => (
              <option key={t.id} value={t.id}>
                {t.displayName}
              </option>
            ))}
          </select>
          <select aria-label="Periode" value={period} onChange={(event) => setPeriod(event.target.value as Period)} className={selectClass}>
            {PERIODS.map((p) => (
              <option key={p.value} value={p.value}>
                {p.label}
              </option>
            ))}
          </select>
          <select
            aria-label="Soort"
            value={kind}
            onChange={(event) => setKind(event.target.value as AuditKind | 'all')}
            className={selectClass}
          >
            <option value="all">Alle soorten</option>
            {KINDS.map((k) => (
              <option key={k.value} value={k.value}>
                {k.label}
              </option>
            ))}
          </select>
          <select
            aria-label="Resultaat"
            value={result}
            onChange={(event) => setResult(event.target.value as AuditResult | 'all')}
            className={selectClass}
          >
            <option value="all">Alle resultaten</option>
            {(Object.keys(RESULTS) as AuditResult[]).map((r) => (
              <option key={r} value={r}>
                {RESULTS[r].label}
              </option>
            ))}
          </select>
          <div className="relative min-w-52 flex-1">
            <Search className="pointer-events-none absolute top-1/2 left-2 size-3.5 -translate-y-1/2 text-subtle" aria-hidden="true" />
            <input
              type="search"
              value={searchText}
              onChange={(event) => setSearchText(event.target.value)}
              placeholder="Zoek op actie, gebruiker, computer, run-id of detail"
              aria-label="Zoeken in het auditlog"
              className={cx(fieldClass, 'w-full pr-2 pl-7')}
            />
          </div>
        </div>
      </PageHeader>

      <div className="min-h-0 flex-1 overflow-auto">
        {load.kind === 'loading' ? (
          <TableSkeleton columns={COLUMNS} label="Auditlog laden…" />
        ) : load.kind === 'error' ? (
          <ErrorState title="Auditlog niet geladen" message={load.message} onRetry={() => setReloadCount((count) => count + 1)} />
        ) : load.page.entries.length === 0 ? (
          <EmptyState
            icon={ScrollText}
            title="Geen records"
            action={
              filtered && (
                <button type="button" onClick={resetFilters} className={buttonClass.secondary}>
                  Filters wissen
                </button>
              )
            }
          >
            Er zijn geen auditrecords die bij deze filters passen.
          </EmptyState>
        ) : (
          <>
            {load.page.truncated && (
              <p className="flex items-center gap-2 border-b border-line-subtle px-5 py-2 text-xs text-risk-change">
                <TriangleAlert className="size-3.5 shrink-0" aria-hidden="true" />
                De nieuwste {load.page.entries.length.toLocaleString('nl-NL')} van {load.page.total.toLocaleString('nl-NL')} records.
                Verfijn de filters om oudere te zien.
              </p>
            )}
            {/* oxlint-disable-next-line jsx-a11y/no-noninteractive-element-interactions -- pijltjes verplaatsen de focus tussen de knoppen in de rijen */}
            <table className={tableClass.table} onKeyDown={moveRowFocus}>
              <thead className={tableClass.thead}>
                <tr>
                  {COLUMNS.map((label, index) => (
                    <th key={index} scope="col" className={tableClass.th}>
                      {label || <span className="sr-only">Details</span>}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {load.page.entries.map((entry, index) => {
                  const key = `${entry.timestamp}-${index}`;
                  const open = openKey === key;
                  const tenant = tenantOf(entry.tenant);
                  const meta = RESULTS[entry.result] ?? RESULTS.Failed;
                  const ResultIcon = meta.icon;
                  return (
                    <Fragment key={key}>
                      <tr
                        onClick={() => setOpenKey(open ? null : key)}
                        className={cx('cursor-pointer align-top', open ? 'bg-raised/70' : tableClass.row)}
                      >
                        <td className="w-9 border-b border-line-subtle py-1.5 pl-5 text-subtle">
                          <button
                            type="button"
                            data-row-focus
                            aria-expanded={open}
                            aria-label={`Details van ${actionName(entry)} ${open ? 'verbergen' : 'tonen'}`}
                            onClick={(event) => {
                              event.stopPropagation();
                              setOpenKey(open ? null : key);
                            }}
                            className="grid size-5 place-items-center rounded-sm transition hover:bg-raised-2 hover:text-fg"
                          >
                            <ChevronRight
                              className={cx('size-3.5 transition-transform duration-150', open && 'rotate-90')}
                              aria-hidden="true"
                            />
                          </button>
                        </td>
                        <td className="border-b border-line-subtle px-3 py-1.5 whitespace-nowrap text-fg-3 tabular-nums">
                          {dateTime.format(new Date(entry.timestamp))}
                        </td>
                        <td className="max-w-44 border-b border-line-subtle px-3 py-1.5">
                          {tenant ? (
                            <TenantChip tenant={tenant} className="max-w-full" />
                          ) : (
                            <span className="block truncate text-muted">{entry.tenant ?? '–'}</span>
                          )}
                        </td>
                        <td className="max-w-64 border-b border-line-subtle px-3 py-1.5">
                          <span className="flex min-w-0 items-center gap-1.5">
                            <span className="truncate font-medium text-fg">{actionName(entry)}</span>
                            {entry.risk && entry.risk !== 'read' && <RiskBadge risk={entry.risk} />}
                          </span>
                          <span className="block truncate font-mono text-meta text-subtle">{entry.action}</span>
                        </td>
                        <td className="border-b border-line-subtle px-3 py-1.5 whitespace-nowrap text-fg-3">
                          {entry.kind === 'Preview' ? <WhatIfBadge /> : KINDS.find((k) => k.value === entry.kind)?.label}
                        </td>
                        <td className="border-b border-line-subtle px-3 py-1.5 whitespace-nowrap">
                          <span className={cx('flex items-center gap-1.5', meta.className)}>
                            <ResultIcon className="size-3.5 shrink-0" aria-hidden="true" />
                            {meta.label}
                          </span>
                        </td>
                        <td className="border-b border-line-subtle px-3 py-1.5 whitespace-nowrap text-fg-3 tabular-nums">
                          {/* JorShell's own records (sign-in, export) have no duration worth showing. */}
                          {!entry.durationMs ? '–' : formatDuration(entry.durationMs)}
                        </td>
                        <td className="border-b border-line-subtle px-3 py-1.5 text-muted" data-tip={`${entry.user} op ${entry.computer}`}>
                          <span className="block max-w-36 truncate">{personName(entry.user)}</span>
                        </td>
                        <td className="max-w-96 border-b border-line-subtle pr-6 pl-3 py-1.5 text-fg-3">
                          <span className="line-clamp-2 break-words">{entry.detail ?? ''}</span>
                        </td>
                      </tr>
                      {open && <AuditDetail entry={entry} />}
                    </Fragment>
                  );
                })}
              </tbody>
            </table>
          </>
        )}
      </div>
    </section>
  );
}

function AuditDetail({ entry }: { entry: AuditEntry }) {
  const changes = entry.changes
    ? CHANGE_WORDS.filter(([status]) => (entry.changes?.[status] ?? 0) > 0)
        .map(([status, word]) => `${entry.changes?.[status]} ${word}`)
        .join(' · ') || 'geen'
    : null;
  const facts: [string, string | null | undefined][] = [
    ['Tijdstip (UTC)', entry.timestamp],
    ['Gebruiker', entry.user],
    ['Computer', entry.computer],
    ['Run-id', entry.runId],
    ['Op basis van preview', entry.previewRunId],
    ['Preview', entry.whatIf ? 'ja' : 'nee'],
    ['Wijzigingen', changes],
  ];
  const parameters = entry.parameters && Object.keys(entry.parameters).length > 0 ? JSON.stringify(entry.parameters, null, 2) : null;
  return (
    <tr className="bg-canvas/70">
      {/* oxlint-disable-next-line jsx-a11y/control-has-associated-label -- lege cel onder de uitklapknop, geen bedieningselement */}
      <td className="border-b border-line-subtle" />
      {/* oxlint-disable-next-line jsx-a11y/control-has-associated-label -- cel met de details, geen bedieningselement */}
      <td colSpan={8} className="border-b border-line-subtle px-3 py-3">
        <div className="reveal grid gap-4 lg:grid-cols-[minmax(0,22rem)_minmax(0,1fr)]">
          <dl className="grid grid-cols-[8.5rem_minmax(0,1fr)] gap-x-3 gap-y-1 text-xs">
            {facts
              .filter(([, value]) => value)
              .map(([label, value]) => (
                <Fragment key={label}>
                  <dt className="text-subtle">{label}</dt>
                  <dd className="font-mono break-all text-fg-2">{value}</dd>
                </Fragment>
              ))}
          </dl>
          <div className="min-w-0 space-y-2">
            {entry.detail && <p className="text-xs leading-relaxed break-words whitespace-pre-wrap text-fg-2">{entry.detail}</p>}
            {parameters ? (
              <pre className="max-h-64 overflow-auto rounded-md border border-line bg-well p-2.5 font-mono text-meta leading-5 text-fg-3">
                {parameters}
              </pre>
            ) : (
              <p className="text-xs text-subtle">Geen parameters.</p>
            )}
          </div>
        </div>
      </td>
    </tr>
  );
}
