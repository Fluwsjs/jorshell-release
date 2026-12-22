import { useEffect, useRef, useState, type ReactNode } from 'react';
import { CircleAlert, FileCheck2, FolderOpen, LoaderCircle, TriangleAlert } from 'lucide-react';
import { api } from '../api';
import type { ActionParameter, InstallerInfo, PackageList, ParameterValue, RoleTemplateList } from '../types';
import { describeDetection, formatSize } from '../lib/packages';
import { cx } from '../lib/util';
import { DirectoryPicker, UserListField } from './DirectoryPicker';
import { buttonClass } from './ui';

const KIND_LABEL: Record<InstallerInfo['kind'], string> = { msi: 'MSI', exe: 'EXE', script: 'Script', other: 'Bestand' };

/** A full Windows path, with or without the quotes of 'Copy as path'. */
const isFullPath = (text: string) => /^([A-Za-z]:\\|\\\\)/.test(text.trim().replace(/^"|"$/g, ''));

function joinDutch(items: string[]): string {
  return items.length < 2 ? items.join('') : `${items.slice(0, -1).join(', ')} en ${items[items.length - 1]}`;
}

/**
 * An installer on this computer: Bladeren opens the Windows dialog (through the local server, as a
 * browser never hands out a full path), or type or paste the path. Below it JorShell shows what it
 * read from the file, what is still missing and how much of the folder goes along. In a folder
 * like Downloads it switches on packing only this file (SetupFileOnly).
 */
function InstallerField({
  id,
  value,
  onChange,
  describedBy,
  invalid,
  placeholder,
  onlyFile,
  onSetField,
}: {
  id: string;
  value: string;
  onChange: (value: ParameterValue) => void;
  describedBy?: string;
  invalid: boolean;
  placeholder?: string;
  onlyFile: boolean;
  onSetField?: (name: string, value: ParameterValue) => void;
}) {
  const [info, setInfo] = useState<InstallerInfo | null>(null);
  const [problem, setProblem] = useState<string | null>(null);
  const [reading, setReading] = useState(false);
  const [picking, setPicking] = useState(false);
  // The path the info belongs to: a pick brings its info along, so it is not read twice.
  const readFor = useRef<string | null>(null);

  const apply = (next: InstallerInfo) => {
    setInfo(next);
    setProblem(null);
    if (next.folder.broad && !onlyFile) onSetField?.('SetupFileOnly', true);
    if (next.perUser) onSetField?.('RunAs', 'user');
  };

  useEffect(() => {
    const path = value.trim();
    if (path === readFor.current) return;
    readFor.current = path;
    setInfo(null);
    setProblem(null);
    if (!isFullPath(path)) return;
    let active = true;
    const timer = window.setTimeout(() => {
      setReading(true);
      api
        .inspectInstaller(path)
        .then((next) => active && apply(next))
        .catch((error: unknown) => active && setProblem(error instanceof Error ? error.message : String(error)))
        .finally(() => active && setReading(false));
    }, 350);
    return () => {
      active = false;
      window.clearTimeout(timer);
    };
    // apply only reads the latest props; the path is what matters
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [value]);

  const browse = () => {
    setPicking(true);
    setProblem(null);
    api
      .pickInstaller()
      .then((result) => {
        if (!result.path) return;
        readFor.current = result.path;
        onChange(result.path);
        if (result.info) apply(result.info);
      })
      .catch((error: unknown) => setProblem(error instanceof Error ? error.message : String(error)))
      .finally(() => setPicking(false));
  };

  const folder = info?.folder;
  const folderText =
    folder &&
    `${folder.capped ? 'meer dan ' : ''}${folder.files.toLocaleString('nl-NL')} ${folder.files === 1 ? 'bestand' : 'bestanden'}, ${formatSize(folder.bytes)}`;

  return (
    <div className="space-y-2">
      <div className="flex gap-2">
        <input
          id={id}
          type="text"
          spellCheck={false}
          aria-invalid={invalid || undefined}
          aria-describedby={describedBy}
          placeholder={placeholder}
          value={value}
          onChange={(event) => onChange(event.target.value)}
          className={cx(inputClass, 'h-9 min-w-0 flex-1 font-mono text-xs')}
        />
        <button type="button" onClick={browse} disabled={picking} className={cx(buttonClass.secondary, 'h-9 shrink-0')}>
          {picking ? (
            <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
          ) : (
            <FolderOpen className="size-3.5" aria-hidden="true" />
          )}
          {picking ? 'Venster open…' : 'Bladeren…'}
        </button>
      </div>
      {picking && (
        <p className="text-xs text-muted">
          Het venster Installatiebestand kiezen staat open. Zie je het niet, klik dan in de taakbalk op JorShell - Installatiebestand
          kiezen.
        </p>
      )}
      {reading && !info && <p className="text-xs text-muted">Bestand lezen…</p>}
      {problem && <p className="text-xs text-risk-destructive">{problem}</p>}
      {info && (
        <div className="reveal rounded-lg border border-line bg-raised/60 px-3 py-2.5 text-xs" role="status">
          <p className="flex items-center gap-2 font-medium text-fg-2">
            <FileCheck2 className="size-3.5 shrink-0 text-risk-read" aria-hidden="true" />
            <span className="truncate">{info.setupFile}</span>
            <span className="shrink-0 font-normal text-muted">
              {info.installer ?? KIND_LABEL[info.kind]} · {formatSize(info.size)}
            </span>
          </p>
          {(info.displayName || info.version || info.publisher) && (
            <dl className="mt-2 grid grid-cols-[auto_1fr] gap-x-3 gap-y-0.5 text-muted">
              {info.displayName && (
                <>
                  <dt>Naam</dt>
                  <dd className="text-fg-3">{info.displayName}</dd>
                </>
              )}
              {info.version && (
                <>
                  <dt>Versie</dt>
                  <dd className="text-fg-3">{info.version}</dd>
                </>
              )}
              {info.publisher && (
                <>
                  <dt>Uitgever</dt>
                  <dd className="text-fg-3">{info.publisher}</dd>
                </>
              )}
              {info.kind === 'exe' && info.installCommand && (
                <>
                  <dt>Installeren</dt>
                  <dd className="font-mono text-meta break-all text-fg-3">{info.installCommand}</dd>
                </>
              )}
              {info.detection === 'msi' && (
                <>
                  <dt>Detectie</dt>
                  <dd className="text-fg-3">Productcode, met opdrachten voor stil installeren en verwijderen</dd>
                </>
              )}
              {info.detection === 'app' && (
                <>
                  <dt>Detectie</dt>
                  <dd className="text-fg-3">
                    Op naam en versie in de lijst met apps van Windows. Verwijderen gaat via dezelfde lijst, stil.
                  </dd>
                </>
              )}
            </dl>
          )}
          {info.missing.length > 0 && (
            <p className="mt-2 flex items-start gap-1.5 text-risk-change">
              <TriangleAlert className="mt-px size-3.5 shrink-0" aria-hidden="true" />
              <span>
                Vul nog in: {joinDutch(info.missing)}.
                {info.kind === 'exe' && !info.installer
                  ? ' JorShell herkent dit soort installer niet: zoek de stille optie op, vaak /S, /silent of /quiet.'
                  : info.kind !== 'msi' && ' Die staan niet in dit soort bestand.'}
              </span>
            </p>
          )}
          {info.perUser && (
            <p className="mt-2 text-muted">
              Deze setup is voor een gebruiker, niet voor de hele computer. Daarom installeert Intune hem als de gebruiker (Meer opties).
            </p>
          )}
          <p className="mt-2 border-t border-line pt-2 text-muted">
            {onlyFile ? (
              <>
                Alleen dit bestand gaat mee in het pakket.
                {folder?.broad && ` De map zelf (${folderText}) is te breed om mee te nemen, zoals Downloads of het bureaublad.`}
              </>
            ) : (
              <>
                De hele map gaat mee: <span className="text-fg-3">{folderText}</span>.
                {folder && folder.files > 1 && onSetField && (
                  <button type="button" onClick={() => onSetField('SetupFileOnly', true)} className="ml-1 text-accent hover:underline">
                    Alleen dit bestand
                  </button>
                )}
              </>
            )}
          </p>
        </div>
      )}
    </div>
  );
}

/** A package of the library; shows what will be published. */
function PackageField({
  id,
  value,
  onChange,
  describedBy,
  invalid,
}: {
  id: string;
  value: string;
  onChange: (value: ParameterValue) => void;
  describedBy?: string;
  invalid: boolean;
}) {
  const [list, setList] = useState<PackageList | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    api
      .packages()
      .then((result) => active && setList(result))
      .catch((error: unknown) => active && setLoadError(error instanceof Error ? error.message : String(error)));
    return () => {
      active = false;
    };
  }, []);

  const chosen = list?.packages.find((p) => p.id === value);
  return (
    <div className="space-y-1.5">
      <select
        id={id}
        aria-invalid={invalid || undefined}
        aria-describedby={describedBy}
        disabled={!list}
        value={value}
        onChange={(event) => onChange(event.target.value)}
        className={cx(inputClass, 'h-9 pr-8')}
      >
        <option value="">{list ? (list.packages.length ? 'Kies een pakket…' : 'De bibliotheek is leeg') : 'Laden…'}</option>
        {list?.packages.map((p) => (
          <option key={p.id} value={p.id}>
            {p.displayName} {p.version}
          </option>
        ))}
      </select>
      {loadError && <p className="text-xs text-risk-destructive">{loadError}</p>}
      {chosen && (
        <dl className="grid grid-cols-[auto_1fr] gap-x-3 gap-y-0.5 text-xs text-muted">
          <dt>Uitgever</dt>
          <dd className="text-fg-3">{chosen.publisher}</dd>
          <dt>Installeren</dt>
          <dd className="font-mono text-meta break-all text-fg-3">{chosen.installCommand}</dd>
          <dt>Detectie</dt>
          <dd className="text-fg-3">{describeDetection(chosen)}</dd>
        </dl>
      )}
    </div>
  );
}

/** A select of the tenant's job profiles (config/roletemplates.json) with what the chosen profile gives. */
function RoleTemplateField({
  id,
  tenantId,
  value,
  onChange,
  describedBy,
  invalid,
}: {
  id: string;
  tenantId: string;
  value: string;
  onChange: (value: ParameterValue) => void;
  describedBy?: string;
  invalid: boolean;
}) {
  const [list, setList] = useState<RoleTemplateList | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    setList(null);
    setLoadError(null);
    api
      .roleTemplates(tenantId)
      .then((result) => active && setList(result))
      .catch((error: unknown) => active && setLoadError(error instanceof Error ? error.message : String(error)));
    return () => {
      active = false;
    };
  }, [tenantId]);

  const chosen = list?.profiles.find((p) => p.id === value);
  const parts = chosen
    ? [
        chosen.groups.length ? `Groepen: ${chosen.groups.join(', ')}` : null,
        chosen.adGroups.length ? `AD-groepen: ${chosen.adGroups.join(', ')}` : null,
        chosen.teams.length ? `Teams: ${chosen.teams.join(', ')}` : null,
        chosen.distributionLists.length ? `Distributielijsten: ${chosen.distributionLists.join(', ')}` : null,
        chosen.sharedMailboxes.length
          ? `Gedeelde mailboxen: ${chosen.sharedMailboxes.map((m) => (m.sendAs ? `${m.mailbox} (verzenden als)` : m.mailbox)).join(', ')}`
          : null,
      ].filter(Boolean)
    : [];

  return (
    <div className="space-y-1.5">
      <select
        id={id}
        aria-invalid={invalid || undefined}
        aria-describedby={describedBy}
        disabled={!list}
        value={value}
        onChange={(event) => onChange(event.target.value)}
        className={cx(inputClass, 'h-9 pr-8')}
      >
        <option value="">{list ? (list.profiles.length ? 'Kies een functieprofiel…' : 'Geen functieprofielen') : 'Laden…'}</option>
        {list?.profiles.map((p) => (
          <option key={p.id} value={p.id}>
            {p.name}
          </option>
        ))}
      </select>
      {chosen && (
        <div className="rounded-md border border-line bg-panel/60 px-3 py-2 text-xs leading-relaxed text-muted">
          {chosen.description && <p className="mb-1 text-fg-3">{chosen.description}</p>}
          {(chosen.department || chosen.jobTitle) && <p>{[chosen.department, chosen.jobTitle].filter(Boolean).join(' · ')}</p>}
          {parts.length ? parts.map((part) => <p key={part}>{part}</p>) : <p>Dit profiel voegt geen groepen of mailboxen toe.</p>}
        </div>
      )}
      {list && list.profiles.length === 0 && list.problems.length === 0 && (
        <p className="text-xs text-subtle">
          Leg functieprofielen voor deze tenant vast in <code className="font-mono">config/roletemplates.json</code> (zie
          roletemplates.example.json).
        </p>
      )}
      {list && list.problems.length > 0 && (
        <ul className="list-inside list-disc text-xs text-risk-change">
          {list.problems.map((problem) => (
            <li key={problem}>{problem}</li>
          ))}
        </ul>
      )}
      {loadError && <p className="text-xs text-risk-destructive">{loadError}</p>}
    </div>
  );
}

interface Props {
  /** The tenant that user and group pickers search in. */
  tenantId: string;
  parameter: ActionParameter;
  value: ParameterValue | undefined;
  error?: string;
  onChange: (value: ParameterValue) => void;
  /** The other values of the form, for a field that depends on them. */
  values?: Record<string, ParameterValue>;
  /** Sets another field of the form (the installer field switches on SetupFileOnly). */
  onSetField?: (name: string, value: ParameterValue) => void;
  /** Target fields of tools: earlier values to pick from (recent targets). */
  suggestions?: string[];
}

export const inputClass =
  'w-full rounded-lg border border-line-input bg-canvas px-3 text-sm text-fg placeholder:text-subtle transition focus:border-accent/70 focus:ring-2 focus:ring-accent/20 focus:outline-none aria-invalid:border-risk-destructive/70';

export function ParameterField({ tenantId, parameter, value, error, onChange, values, onSetField, suggestions }: Props) {
  const id = `param-${parameter.name}`;
  const errorId = `${id}-error`;
  const helpId = `${id}-help`;
  const label = parameter.label || parameter.name;
  const describedBy = [error ? errorId : null, parameter.help ? helpId : null].filter(Boolean).join(' ') || undefined;
  const common = {
    id,
    'aria-invalid': error ? true : undefined,
    'aria-describedby': describedBy,
  } as const;

  let control: ReactNode;
  switch (parameter.type) {
    case 'bool': {
      const checked = value === true;
      control = (
        <button
          type="button"
          role="switch"
          aria-checked={checked}
          aria-labelledby={`${id}-label`}
          aria-describedby={describedBy}
          onClick={() => onChange(!checked)}
          className={cx(
            'relative inline-flex h-5 w-9 shrink-0 items-center rounded-full transition',
            checked ? 'bg-accent' : 'bg-line-strong',
          )}
        >
          <span
            className={cx(
              'inline-block size-4 rounded-full bg-white shadow transition duration-200 ease-out',
              checked ? 'translate-x-[18px]' : 'translate-x-0.5',
            )}
          />
        </button>
      );
      break;
    }
    case 'int':
      control = (
        <input
          {...common}
          type="number"
          inputMode="numeric"
          step={1}
          min={parameter.min}
          max={parameter.max}
          placeholder={parameter.placeholder}
          value={value === undefined ? '' : String(value)}
          onChange={(event) => onChange(event.target.value === '' ? '' : Number(event.target.value))}
          className={cx(inputClass, 'h-9 tabular-nums')}
        />
      );
      break;
    case 'choice':
      control = (
        <select
          {...common}
          value={value === undefined ? '' : String(value)}
          onChange={(event) => onChange(event.target.value)}
          className={cx(inputClass, 'h-9 pr-8')}
        >
          {value === undefined && <option value="">Kies…</option>}
          {(parameter.choices ?? []).map((choice) => (
            <option key={choice.value} value={choice.value}>
              {choice.label}
            </option>
          ))}
        </select>
      );
      break;
    case 'multiline':
      control = (
        <textarea
          {...common}
          rows={3}
          placeholder={parameter.placeholder}
          value={value === undefined ? '' : String(value)}
          onChange={(event) => onChange(event.target.value)}
          className={cx(inputClass, 'resize-y py-2')}
        />
      );
      break;
    case 'user-picker':
    case 'group-picker': {
      const kind = parameter.type === 'user-picker' ? 'user' : 'group';
      control = (
        <DirectoryPicker
          id={id}
          tenantId={tenantId}
          kind={kind}
          value={value === undefined ? '' : String(value)}
          onChange={onChange}
          requireEditableMembers={parameter.filter === 'members-editable'}
          placeholder={parameter.placeholder ?? (kind === 'user' ? 'Zoek op naam of UPN' : 'Zoek op naam of e-mailadres')}
          inputClassName={inputClass}
          describedBy={describedBy}
          invalid={Boolean(error)}
        />
      );
      break;
    }
    case 'date':
      control = (
        <input
          {...common}
          type="date"
          value={value === undefined ? '' : String(value)}
          onChange={(event) => onChange(event.target.value)}
          className={cx(inputClass, 'h-9 w-48! tabular-nums')}
        />
      );
      break;
    case 'role-template':
      control = (
        <RoleTemplateField
          id={id}
          tenantId={tenantId}
          value={value === undefined ? '' : String(value)}
          onChange={onChange}
          describedBy={describedBy}
          invalid={Boolean(error)}
        />
      );
      break;
    case 'installer':
      control = (
        <InstallerField
          id={id}
          value={value === undefined ? '' : String(value)}
          onChange={onChange}
          describedBy={describedBy}
          invalid={Boolean(error)}
          placeholder={parameter.placeholder}
          onlyFile={values?.SetupFileOnly === true}
          onSetField={onSetField}
        />
      );
      break;
    case 'package':
      control = (
        <PackageField
          id={id}
          value={value === undefined ? '' : String(value)}
          onChange={onChange}
          describedBy={describedBy}
          invalid={Boolean(error)}
        />
      );
      break;
    case 'user-list':
      control = (
        <UserListField
          id={id}
          tenantId={tenantId}
          label={label}
          value={value === undefined ? '' : String(value)}
          onChange={onChange}
          placeholder={parameter.placeholder}
          inputClassName={inputClass}
          describedBy={describedBy}
          invalid={Boolean(error)}
        />
      );
      break;
    case 'host':
    case 'ip':
    case 'cidr':
    case 'url':
    case 'port': {
      const listId = suggestions && suggestions.length > 0 ? `${id}-recent` : undefined;
      control = (
        <>
          <input
            {...common}
            type="text"
            inputMode={parameter.type === 'port' ? 'numeric' : parameter.type === 'url' ? 'url' : undefined}
            autoComplete="off"
            autoCapitalize="none"
            spellCheck={false}
            list={listId}
            placeholder={parameter.placeholder}
            value={value === undefined ? '' : String(value)}
            onChange={(event) => onChange(event.target.value)}
            className={cx(inputClass, 'h-9 font-mono')}
          />
          {listId && (
            <datalist id={listId}>
              {suggestions?.map((item) => (
                <option key={item} value={item}>
                  {item}
                </option>
              ))}
            </datalist>
          )}
        </>
      );
      break;
    }
    default:
      control = (
        <input
          {...common}
          type="text"
          placeholder={parameter.placeholder}
          value={value === undefined ? '' : String(value)}
          onChange={(event) => onChange(event.target.value)}
          className={cx(inputClass, 'h-9')}
        />
      );
  }

  const inline = parameter.type === 'bool';

  return (
    <div className={cx(inline && 'grid grid-cols-[1fr_auto] items-center gap-x-4 gap-y-1')}>
      <div className={cx('flex items-baseline gap-2', !inline && 'mb-1.5')}>
        <label id={`${id}-label`} htmlFor={inline ? undefined : id} className="text-body font-medium text-fg-2">
          {/* The space keeps the spoken name in two words: "Naam verplicht". */}
          {label}{' '}
          {parameter.required && (
            <span className="text-accent" aria-label="verplicht">
              *
            </span>
          )}
        </label>
      </div>
      {control}
      {parameter.help && (
        <p id={helpId} className={cx('text-xs leading-relaxed text-subtle', inline ? 'col-span-2' : 'mt-1')}>
          {parameter.help}
        </p>
      )}
      {error && (
        <p
          id={errorId}
          className={cx('field-error flex items-start gap-1.5 text-xs text-risk-destructive', inline ? 'col-span-2' : 'mt-1')}
        >
          <CircleAlert className="mt-0.5 size-3.5 shrink-0" aria-hidden="true" />
          <span>{error}</span>
        </p>
      )}
    </div>
  );
}
