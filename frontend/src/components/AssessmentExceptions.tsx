import { useState } from 'react';
import { LoaderCircle, ShieldCheck, Trash2 } from 'lucide-react';
import { api, ApiError } from '../api';
import type { AssessmentException, Finding, FindingSeverity } from '../types';
import { exceptionDateRange, initialExceptionForm, validateExceptionForm, type ExceptionForm } from '../lib/assessment';
import { cx } from '../lib/util';
import { Banner, buttonClass, Dialog, fieldClass } from './ui';
import { EmptyState } from './EmptyState';
import { toast } from '../lib/toast';

const SEVERITY_OPTIONS: { value: FindingSeverity; label: string }[] = [
  { value: 'Critical', label: 'Kritiek' },
  { value: 'High', label: 'Hoog' },
  { value: 'Medium', label: 'Gemiddeld' },
  { value: 'Low', label: 'Laag' },
  { value: 'Info', label: 'Info' },
];

export const SEVERITY_NAME: Record<FindingSeverity, string> = Object.fromEntries(SEVERITY_OPTIONS.map((o) => [o.value, o.label])) as Record<
  FindingSeverity,
  string
>;

const longDate = new Intl.DateTimeFormat('nl-NL', { day: 'numeric', month: 'long', year: 'numeric' });

/** yyyy-MM-dd as a Dutch date, without a time zone shift. */
export function formatDay(day: string): string {
  const [year, month, date] = day.split('-').map(Number);
  return longDate.format(new Date(year, month - 1, date));
}

/**
 * Another severity for this tenant, or the risk accepted until a date, with a reason. Saving
 * replaces the existing exception of the check; it applies from the next assessment on.
 */
export function ExceptionDialog({
  tenantId,
  finding,
  existing,
  onClose,
  onSaved,
}: {
  tenantId: string;
  finding: Finding;
  existing: AssessmentException | undefined;
  onClose: () => void;
  onSaved: (item: AssessmentException) => void;
}) {
  const range = exceptionDateRange();
  const [form, setForm] = useState<ExceptionForm>(() => initialExceptionForm(existing, range.suggested));
  const [problems, setProblems] = useState<Record<string, string>>({});
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const set = (patch: Partial<ExceptionForm>) => setForm((current) => ({ ...current, ...patch }));

  const save = async () => {
    const found = validateExceptionForm(form);
    setProblems(found);
    setError(null);
    if (Object.keys(found).length > 0) return;
    setBusy(true);
    try {
      const item = await api.saveAssessmentException(tenantId, finding.id, {
        ...(form.severity ? { severity: form.severity as FindingSeverity } : {}),
        ...(form.accept ? { accepted: true, until: form.until } : {}),
        reason: form.reason.trim(),
      });
      onSaved(item);
    } catch (caught: unknown) {
      if (caught instanceof ApiError && caught.problems.length > 0) {
        setProblems(Object.fromEntries(caught.problems.map((p) => [p.field, p.message])));
      }
      setError(caught instanceof Error ? caught.message : 'Opslaan is mislukt.');
    } finally {
      setBusy(false);
    }
  };

  const fieldError = (name: string) =>
    problems[name] ? (
      <p id={`exception-${name}-error`} className="mt-1 text-meta text-risk-destructive">
        {problems[name]}
      </p>
    ) : null;

  return (
    <Dialog
      title={`Uitzondering voor ${finding.id}`}
      description={finding.title}
      onClose={onClose}
      footer={
        <>
          <button type="button" onClick={onClose} className={buttonClass.secondary}>
            Annuleren
          </button>
          <button type="button" disabled={busy} onClick={() => void save()} className={buttonClass.primary}>
            {busy && <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />}
            Opslaan
          </button>
        </>
      }
    >
      <div className="space-y-4">
        <div>
          <label htmlFor="exception-severity" className="mb-1 block text-xs font-medium text-fg-2">
            Ernst voor deze tenant
          </label>
          <select
            id="exception-severity"
            value={form.severity}
            onChange={(event) => set({ severity: event.target.value })}
            aria-invalid={problems.severity ? true : undefined}
            aria-describedby={problems.severity ? 'exception-severity-error' : undefined}
            className={cx(fieldClass, 'w-full px-2')}
          >
            <option value="">Ongewijzigd ({SEVERITY_NAME[finding.defaultSeverity ?? finding.severity]})</option>
            {SEVERITY_OPTIONS.map((option) => (
              <option key={option.value} value={option.value}>
                {option.label}
              </option>
            ))}
          </select>
          {fieldError('severity')}
        </div>
        <div>
          <label className="flex items-center gap-2 text-xs font-medium text-fg-2">
            <input type="checkbox" checked={form.accept} onChange={(event) => set({ accept: event.target.checked })} />
            Risico accepteren
          </label>
          {form.accept && (
            <div className="mt-2">
              <label htmlFor="exception-until" className="mb-1 block text-xs text-muted">
                Tot en met
              </label>
              <input
                id="exception-until"
                type="date"
                min={range.min}
                max={range.max}
                value={form.until}
                onChange={(event) => set({ until: event.target.value })}
                aria-invalid={problems.until ? true : undefined}
                aria-describedby={problems.until ? 'exception-until-error' : undefined}
                className={cx(fieldClass, 'px-2')}
              />
              {fieldError('until')}
            </div>
          )}
        </div>
        <div>
          <label htmlFor="exception-reason" className="mb-1 block text-xs font-medium text-fg-2">
            Reden
          </label>
          <textarea
            id="exception-reason"
            value={form.reason}
            maxLength={500}
            rows={3}
            onChange={(event) => set({ reason: event.target.value })}
            aria-invalid={problems.reason ? true : undefined}
            aria-describedby={problems.reason ? 'exception-reason-error' : undefined}
            className={cx(fieldClass, 'h-auto w-full px-2 py-1.5')}
          />
          {fieldError('reason')}
        </div>
        <p className="text-meta text-muted">Geldt vanaf het volgende assessment.</p>
        {error && <Banner tone="danger">{error}</Banner>}
      </div>
    </Dialog>
  );
}

/** All exceptions of the tenant, with removing (after a confirmation). */
export function ExceptionList({
  tenantId,
  items,
  error,
  onRemoved,
  onShowFindings,
}: {
  tenantId: string;
  items: AssessmentException[] | null;
  error: string | null;
  onRemoved: (checkId: string) => void;
  /** Back to the findings, where an exception is made. */
  onShowFindings: () => void;
}) {
  const [removing, setRemoving] = useState<AssessmentException | null>(null);
  const [busy, setBusy] = useState(false);
  const [removeError, setRemoveError] = useState<string | null>(null);

  const remove = async () => {
    if (!removing) return;
    setBusy(true);
    setRemoveError(null);
    try {
      await api.removeAssessmentException(tenantId, removing.checkId);
      toast(`Uitzondering voor ${removing.checkId} verwijderd`);
      onRemoved(removing.checkId);
      setRemoving(null);
    } catch (caught: unknown) {
      setRemoveError(caught instanceof Error ? caught.message : 'Verwijderen is mislukt.');
    } finally {
      setBusy(false);
    }
  };

  if (error) {
    return (
      <div className="px-6 py-5">
        <Banner tone="danger">{error}</Banner>
      </div>
    );
  }
  if (items === null) return <p className="px-6 py-5 text-xs text-muted">Uitzonderingen laden…</p>;
  if (items.length === 0) {
    return (
      <EmptyState
        icon={ShieldCheck}
        title="Geen uitzonderingen"
        action={
          <button type="button" onClick={onShowFindings} className={buttonClass.secondary}>
            Naar de bevindingen
          </button>
        }
      >
        Kies bij een bevinding die niet in orde is of aandacht vraagt <strong className="text-fg-2">Uitzondering</strong> om de ernst aan te
        passen of het risico te accepteren.
      </EmptyState>
    );
  }
  return (
    <div className="px-6 py-5">
      <p className="mb-3 text-xs text-muted">Een uitzondering geldt vanaf het volgende assessment.</p>
      <table className="w-full text-left text-xs">
        <thead className="text-meta text-subtle">
          <tr>
            <th scope="col" className="py-1.5 pr-3 font-medium">
              Controle
            </th>
            <th scope="col" className="py-1.5 pr-3 font-medium">
              Uitzondering
            </th>
            <th scope="col" className="py-1.5 pr-3 font-medium">
              Reden
            </th>
            <th scope="col" className="py-1.5 pr-3 font-medium">
              Gewijzigd
            </th>
            <th scope="col" className="py-1.5">
              <span className="sr-only">Acties</span>
            </th>
          </tr>
        </thead>
        <tbody className="divide-y divide-raised">
          {items.map((item) => (
            <tr key={item.checkId}>
              <td className="py-2 pr-3 font-mono text-fg-2">{item.checkId}</td>
              <td className="py-2 pr-3 text-fg-2">
                {[
                  item.severity ? `Ernst ${SEVERITY_NAME[item.severity].toLowerCase()}` : null,
                  item.accepted && item.until ? `Geaccepteerd tot en met ${formatDay(item.until)}` : null,
                ]
                  .filter(Boolean)
                  .join(' · ')}
              </td>
              <td className="py-2 pr-3 text-fg-3">{item.reason}</td>
              <td className="py-2 pr-3 text-subtle">{item.updatedBy.split('\\').pop()}</td>
              <td className="py-2 text-right">
                <button
                  type="button"
                  onClick={() => setRemoving(item)}
                  aria-label={`Uitzondering voor ${item.checkId} verwijderen`}
                  data-tip="Verwijderen"
                  className={buttonClass.icon}
                >
                  <Trash2 className="size-3.5" aria-hidden="true" />
                </button>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      {removing && (
        <Dialog
          tone="danger"
          title={`Uitzondering voor ${removing.checkId} verwijderen`}
          description="Vanaf het volgende assessment telt deze controle weer gewoon mee."
          onClose={() => setRemoving(null)}
          footer={
            <>
              <button type="button" onClick={() => setRemoving(null)} className={buttonClass.secondary}>
                Annuleren
              </button>
              <button type="button" disabled={busy} onClick={() => void remove()} className={buttonClass.danger}>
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
          {removeError && <Banner tone="danger">{removeError}</Banner>}
        </Dialog>
      )}
    </div>
  );
}
