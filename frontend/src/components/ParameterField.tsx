import { useEffect, useState, type ReactNode } from 'react';
import { CircleAlert } from 'lucide-react';
import { api } from '../api';
import type { ActionParameter, PackageList, ParameterValue, RoleTemplateList } from '../types';
import { describeDetection } from '../lib/packages';
import { cx } from '../lib/util';
import { DirectoryPicker, UserListField } from './DirectoryPicker';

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
          <dd className="font-mono text-[11.5px] break-all text-fg-3">{chosen.installCommand}</dd>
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
}

export const inputClass =
  'w-full rounded-md border border-line bg-canvas px-3 text-sm text-fg placeholder:text-subtle transition focus:border-accent/70 focus:ring-2 focus:ring-accent/20 focus:outline-none aria-invalid:border-risk-destructive/70';

export function ParameterField({ tenantId, parameter, value, error, onChange }: Props) {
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
              'inline-block size-4 rounded-full bg-white shadow transition',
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
          className={cx(inputClass, 'h-9 w-48 tabular-nums')}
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
        <label id={`${id}-label`} htmlFor={inline ? undefined : id} className="text-[13px] font-medium text-fg-2">
          {label}
          {parameter.required && (
            <span className="ml-0.5 text-accent" aria-label="verplicht">
              *
            </span>
          )}
        </label>
        {!inline && <code className="ml-auto font-mono text-[11px] text-subtle">-{parameter.name}</code>}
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
