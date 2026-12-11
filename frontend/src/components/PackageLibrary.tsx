import { useCallback, useEffect, useState, type ReactNode } from 'react';
import { Package, Plus, RefreshCw, Trash2, Upload } from 'lucide-react';
import { HeaderIcon } from './ui';
import { api } from '../api';
import type { IntunePackage, Tenant } from '../types';
import { formatDateTime } from '../lib/connection';
import { ARCHITECTURE_LABEL, describeDetection, formatSize } from '../lib/packages';
import { cx } from '../lib/util';
import { EmptyState } from './EmptyState';
import { ErrorState, moveRowFocus, tableClass, TableSkeleton } from './Table';

const COLUMNS = ['Naam', 'Versie', 'Uitgever', 'Detectie', 'Grootte', 'Gemaakt'];

interface Props {
  tenant: Tenant;
  /** Opens the build action. */
  onBuild: () => void;
  /** Opens the publish action with this package chosen. */
  onPublish: (packageId: string) => void;
}

type Load = { kind: 'loading' } | { kind: 'error'; message: string } | { kind: 'ready'; packages: IntunePackage[]; problems: string[] };

/** The package library: Win32 packages built on this computer, ready to publish to any tenant. */
export function PackageLibrary({ tenant, onBuild, onPublish }: Props) {
  const [load, setLoad] = useState<Load>({ kind: 'loading' });
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [confirmId, setConfirmId] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const refresh = useCallback(() => {
    setLoad({ kind: 'loading' });
    api
      .packages()
      .then((list) => setLoad({ kind: 'ready', packages: list.packages, problems: list.problems }))
      .catch((reason: unknown) => setLoad({ kind: 'error', message: reason instanceof Error ? reason.message : String(reason) }));
  }, []);

  useEffect(refresh, [refresh]);

  const remove = async (id: string) => {
    setBusy(true);
    setError(null);
    try {
      await api.removePackage(tenant.id, id);
      setConfirmId(null);
      setSelectedId(null);
      refresh();
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : String(reason));
    } finally {
      setBusy(false);
    }
  };

  const packages = load.kind === 'ready' ? load.packages : [];
  const selected = packages.find((p) => p.id === selectedId) ?? null;

  return (
    <section aria-label="Pakketten" className="flex min-w-0 flex-1 flex-col">
      <header className="flex flex-wrap items-center gap-3 border-b border-line bg-canvas px-6 pt-5 pb-4">
        <HeaderIcon icon={Package} />
        <div className="min-w-0 flex-1">
          <h1 className="text-xl leading-7 font-semibold tracking-tight text-fg">Pakketten</h1>
          <p className="mt-0.5 text-[13px] text-muted">Win32-pakketten op deze computer, voor elke tenant te publiceren.</p>
        </div>
        <button
          type="button"
          onClick={refresh}
          className="flex h-8 items-center gap-1.5 rounded-md border border-line px-2.5 text-xs text-fg-3 transition hover:bg-raised hover:text-fg"
        >
          <RefreshCw className="size-3.5" aria-hidden="true" />
          Vernieuwen
        </button>
        <button
          type="button"
          onClick={onBuild}
          className="flex h-8 items-center gap-1.5 rounded-md bg-accent px-3 text-xs font-medium text-on-accent transition hover:bg-accent-hover"
        >
          <Plus className="size-3.5" aria-hidden="true" />
          Nieuw pakket
        </button>
      </header>

      <div className="flex min-h-0 flex-1">
        <div className="min-w-0 flex-1 overflow-auto">
          {load.kind === 'loading' ? (
            <TableSkeleton columns={COLUMNS} rows={4} label="Pakketten laden…" />
          ) : load.kind === 'error' ? (
            <ErrorState title="Pakketten niet geladen" message={load.message} onRetry={refresh} />
          ) : packages.length === 0 ? (
            <EmptyState icon={Package} title="Nog geen pakketten">
              Zet de installer met alles wat die nodig heeft in een eigen map en kies Nieuw pakket. Bij een MSI vult JorShell naam, versie,
              opdrachten en detectie zelf in.
            </EmptyState>
          ) : (
            <table className={tableClass.table} onKeyDown={moveRowFocus}>
              <thead className={tableClass.thead}>
                <tr>
                  {COLUMNS.map((label) => (
                    <th key={label} scope="col" className={cx(tableClass.th, label === 'Grootte' && 'text-right')}>
                      {label}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {packages.map((item) => (
                  <tr
                    key={item.id}
                    onClick={() => setSelectedId(item.id)}
                    aria-selected={item.id === selectedId}
                    className={cx('cursor-pointer', item.id === selectedId ? tableClass.rowSelected : tableClass.row)}
                  >
                    <td className={cx(tableClass.td, 'py-2')}>
                      <button
                        type="button"
                        data-row-focus
                        aria-current={item.id === selectedId ? 'true' : undefined}
                        onClick={(event) => {
                          event.stopPropagation();
                          setSelectedId(item.id);
                        }}
                        className={cx(tableClass.rowButton, 'font-medium text-fg hover:underline')}
                      >
                        {item.displayName}
                      </button>
                    </td>
                    <td className={cx(tableClass.td, 'py-2 font-mono text-[12px] text-fg-3')}>{item.version}</td>
                    <td className={cx(tableClass.td, 'py-2 text-fg-3')}>{item.publisher}</td>
                    <td className={cx(tableClass.td, 'max-w-72 truncate py-2 text-xs text-muted')}>{describeDetection(item)}</td>
                    <td className={cx(tableClass.td, 'py-2 text-right font-mono text-[12px] text-fg-3 tabular-nums')}>
                      {formatSize(item.fileSize)}
                    </td>
                    <td className={cx(tableClass.td, 'py-2 text-xs text-muted')}>{formatDateTime(item.createdAt)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
          {load.kind === 'ready' && load.problems.length > 0 && (
            <ul className="px-6 py-3 text-xs text-risk-change">
              {load.problems.map((problem) => (
                <li key={problem}>{problem}</li>
              ))}
            </ul>
          )}
        </div>

        {selected && (
          <aside aria-label="Pakketdetails" className="flex w-96 shrink-0 flex-col overflow-y-auto border-l border-line bg-panel">
            <div className="border-b border-line px-5 py-4">
              <h2 className="text-[15px] font-semibold">{selected.displayName}</h2>
              <p className="mt-0.5 text-xs text-muted">
                {selected.publisher} · versie <span className="font-mono">{selected.version}</span>
              </p>
              <button
                type="button"
                onClick={() => onPublish(selected.id)}
                className="mt-3 flex h-8 items-center gap-1.5 rounded-md bg-accent px-3 text-xs font-medium text-on-accent transition hover:bg-accent-hover"
              >
                <Upload className="size-3.5" aria-hidden="true" />
                Publiceren in {tenant.displayName}
              </button>
            </div>
            <dl className="space-y-3 px-5 py-4 text-xs">
              <Detail label="Pakket-id" mono>
                {selected.id}
              </Detail>
              <Detail label="Installatiebestand" mono>
                {selected.setupFile}
              </Detail>
              <Detail label="Installeren" mono>
                {selected.installCommand}
              </Detail>
              <Detail label="Verwijderen" mono>
                {selected.uninstallCommand}
              </Detail>
              <Detail label="Detectie">{describeDetection(selected)}</Detail>
              <Detail label="Installeren als">
                {selected.runAs === 'system' ? 'Systeem' : 'Gebruiker'}, {ARCHITECTURE_LABEL[selected.architecture]}
              </Detail>
              {selected.description && <Detail label="Omschrijving">{selected.description}</Detail>}
              <Detail label="Bronmap" mono>
                {selected.sourceFolder}
              </Detail>
              <Detail label="Gemaakt">
                {formatDateTime(selected.createdAt)} door {selected.createdBy}
              </Detail>
            </dl>
            <div className="mt-auto border-t border-line px-5 py-3">
              {error && <p className="mb-2 text-xs text-risk-destructive">{error}</p>}
              {confirmId === selected.id ? (
                <div className="flex items-center gap-2">
                  <span className="flex-1 text-xs text-fg-3">Uit de bibliotheek verwijderen? Apps in Intune blijven staan.</span>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void remove(selected.id)}
                    className="h-7 rounded-md bg-risk-destructive px-2.5 text-xs font-medium text-on-accent disabled:opacity-50"
                  >
                    Verwijderen
                  </button>
                  <button type="button" onClick={() => setConfirmId(null)} className="h-7 rounded-md px-2 text-xs text-muted hover:text-fg">
                    Annuleren
                  </button>
                </div>
              ) : (
                <button
                  type="button"
                  onClick={() => setConfirmId(selected.id)}
                  className="flex items-center gap-1.5 text-xs text-muted transition hover:text-risk-destructive"
                >
                  <Trash2 className="size-3.5" aria-hidden="true" />
                  Verwijderen uit de bibliotheek
                </button>
              )}
            </div>
          </aside>
        )}
      </div>
    </section>
  );
}

function Detail({ label, mono = false, children }: { label: string; mono?: boolean; children: ReactNode }) {
  return (
    <div>
      <dt className="text-subtle">{label}</dt>
      <dd className={cx('mt-0.5 break-all text-fg-2', mono && 'font-mono text-[11.5px]')}>{children}</dd>
    </div>
  );
}
