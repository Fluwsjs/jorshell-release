import { useEffect, useState, type FormEvent } from 'react';
import {
  CalendarClock,
  Check,
  CircleAlert,
  FlaskConical,
  KeyRound,
  LayoutGrid,
  LoaderCircle,
  LogIn,
  MousePointerClick,
  Play,
  ServerOff,
  ShieldAlert,
  ShieldCheck,
  TriangleAlert,
  X,
} from 'lucide-react';
import { api, ApiError } from '../api';
import type { ActionManifest, ActionParameter, ParameterValue, Risk, RunRecord, RunStartOptions, SignInService, Tenant } from '../types';
import { productInfo } from '../lib/products';
import { isSignedIn, isSigningIn, type SignInControl } from '../lib/useSignIn';
import { cx } from '../lib/util';
import { RiskBadge, TenantChip } from './Badges';
import { formatDay } from './DossierView';
import { EmptyState } from './EmptyState';
import { ParameterField } from './ParameterField';
import { buttonClass, kbdClass } from './ui';

/** Same limit as $script:JorPreviewMaxMinutes on the server: older previews cannot be executed. */
const PREVIEW_MAX_MINUTES = 30;

/** Fields that need the full width, also when the panel is wide enough for two columns. */
const WIDE_FIELDS = new Set<ActionParameter['type']>(['multiline', 'user-list', 'installer', 'package', 'role-template', 'bool']);

/** Two columns once the panel has room for them (a workflow, or a panel dragged wider). */
const FIELD_GRID = 'grid items-start gap-x-4 gap-y-4 @xl:grid-cols-2';

/** How each risk runs: the safety flow the form below enforces. */
const RISK_FLOW: Record<Risk, string> = {
  read: 'Voert direct uit en wijzigt niets in de tenant.',
  change: 'Eerst een preview; daarna voer je alleen die wijzigingen uit.',
  destructive: 'Eerst een preview; daarna bevestig je met de tenantnaam.',
};

/** Values to start the form with, for example from "Opnieuw uitvoeren" in the run history. */
export interface Prefill {
  actionId: string;
  values: Record<string, unknown>;
  /** Changes on every prefill, so the same action can be prefilled twice. */
  nonce: number;
}

interface Props {
  action: ActionManifest | null;
  tenant: Tenant;
  /** In pixels, or '100%' when it takes the place of the list. */
  width: number | string;
  running: boolean;
  /** When set, the action cannot run for the active tenant. */
  blockedReason?: string;
  signIn: SignInControl;
  prefill: Prefill | null;
  /** The run shown in the result panel: follows the status of a preview started here. */
  currentRun: RunRecord | null;
  /** Starts the run (or preview); rejects with an ApiError (with field problems or a code) when it cannot start. */
  onRun: (values: Record<string, ParameterValue>, options?: RunStartOptions) => Promise<RunRecord | null>;
  /** Closes the action, so the list shows its descriptions again. */
  onClose: () => void;
}

/**
 * What was typed per tenant and action, so leaving the form does not lose it. In memory only:
 * closing JorShell clears it. A draft made on top of a prefill belongs to that prefill (nonce).
 */
const drafts = new Map<string, { nonce: number; values: Record<string, ParameterValue> }>();

export function ActionDetail({ action, tenant, width, running, blockedReason, signIn, prefill, currentRun, onRun, onClose }: Props) {
  const applied = prefill && action && prefill.actionId === action.id ? prefill : null;
  return (
    <aside
      aria-label="Actiedetails"
      style={{ width }}
      className="fade-children @container flex min-w-0 shrink-0 flex-col border-l border-line bg-canvas"
    >
      {action ? (
        // key resets the form state (and a preview) for another action, tenant or prefill
        <ActionForm
          key={`${tenant.id}:${action.id}:${applied?.nonce ?? 0}`}
          action={action}
          tenant={tenant}
          running={running}
          blockedReason={blockedReason}
          signIn={signIn}
          prefill={applied}
          currentRun={currentRun}
          onRun={onRun}
          onClose={onClose}
        />
      ) : (
        <InspectorEmpty />
      )}
    </aside>
  );
}

function coerce(parameter: ActionParameter, value: unknown): ParameterValue | undefined {
  switch (parameter.type) {
    case 'bool':
      return typeof value === 'boolean' ? value : value === 'true' ? true : value === 'false' ? false : undefined;
    case 'int':
      return typeof value === 'number' && Number.isInteger(value) ? value : undefined;
    case 'choice':
      return typeof value === 'string' && (parameter.choices ?? []).some((c) => c.value === value) ? value : undefined;
    default:
      return typeof value === 'string' ? value : undefined;
  }
}

function initialValues(action: ActionManifest, prefill: Record<string, unknown> | null): Record<string, ParameterValue> {
  const values: Record<string, ParameterValue> = {};
  for (const parameter of action.parameters) {
    const previous = prefill ? coerce(parameter, prefill[parameter.name]) : undefined;
    if (previous !== undefined) {
      values[parameter.name] = previous;
    } else if (parameter.default !== undefined) {
      values[parameter.name] = parameter.default;
    } else if (parameter.type === 'bool') {
      values[parameter.name] = false;
    }
  }
  return values;
}

function validate(action: ActionManifest, values: Record<string, ParameterValue>): Record<string, string> {
  const errors: Record<string, string> = {};
  for (const parameter of action.parameters) {
    const value = values[parameter.name];
    const empty = value === undefined || (typeof value === 'string' && value.trim() === '');
    if (empty) {
      if (parameter.required) errors[parameter.name] = 'Verplicht veld.';
      continue;
    }
    if (parameter.type === 'int') {
      if (typeof value !== 'number' || !Number.isInteger(value)) {
        errors[parameter.name] = 'Vul een geheel getal in.';
      } else if (parameter.min !== undefined && value < parameter.min) {
        errors[parameter.name] = `Minimaal ${parameter.min}.`;
      } else if (parameter.max !== undefined && value > parameter.max) {
        errors[parameter.name] = `Maximaal ${parameter.max}.`;
      }
    }
    if (parameter.type === 'date' && (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value))) {
      errors[parameter.name] = 'Kies een geldige datum.';
    }
  }
  return errors;
}

/** The values as the server compares them with the preview: same parameters, same values. */
function valuesKey(action: ActionManifest, values: Record<string, ParameterValue>): string {
  return JSON.stringify(action.parameters.map((p) => [p.name, values[p.name] ?? null]));
}

/** Whether the action can run (or preview) for this tenant right now, and if not, why and what helps. */
type Readiness =
  | { kind: 'ready' }
  | { kind: 'blocked'; message: string }
  | { kind: 'signing-in' }
  | { kind: 'sign-in'; message: string; withExchange: boolean };

function readiness(action: ActionManifest, tenant: Tenant, signIn: SignInControl, blockedReason?: string): Readiness {
  if (blockedReason) {
    return { kind: 'blocked', message: blockedReason };
  }
  if (action.services.length === 0 || tenant.authMode !== 'delegated') {
    return { kind: 'ready' };
  }
  if (isSigningIn(tenant, signIn)) {
    return { kind: 'signing-in' };
  }
  if (action.services.includes('Teams')) {
    return { kind: 'blocked', message: 'Teams-PowerShell met je eigen account is nog niet beschikbaar.' };
  }
  const needsExchange = action.services.includes('Exchange');
  if (!isSignedIn(tenant, signIn) || !tenant.session) {
    // Optional Exchange (the assessment) is asked for in the same sign-in.
    const withExchange = needsExchange || (action.optionalServices ?? []).includes('Exchange');
    return { kind: 'sign-in', message: `Meld je aan bij ${tenant.displayName} om deze actie uit te voeren.`, withExchange };
  }
  if (needsExchange && !tenant.session.services.includes('exchange')) {
    return {
      kind: 'sign-in',
      message: 'Deze actie heeft Exchange Online nodig. Meld je opnieuw aan met Exchange erbij.',
      withExchange: true,
    };
  }
  return { kind: 'ready' };
}

/** Graph permissions the own-account sign-in still lacks to execute (not preview) this action. */
function missingChangeScopes(action: ActionManifest, tenant: Tenant): string[] {
  if (tenant.authMode !== 'delegated' || !action.services.includes('Graph') || tenant.session?.state !== 'signed-in') {
    return [];
  }
  const granted = tenant.session.scopes ?? [];
  return (action.graphScopes ?? []).filter((scope) => !granted.includes(scope));
}

/** A WhatIf preview started from this form, with the values it was made with. */
interface Preview {
  record: RunRecord;
  key: string;
}

type PreviewState = 'none' | 'running' | 'failed' | 'stale' | 'expired' | 'empty' | 'ready';

function ActionForm({
  action,
  tenant,
  running,
  blockedReason,
  signIn,
  prefill,
  currentRun,
  onRun,
  onClose,
}: {
  action: ActionManifest;
  tenant: Tenant;
  running: boolean;
  blockedReason?: string;
  signIn: SignInControl;
  prefill: Prefill | null;
  currentRun: RunRecord | null;
  onRun: Props['onRun'];
  onClose: () => void;
}) {
  const draftKey = `${tenant.id}:${action.id}`;
  const nonce = prefill?.nonce ?? 0;
  const [values, setValues] = useState<Record<string, ParameterValue>>(() => {
    const draft = drafts.get(draftKey);
    // A new prefill wins over an older draft.
    return draft && (nonce === 0 || draft.nonce === nonce) ? draft.values : initialValues(action, prefill?.values ?? null);
  });
  // Remounts the fields when they are cleared: a picker keeps the typed text itself.
  const [clears, setClears] = useState(0);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const [preview, setPreview] = useState<Preview | null>(null);
  const [confirmation, setConfirmation] = useState('');
  const [deniedScopes, setDeniedScopes] = useState<string[]>([]);
  const [now, setNow] = useState(() => Date.now());
  const [plannedNote, setPlannedNote] = useState<string | null>(null);
  const [moreOpen, setMoreOpen] = useState(false);
  const formId = `form-${action.id}`;
  // On- and offboarding can also be planned: a dossier with these values, started on the day itself.
  const planKind = action.id === 'workflow.onboarding' ? 'onboarding' : action.id === 'workflow.offboarding' ? 'offboarding' : null;
  const isChange = action.risk !== 'read';
  const isDestructive = action.risk === 'destructive';
  const ready = readiness(action, tenant, signIn, blockedReason);
  const setField = (name: string, value: ParameterValue) => setValues((current) => ({ ...current, [name]: value }));
  const field = (parameter: ActionParameter) => (
    <div key={`${parameter.name}:${clears}`} className={cx('min-w-0', WIDE_FIELDS.has(parameter.type) && 'col-span-full')}>
      <ParameterField
        tenantId={tenant.id}
        parameter={parameter}
        value={values[parameter.name]}
        error={errors[parameter.name]}
        onChange={(value) => setField(parameter.name, value)}
        values={values}
        onSetField={setField}
      />
    </div>
  );
  // Options most runs leave alone; folded open when one of them has an error.
  const advanced = action.parameters.filter((parameter) => parameter.advanced);
  const advancedError = advanced.some((parameter) => errors[parameter.name]);
  const busy = running || submitting;

  // The result panel follows the preview run: take over its status, changes and finish time.
  useEffect(() => {
    if (currentRun && preview && currentRun.runId === preview.record.runId && currentRun !== preview.record) {
      setPreview({ ...preview, record: currentRun });
    }
  }, [currentRun, preview]);

  // A preview expires after 30 minutes: check the clock while one is waiting for approval.
  const previewDone = preview?.record.status === 'success';
  useEffect(() => {
    if (!previewDone) return;
    setNow(Date.now());
    const timer = window.setInterval(() => setNow(Date.now()), 15_000);
    return () => window.clearInterval(timer);
  }, [previewDone]);

  const key = valuesKey(action, values);
  const startKey = valuesKey(action, initialValues(action, prefill?.values ?? null));
  const filled = key !== valuesKey(action, initialValues(action, null));
  useEffect(() => {
    if (key === startKey) drafts.delete(draftKey);
    else drafts.set(draftKey, { nonce, values });
    // oxlint-disable-next-line react-hooks/exhaustive-deps -- key stands for values
  }, [key, startKey, draftKey, nonce]);

  const clearForm = () => {
    setClears((count) => count + 1);
    setValues(initialValues(action, null));
    setErrors({});
    setFormError(null);
    setPlannedNote(null);
  };

  const planned = preview?.record.changes?.planned ?? 0;
  const finished = preview ? Date.parse(preview.record.finishedAt ?? preview.record.startedAt) : 0;
  const minutesLeft = Math.ceil((finished + PREVIEW_MAX_MINUTES * 60_000 - now) / 60_000);
  const previewState: PreviewState = !preview
    ? 'none'
    : preview.record.status === 'running'
      ? 'running'
      : preview.record.status !== 'success'
        ? 'failed'
        : preview.key !== key
          ? 'stale'
          : minutesLeft <= 0
            ? 'expired'
            : planned === 0
              ? 'empty'
              : 'ready';
  const firstPreview = isChange && ready.kind === 'ready' && previewState === 'none';
  const services = [...action.services, ...(action.optionalServices ?? []).map((service) => `${service} (optioneel)`)];
  const ProductIcon = productInfo(action.product)?.icon ?? LayoutGrid;
  const busyLabel = submitting ? 'Starten…' : 'Run loopt…';

  // The server's answer wins: it checked the sign-in that the execution would use.
  const missingScopes = deniedScopes.length > 0 ? deniedScopes : missingChangeScopes(action, tenant);

  const operatorMissing = isChange && tenant.authMode === 'app' && action.services.length > 0 && !tenant.apps.operator;
  const confirmed = !isDestructive || confirmation.trim().toLowerCase() === tenant.displayName.trim().toLowerCase();

  // After a failed check the first field with a problem gets focus, in the order of the form.
  const focusFirstError = (fieldErrors: Record<string, string>) => {
    const first = action.parameters.find((p) => fieldErrors[p.name]);
    if (!first) return;
    window.requestAnimationFrame(() => {
      const id = `param-${first.name}`;
      const element = document.getElementById(id) ?? document.querySelector<HTMLElement>(`[aria-labelledby="${id}-label"]`);
      element?.focus();
      element?.scrollIntoView({ block: 'nearest' });
    });
  };

  const showError = (error: unknown, fallback: string) => {
    if (error instanceof ApiError && error.code === 'change-access') {
      setDeniedScopes(error.scopes);
      setFormError(null);
      return;
    }
    if (error instanceof ApiError && error.code?.startsWith('preview-')) {
      // The server no longer accepts this preview: a new one is needed.
      setPreview(null);
    }
    if (error instanceof ApiError && error.problems.length > 0) {
      const fieldErrors: Record<string, string> = {};
      const other: string[] = [];
      for (const problem of error.problems) {
        if (action.parameters.some((p) => p.name === problem.field)) {
          fieldErrors[problem.field] = problem.message;
        } else {
          other.push(problem.message);
        }
      }
      setErrors(fieldErrors);
      focusFirstError(fieldErrors);
      setFormError(other.length > 0 ? other.join(' ') : null);
    } else {
      setFormError(error instanceof Error ? error.message : fallback);
    }
  };

  // Read actions run at once; actions that change start with a WhatIf preview.
  const submit = (event: FormEvent) => {
    event.preventDefault();
    if (ready.kind !== 'ready' || busy) {
      return;
    }
    const nextErrors = validate(action, values);
    setErrors(nextErrors);
    setFormError(null);
    if (Object.keys(nextErrors).length > 0) {
      focusFirstError(nextErrors);
      return;
    }
    setSubmitting(true);
    const madeWith = key;
    onRun(values, isChange ? { preview: true } : undefined)
      .then((record) => {
        if (isChange && record) {
          setPreview({ record, key: madeWith });
          setConfirmation('');
          setDeniedScopes([]);
        }
      })
      .catch((error: unknown) => showError(error, isChange ? 'De preview kon niet worden gestart.' : 'De actie kon niet worden gestart.'))
      .finally(() => setSubmitting(false));
  };

  const plan = () => {
    if (!planKind || busy) return;
    const nextErrors = validate(action, values);
    setErrors(nextErrors);
    setFormError(null);
    setPlannedNote(null);
    if (Object.keys(nextErrors).length > 0) {
      focusFirstError(nextErrors);
      return;
    }
    setSubmitting(true);
    api
      .planDossier(tenant.id, planKind, values)
      .then((dossier) => {
        drafts.delete(draftKey);
        setPlannedNote(
          `Ingepland${dossier.date ? ` op ${formatDay(dossier.date)}` : ''}. Je vindt het onder On- en offboarding; daar start je het op de dag zelf.`,
        );
      })
      .catch((error: unknown) => showError(error, 'Inplannen is mislukt.'))
      .finally(() => setSubmitting(false));
  };

  const execute = () => {
    if (!preview || previewState !== 'ready' || !confirmed || busy || missingScopes.length > 0 || operatorMissing) {
      return;
    }
    setSubmitting(true);
    setFormError(null);
    onRun(values, { previewRunId: preview.record.runId, confirmation: isDestructive ? confirmation : undefined })
      .then(() => {
        // Done: the next time this form starts empty, so a change is not repeated by accident.
        drafts.delete(draftKey);
        // A preview is executed once; the next change starts with a new preview.
        setPreview(null);
        setConfirmation('');
      })
      .catch((error: unknown) => showError(error, 'Uitvoeren is mislukt.'))
      .finally(() => setSubmitting(false));
  };

  const requestChangeAccess = () => {
    const services: SignInService[] =
      action.services.includes('Exchange') || tenant.session?.services.includes('exchange') ? ['graph', 'exchange'] : ['graph'];
    setDeniedScopes([]);
    signIn.signIn(tenant.id, services, action.id);
  };

  const previewButtonLabel = busy
    ? previewState === 'running'
      ? 'Preview loopt…'
      : busyLabel
    : previewState === 'none'
      ? 'Bekijk wat er verandert'
      : 'Nieuwe preview maken';

  return (
    <>
      {/* Head and fields scroll together, so low windows keep room for the fields. */}
      {/* oxlint-disable-next-line jsx-a11y/no-static-element-interactions -- Ctrl+Enter vanuit een veld start de actie; de velden zelf zijn de bediening */}
      <div
        className="min-h-0 flex-1 overflow-y-auto"
        onKeyDown={(event) => {
          // Ctrl+Enter submits from any field: it runs a read action or makes a preview, never executes changes.
          if (event.key === 'Enter' && (event.ctrlKey || event.metaKey)) {
            event.preventDefault();
            (document.getElementById(formId) as HTMLFormElement | null)?.requestSubmit();
          }
        }}
      >
        <div className="border-b border-line px-5 py-4">
          <div className="flex items-start gap-3">
            <div className="min-w-0 flex-1">
              <p className="flex items-center gap-1.5 truncate text-xs text-muted">
                <ProductIcon className="size-3.5 shrink-0" strokeWidth={1.75} aria-hidden="true" />
                {action.product} · {action.category}
              </p>
              <h2 className="mt-1 text-title leading-snug font-semibold tracking-[-0.015em] text-fg">{action.name}</h2>
            </div>
            <button
              type="button"
              onClick={onClose}
              aria-label="Actie sluiten"
              data-tip="Sluiten"
              className={cx(buttonClass.icon, '-mt-1 -mr-2')}
            >
              <X className="size-4" aria-hidden="true" />
            </button>
          </div>
          <p className="mt-1.5 max-w-[65ch] text-dense leading-relaxed text-fg-3">{action.description}</p>
          <div className="mt-3 flex items-baseline gap-2 text-xs">
            <RiskBadge risk={action.risk} />
            <p className="leading-relaxed text-muted">{RISK_FLOW[action.risk]}</p>
          </div>

          {(action.warnings ?? []).length > 0 && (
            <ul className="mt-3 space-y-1.5 rounded-lg border border-risk-change/35 bg-risk-change/8 px-3 py-2.5 text-xs leading-relaxed text-fg-2">
              {action.warnings?.map((warning) => (
                <li key={warning} className="flex gap-2">
                  <TriangleAlert className="mt-px size-3.5 shrink-0 text-risk-change" aria-hidden="true" />
                  <span>{warning}</span>
                </li>
              ))}
            </ul>
          )}

          {/* What it connects to, and for console use the names Invoke-JorAction takes. */}
          <details className="mt-3 text-xs text-muted">
            <summary className="w-fit cursor-pointer rounded-sm select-none hover:text-fg-2">Technische details</summary>
            <dl className="mt-2 grid grid-cols-[auto_1fr] items-baseline gap-x-4 gap-y-1.5">
              {services.length > 0 && (
                <>
                  <dt>Verbindt met</dt>
                  <dd className="text-fg-3">{services.join(', ')}</dd>
                </>
              )}
              {(action.graphScopes ?? []).length > 0 && (
                <>
                  <dt>Graph-rechten</dt>
                  <dd className="font-mono text-meta break-all text-fg-3">{action.graphScopes?.join(', ')}</dd>
                </>
              )}
              <dt>Actie</dt>
              <dd className="font-mono break-all text-fg-3">{action.id}</dd>
              {action.parameters.length > 0 && (
                <>
                  <dt>Parameters</dt>
                  <dd className="font-mono break-all text-fg-3">{action.parameters.map((p) => `-${p.name}`).join(' ')}</dd>
                </>
              )}
            </dl>
          </details>
        </div>

        <form id={formId} onSubmit={submit} noValidate aria-labelledby={`${formId}-title`} className="space-y-4 px-5 pt-4 pb-5">
          <div className="flex min-h-6 items-center justify-between gap-3">
            <h3 id={`${formId}-title`} className="eyebrow">
              Parameters
            </h3>
            {filled && (
              <button type="button" onClick={clearForm} disabled={busy} className="text-xs font-medium text-accent hover:underline">
                Velden leegmaken
              </button>
            )}
          </div>
          {action.parameters.length === 0 ? (
            <p className="text-sm text-muted">Deze actie heeft geen parameters.</p>
          ) : (
            <>
              <div className={FIELD_GRID}>{action.parameters.filter((parameter) => !parameter.advanced).map(field)}</div>
              {advanced.length > 0 && (
                <details open={moreOpen || advancedError} onToggle={(event) => setMoreOpen(event.currentTarget.open)} className="group">
                  <summary className="w-fit cursor-pointer rounded-sm text-body font-medium text-muted select-none hover:text-fg-2">
                    Meer opties
                  </summary>
                  <div className={cx('mt-3', FIELD_GRID)}>{advanced.map(field)}</div>
                </details>
              )}
            </>
          )}
        </form>
      </div>

      <div className="space-y-2.5 border-t border-line bg-card px-5 py-3.5">
        {isChange && ready.kind === 'ready' && (
          <FlowSteps step={previewState === 'ready' || previewState === 'empty' ? (submitting ? 3 : 2) : 1} />
        )}
        <div className="flex min-w-0 items-center gap-2 text-xs text-muted">
          {!isChange ? (
            <ShieldCheck className="size-3.5 shrink-0" aria-hidden="true" />
          ) : (
            firstPreview && <FlaskConical className="size-3.5 shrink-0 text-preview" aria-hidden="true" />
          )}
          <span className="shrink-0">{!isChange ? 'Alleen lezen in' : firstPreview ? 'Eerst een preview in' : 'Wijzigt in'}</span>
          <TenantChip tenant={tenant} />
          {firstPreview && <span className="truncate">er wijzigt nog niets</span>}
        </div>
        {ready.kind === 'blocked' && (
          <p className="flex gap-2 text-xs leading-relaxed text-fg-3">
            <ServerOff className="mt-px size-4 shrink-0 text-muted" aria-hidden="true" />
            <span>{ready.message}</span>
          </p>
        )}
        {ready.kind === 'sign-in' && (
          <div className="space-y-2 rounded-md border border-accent/35 bg-accent/8 px-3 py-2.5">
            <p className="text-xs leading-relaxed text-fg-2">{ready.message}</p>
            <button
              type="button"
              onClick={() => signIn.signIn(tenant.id, ready.withExchange ? ['graph', 'exchange'] : undefined)}
              disabled={signIn.signingInId !== null}
              className={buttonClass.outline}
            >
              <LogIn className="size-3.5" aria-hidden="true" />
              {ready.withExchange ? 'Aanmelden (met Exchange)' : 'Aanmelden'}
            </button>
            {signIn.error?.id === tenant.id && <p className="text-xs text-risk-destructive">{signIn.error.message}</p>}
          </div>
        )}
        {ready.kind === 'signing-in' && (
          <p className="flex items-center gap-2 text-xs text-fg-3">
            <LoaderCircle className="size-3.5 animate-spin text-accent" aria-hidden="true" />
            Aanmelden in je browser…
          </p>
        )}

        {isChange && ready.kind === 'ready' && previewState !== 'none' && (
          <PreviewNotice state={previewState} planned={planned} minutesLeft={minutesLeft} />
        )}

        {isChange && previewState === 'ready' && ready.kind === 'ready' && (
          <div
            className={cx(
              'space-y-2.5 rounded-md border px-3 py-2.5',
              isDestructive ? 'border-risk-destructive/45 bg-risk-destructive/8' : 'border-risk-change/45 bg-risk-change/8',
            )}
          >
            {operatorMissing ? (
              <p className="flex gap-2 text-xs leading-relaxed text-fg-2">
                <KeyRound className="mt-px size-4 shrink-0 text-risk-change" aria-hidden="true" />
                <span>
                  Voor {tenant.displayName} is alleen een lees-app ingesteld. Voer setup/New-JorShellTenantApp.ps1 uit zonder -ReaderOnly om
                  ook JorShell-Operator te maken.
                </span>
              </p>
            ) : missingScopes.length > 0 ? (
              <div className="space-y-2">
                <p className="flex gap-2 text-xs leading-relaxed text-fg-2">
                  <KeyRound className="mt-px size-4 shrink-0 text-risk-change" aria-hidden="true" />
                  <span>
                    Je aanmelding heeft nog geen wijzigrechten voor deze actie (
                    <code className="font-mono text-meta">{missingScopes.join(', ')}</code>). Meld je opnieuw aan; Microsoft vraagt dan om
                    toestemming voor alleen deze rechten. De preview blijft geldig.
                  </span>
                </p>
                <button type="button" onClick={requestChangeAccess} disabled={signIn.signingInId !== null} className={buttonClass.outline}>
                  <LogIn className="size-3.5" aria-hidden="true" />
                  Wijzigrechten aanvragen
                </button>
                {signIn.error?.id === tenant.id && <p className="text-xs text-risk-destructive">{signIn.error.message}</p>}
              </div>
            ) : (
              <>
                {isDestructive && (
                  <label className="block space-y-1.5">
                    <span className="block text-xs leading-relaxed text-fg-2">
                      Destructief en niet zomaar terug te draaien. Typ <strong className="text-fg">{tenant.displayName}</strong> om te
                      bevestigen.
                    </span>
                    <input
                      type="text"
                      value={confirmation}
                      onChange={(event) => setConfirmation(event.target.value)}
                      autoComplete="off"
                      spellCheck={false}
                      aria-label={`Typ ${tenant.displayName} om te bevestigen`}
                      className="h-8 w-full rounded-md border border-line-input bg-canvas px-2.5 text-sm text-fg placeholder:text-subtle focus:border-risk-destructive/70 focus:outline-none"
                      placeholder={tenant.displayName}
                    />
                  </label>
                )}
                <button
                  type="button"
                  onClick={execute}
                  disabled={busy || !confirmed}
                  className={cx(
                    'flex h-9 w-full items-center justify-center gap-2 rounded-md text-dense font-semibold transition-colors disabled:cursor-not-allowed disabled:bg-raised disabled:text-subtle',
                    isDestructive
                      ? 'bg-risk-destructive text-on-risk enabled:hover:brightness-110'
                      : 'bg-risk-change text-on-risk enabled:hover:brightness-110',
                  )}
                >
                  {busy ? (
                    <LoaderCircle className="size-4 animate-spin" aria-hidden="true" />
                  ) : isDestructive ? (
                    <TriangleAlert className="size-4" aria-hidden="true" />
                  ) : (
                    <Play className="size-4" aria-hidden="true" />
                  )}
                  {busy
                    ? busyLabel
                    : `${isDestructive ? 'Definitief uitvoeren' : 'Uitvoeren'} (${planned} ${planned === 1 ? 'wijziging' : 'wijzigingen'})`}
                </button>
              </>
            )}
          </div>
        )}

        {formError && (
          <p role="alert" className="flex gap-2 text-xs leading-relaxed text-risk-destructive">
            <CircleAlert className="mt-px size-4 shrink-0" aria-hidden="true" />
            <span>{formError}</span>
          </p>
        )}
        <button
          type="submit"
          form={formId}
          data-tip="Ctrl+Enter vanuit een veld"
          aria-keyshortcuts="Control+Enter"
          disabled={busy || ready.kind !== 'ready'}
          className={cx(
            'flex h-9 w-full items-center justify-center gap-2 rounded-md text-dense font-semibold transition-colors disabled:bg-raised disabled:text-subtle',
            isChange && previewState !== 'none'
              ? 'border border-line-strong text-fg-2 enabled:hover:bg-raised'
              : 'bg-accent-solid text-on-accent enabled:hover:bg-accent-solid-hover',
            busy ? 'disabled:cursor-wait' : 'disabled:cursor-not-allowed',
          )}
        >
          {busy ? (
            <LoaderCircle className="size-4 animate-spin" aria-hidden="true" />
          ) : isChange ? (
            <FlaskConical className="size-4" aria-hidden="true" />
          ) : (
            <Play className="size-4" aria-hidden="true" />
          )}
          {isChange ? previewButtonLabel : busy ? busyLabel : 'Uitvoeren'}
        </button>
        {planKind && previewState === 'none' && (
          <button
            type="button"
            onClick={plan}
            disabled={busy}
            data-tip={`Bewaart de waarden als dossier, zonder iets te wijzigen. Vul de ${planKind === 'onboarding' ? 'startdatum' : 'laatste werkdag'} in.`}
            className="flex h-8 w-full items-center justify-center gap-2 rounded-md text-xs font-medium text-fg-3 transition enabled:hover:bg-raised enabled:hover:text-fg disabled:opacity-50"
          >
            <CalendarClock className="size-3.5" aria-hidden="true" />
            Inplannen voor later
          </button>
        )}
        {plannedNote && (
          <p role="status" className="text-center text-xs text-risk-read">
            {plannedNote}
          </p>
        )}
      </div>
    </>
  );
}

/** Where the safety flow stands: first a preview, then check its changes, then execute. */
function PreviewNotice({ state, planned, minutesLeft }: { state: Exclude<PreviewState, 'none'>; planned: number; minutesLeft: number }) {
  const text: Record<Exclude<PreviewState, 'none'>, string> = {
    running: 'De preview loopt. Volg hem op het tabblad Log; er wordt niets gewijzigd.',
    failed: 'De preview is niet gelukt. Bekijk het tabblad Log, pas zo nodig de parameters aan en maak een nieuwe preview.',
    stale: 'Je hebt de parameters gewijzigd na de preview. Maak een nieuwe preview om met deze waarden uit te voeren.',
    expired: `De preview is ouder dan ${PREVIEW_MAX_MINUTES} minuten. Maak een nieuwe preview: de tenant kan intussen veranderd zijn.`,
    empty: 'De preview toont geen wijzigingen: er is niets uit te voeren.',
    ready: `Preview klaar: ${planned} ${planned === 1 ? 'wijziging' : 'wijzigingen'} gepland. Controleer ze op het tabblad Wijzigingen. Nog ${minutesLeft} min geldig; alleen deze wijzigingen worden uitgevoerd.`,
  };
  const tone =
    state === 'failed' || state === 'stale' || state === 'expired' ? 'text-risk-change' : state === 'ready' ? 'text-preview' : 'text-muted';
  return (
    <p className="flex gap-2 text-xs leading-relaxed text-fg-3" role={state === 'ready' ? 'status' : undefined}>
      {state === 'running' ? (
        <LoaderCircle className="mt-px size-4 shrink-0 animate-spin text-preview" aria-hidden="true" />
      ) : state === 'ready' ? (
        <FlaskConical className={cx('mt-px size-4 shrink-0', tone)} aria-hidden="true" />
      ) : (
        <ShieldAlert className={cx('mt-px size-4 shrink-0', tone)} aria-hidden="true" />
      )}
      <span>{text[state]}</span>
    </p>
  );
}

/** Where a change stands in its safety flow: preview, check the changes, execute. */
function FlowSteps({ step }: { step: 1 | 2 | 3 }) {
  const labels = ['Preview', 'Controleren', 'Uitvoeren'];
  return (
    <ol aria-label="Stappen" className="flex items-center gap-2 pb-1 text-meta">
      {labels.map((label, index) => {
        const number = index + 1;
        const state = number < step ? 'done' : number === step ? 'current' : 'next';
        return (
          <li
            key={label}
            aria-current={state === 'current' ? 'step' : undefined}
            className="flex min-w-0 flex-1 items-center gap-2 last:flex-none"
          >
            <span
              className={cx(
                'grid size-4.5 shrink-0 place-items-center rounded-full text-micro font-semibold tabular-nums',
                state === 'done' && 'bg-accent/15 text-accent',
                state === 'current' && 'bg-accent-solid text-on-accent',
                state === 'next' && 'text-subtle ring-1 ring-line-strong ring-inset',
              )}
            >
              {state === 'done' ? <Check className="size-3" strokeWidth={2.5} aria-hidden="true" /> : number}
            </span>
            <span className={cx('truncate', state === 'current' ? 'font-medium text-fg' : state === 'done' ? 'text-fg-3' : 'text-subtle')}>
              {label}
              {state === 'done' && <span className="sr-only"> (klaar)</span>}
            </span>
            {number < labels.length && <span className="h-px min-w-3 flex-1 bg-line" aria-hidden="true" />}
          </li>
        );
      })}
    </ol>
  );
}

/** No action chosen yet: how the risks run, and the keys that help. */
function InspectorEmpty() {
  return (
    <div className="flex min-h-0 flex-1 flex-col items-center justify-center overflow-y-auto px-6 py-10">
      <EmptyState icon={MousePointerClick} title="Kies een actie" className="py-0!">
        Selecteer links een actie om te zien wat hij doet en de parameters in te vullen.
      </EmptyState>
      <ul className="mt-6 w-full max-w-72 space-y-2.5 surface rounded-xl px-4 py-3.5 text-xs">
        {(['read', 'change', 'destructive'] as const).map((risk) => (
          <li key={risk} className="grid grid-cols-[6rem_minmax(0,1fr)] items-baseline gap-2">
            <span>
              <RiskBadge risk={risk} />
            </span>
            <span className="leading-relaxed text-fg-3">{RISK_FLOW[risk]}</span>
          </li>
        ))}
      </ul>
      <p className="mt-5 flex flex-wrap justify-center gap-x-3 gap-y-1.5 text-meta text-subtle">
        <span>
          <kbd className={kbdClass}>Ctrl K</kbd> zoeken
        </span>
        <span>
          <kbd className={kbdClass}>Ctrl ↵</kbd> uitvoeren of preview
        </span>
      </p>
    </div>
  );
}
