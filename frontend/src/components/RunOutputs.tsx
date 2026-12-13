import { useState } from 'react';
import {
  Braces,
  CircleCheck,
  Copy,
  Download,
  ExternalLink,
  Eye,
  EyeOff,
  File,
  FileSpreadsheet,
  FileText,
  KeyRound,
  LoaderCircle,
  type LucideIcon,
} from 'lucide-react';
import { api } from '../api';
import type { RunFile, RunRecord, RunSecret } from '../types';
import { cx } from '../lib/util';

const formatSize = (bytes: number) =>
  bytes < 1024 ? `${bytes} B` : bytes < 1024 * 1024 ? `${(bytes / 1024).toFixed(0)} kB` : `${(bytes / 1024 / 1024).toFixed(1)} MB`;

const FILE_KINDS: Record<string, { icon: LucideIcon; label: string; tile: string }> = {
  html: { icon: FileText, label: 'Rapport', tile: 'bg-accent/12 text-accent' },
  json: { icon: Braces, label: 'Gegevens', tile: 'bg-info/12 text-info' },
  csv: { icon: FileSpreadsheet, label: 'Tabel', tile: 'bg-risk-read/12 text-risk-read' },
  xlsx: { icon: FileSpreadsheet, label: 'Tabel', tile: 'bg-risk-read/12 text-risk-read' },
  txt: { icon: FileText, label: 'Tekst', tile: 'bg-raised text-muted' },
};

const cardClass = 'flex min-w-0 items-center gap-3 rounded-lg border border-line bg-card px-3 py-2.5';
const iconButton =
  'flex size-7 shrink-0 items-center justify-center rounded-md text-muted transition hover:bg-raised hover:text-fg disabled:opacity-50';

/**
 * What a run leaves besides its rows, as cards: values it shows once (the temporary password of
 * onboarding or a reset) and files (reports, evidence). The server forgets the values after one fetch.
 */
export function RunOutputs({ record }: { record: RunRecord }) {
  const [secrets, setSecrets] = useState<RunSecret[] | null>(null);
  const [hidden, setHidden] = useState<Set<number>>(() => new Set());
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [copied, setCopied] = useState<number | null>(null);
  const files = record.files ?? [];
  const waiting = (record.secrets ?? 0) > 0 && secrets === null;
  if (files.length === 0 && !waiting && secrets === null && !error) {
    return null;
  }

  const run = (key: string, task: () => Promise<unknown>, failure: string) => {
    setBusy(key);
    setError(null);
    task()
      .catch((e: unknown) => setError(e instanceof Error ? e.message : failure))
      .finally(() => setBusy(null));
  };

  const reveal = () => run('secrets', () => api.runSecrets(record.tenant, record.runId).then(setSecrets), 'Ophalen is mislukt.');

  const copy = (index: number, value: string) => {
    navigator.clipboard
      .writeText(value)
      .then(() => {
        setCopied(index);
        window.setTimeout(() => setCopied((c) => (c === index ? null : c)), 2000);
      })
      .catch(() => setError('Kopiëren lukte niet; selecteer de tekst en kopieer hem zelf.'));
  };

  const toggle = (index: number) =>
    setHidden((current) => {
      const next = new Set(current);
      if (next.has(index)) next.delete(index);
      else next.add(index);
      return next;
    });

  return (
    <div className="stagger grid gap-2 border-b border-raised px-4 py-3 [grid-template-columns:repeat(auto-fill,minmax(17rem,1fr))]">
      {waiting && (
        <div className={cx(cardClass, 'border-risk-change/40 bg-risk-change/6')}>
          <span className="flex size-9 shrink-0 items-center justify-center rounded-md bg-risk-change/14 text-risk-change">
            <KeyRound className="size-4.5" aria-hidden="true" />
          </span>
          <div className="min-w-0 flex-1">
            <p className="text-body font-medium text-fg">Inloggegevens klaar</p>
            <p className="text-xs text-muted">Eén keer zichtbaar, daarna vergeten.</p>
          </div>
          <button
            type="button"
            onClick={reveal}
            disabled={busy !== null}
            className="flex h-7 shrink-0 items-center gap-1.5 rounded-md bg-accent-solid px-2.5 text-xs font-medium text-on-accent transition enabled:hover:bg-accent-solid-hover disabled:opacity-60"
          >
            {busy === 'secrets' ? (
              <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
            ) : (
              <Eye className="size-3.5" aria-hidden="true" />
            )}
            Tonen
          </button>
        </div>
      )}

      {secrets?.length === 0 && (
        <p className="col-span-full text-xs text-muted">Er waren geen inloggegevens meer: ze zijn al een keer getoond.</p>
      )}

      {secrets?.map((secret, index) => (
        <div key={`${secret.target}-${secret.name}`} className={cx(cardClass, 'pop-in border-risk-change/40 bg-risk-change/6')}>
          <span className="flex size-9 shrink-0 items-center justify-center rounded-md bg-risk-change/14 text-risk-change">
            <KeyRound className="size-4.5" aria-hidden="true" />
          </span>
          <div className="min-w-0 flex-1">
            <p className="truncate text-xs text-muted" title={secret.target}>
              {secret.name} <span className="text-subtle">voor</span> <span className="font-mono text-fg-3">{secret.target}</span>
            </p>
            <p className="truncate font-mono text-sm text-fg select-all">{hidden.has(index) ? '•'.repeat(12) : secret.value}</p>
          </div>
          <button
            type="button"
            onClick={() => toggle(index)}
            className={iconButton}
            aria-label={hidden.has(index) ? `${secret.name} tonen` : `${secret.name} verbergen`}
            title={hidden.has(index) ? 'Tonen' : 'Verbergen (bij scherm delen)'}
          >
            {hidden.has(index) ? <Eye className="size-3.5" aria-hidden="true" /> : <EyeOff className="size-3.5" aria-hidden="true" />}
          </button>
          <button
            type="button"
            onClick={() => copy(index, secret.value)}
            className={iconButton}
            aria-label={`${secret.name} kopiëren`}
            title={copied === index ? 'Gekopieerd' : 'Kopiëren'}
          >
            {copied === index ? (
              <CircleCheck className="pop size-3.5 text-risk-read" aria-hidden="true" />
            ) : (
              <Copy className="size-3.5" aria-hidden="true" />
            )}
          </button>
        </div>
      ))}

      {files.map((file) => (
        <FileCard
          key={file.name}
          file={file}
          busy={busy}
          onOpen={() => run(`open:${file.name}`, () => api.openRunFile(record.tenant, record.runId, file.name), 'Openen is mislukt.')}
          onDownload={() => run(file.name, () => api.downloadRunFile(record.tenant, record.runId, file.name), 'Downloaden is mislukt.')}
        />
      ))}

      {error && (
        <p role="alert" className="col-span-full text-xs text-risk-destructive">
          {error}
        </p>
      )}
    </div>
  );
}

function FileCard({ file, busy, onOpen, onDownload }: { file: RunFile; busy: string | null; onOpen: () => void; onDownload: () => void }) {
  const extension = file.name.includes('.') ? file.name.slice(file.name.lastIndexOf('.') + 1).toLowerCase() : '';
  const kind = FILE_KINDS[extension] ?? { icon: File, label: 'Bestand', tile: 'bg-raised text-muted' };
  const Icon = kind.icon;
  const html = extension === 'html';
  return (
    <div className={cardClass}>
      <span className={cx('flex size-9 shrink-0 items-center justify-center rounded-md', kind.tile)}>
        <Icon className="size-4.5" aria-hidden="true" />
      </span>
      <div className="min-w-0 flex-1">
        <p className="truncate text-body font-medium text-fg" title={file.name}>
          {file.name}
        </p>
        <p className="truncate text-xs text-muted tabular-nums">
          {kind.label} · {formatSize(file.size)}
        </p>
      </div>
      {html && (
        <button
          type="button"
          onClick={onOpen}
          disabled={busy !== null}
          className="flex h-7 shrink-0 items-center gap-1.5 rounded-md border border-line px-2.5 text-xs text-fg-2 transition enabled:hover:border-line-strong enabled:hover:bg-raised enabled:hover:text-fg disabled:opacity-60"
        >
          {busy === `open:${file.name}` ? (
            <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
          ) : (
            <ExternalLink className="size-3.5" aria-hidden="true" />
          )}
          Openen
        </button>
      )}
      <button
        type="button"
        onClick={onDownload}
        disabled={busy !== null}
        className={iconButton}
        aria-label={`${file.name} downloaden`}
        title="Downloaden"
      >
        {busy === file.name ? (
          <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
        ) : (
          <Download className="size-3.5" aria-hidden="true" />
        )}
      </button>
    </div>
  );
}
