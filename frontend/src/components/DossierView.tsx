import { useEffect, useState, type FormEvent } from 'react';
import { CalendarClock, ExternalLink, FileText, Plus, Trash2, Workflow } from 'lucide-react';
import { api } from '../api';
import type { ActionManifest, Dossier, Tenant } from '../types';
import { cx } from '../lib/util';
import { EmptyState } from './EmptyState';
import { inputClass } from './ParameterField';
import { ErrorState, ListSkeleton } from './Table';
import { Banner, buttonClass, Card, PageContainer, PageHeader } from './ui';

interface Props {
  tenant: Tenant;
  actions: ActionManifest[];
  refreshKey: number;
  onOpenAction: (actionId: string, values: Record<string, unknown>) => void;
  onOpenRun: (runId: string) => void;
}

/** Today as yyyy-MM-dd in local time, the format of dossier dates. */
export const today = () => new Date().toLocaleDateString('sv-SE');

export const formatDay = (date: string) =>
  new Date(`${date}T00:00:00`).toLocaleDateString('nl-NL', { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' });

export const KIND_LABEL: Record<Dossier['kind'], string> = { onboarding: 'Onboarding', offboarding: 'Offboarding' };

const SECTIONS: { status: Dossier['status']; title: string; description: string }[] = [
  { status: 'active', title: 'Bezig', description: 'Uitgevoerd, met taken die nog open staan.' },
  { status: 'planned', title: 'Gepland', description: 'Nog niet uitgevoerd. Op de dag zelf: Starten, dan preview en uitvoeren.' },
  { status: 'done', title: 'Afgerond', description: 'Uitgevoerd en alle taken afgevinkt (laatste 20).' },
];

/** On- and offboarding: planned, running and finished dossiers, with their checklist and follow-ups. */
export function DossierView({ tenant, actions, refreshKey, onOpenAction, onOpenRun }: Props) {
  const [dossiers, setDossiers] = useState<Dossier[] | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [reload, setReload] = useState(0);

  useEffect(() => {
    let cancelled = false;
    setLoadError(null);
    api
      .dossiers(tenant.id)
      .then((list) => !cancelled && setDossiers(list))
      .catch((e: unknown) => !cancelled && setLoadError(e instanceof Error ? e.message : 'Onbekende fout.'));
    return () => {
      cancelled = true;
    };
  }, [tenant.id, refreshKey, reload]);

  // Two quick changes can answer out of order: keep the newest version of a dossier.
  const replace = (next: Dossier) =>
    setDossiers((current) => (current ?? []).map((d) => (d.id === next.id && next.updatedAt >= d.updatedAt ? next : d)));
  const change = (work: Promise<unknown>) => {
    setError(null);
    work.catch((e: unknown) => setError(e instanceof Error ? e.message : 'Opslaan is mislukt.'));
  };
  const workflows = actions.filter((a) => a.product === 'Workflows');

  return (
    <section aria-label="On- en offboarding" className="flex min-w-0 flex-1 flex-col">
      <PageHeader
        icon={Workflow}
        title="On- en offboarding"
        description={<>{tenant.displayName} · wie er komt en gaat, en wat er nog moet gebeuren</>}
        actions={workflows.map((action) => (
          <button key={action.id} type="button" onClick={() => onOpenAction(action.id, {})} className={buttonClass.secondary}>
            {action.name}
          </button>
        ))}
      />
      <div className="flex-1 overflow-y-auto bg-page">
        <PageContainer className="space-y-5 py-6">
          {error && <Banner tone="danger">{error}</Banner>}
          {loadError ? (
            <ErrorState title="De dossiers konden niet worden geladen" message={loadError} onRetry={() => setReload((n) => n + 1)} />
          ) : dossiers === null ? (
            <ListSkeleton label="Dossiers laden" />
          ) : dossiers.length === 0 ? (
            <EmptyState icon={Workflow} title="Nog geen on- of offboardings">
              Een dossier ontstaat vanzelf als je een onboarding of offboarding uitvoert. Vooruit plannen kan met Inplannen onder het
              formulier van de workflow.
            </EmptyState>
          ) : (
            SECTIONS.map(({ status, title, description }) => {
              const list = dossiers.filter((d) => d.status === status);
              const shown = status === 'done' ? [...list].sort((a, b) => b.updatedAt.localeCompare(a.updatedAt)).slice(0, 20) : list;
              if (shown.length === 0) return null;
              return (
                <div key={status} className="space-y-3">
                  <div>
                    <h2 className="text-card-title font-semibold text-fg">
                      {title} <span className="font-normal text-muted">({list.length})</span>
                    </h2>
                    <p className="text-xs text-muted">{description}</p>
                  </div>
                  {shown.map((dossier) => (
                    <DossierCard
                      key={dossier.id}
                      tenant={tenant}
                      dossier={dossier}
                      onChange={(work) => change(work.then(replace))}
                      onRemove={() =>
                        change(
                          api
                            .removeDossier(tenant.id, dossier.id)
                            .then(() => setDossiers((c) => (c ?? []).filter((d) => d.id !== dossier.id))),
                        )
                      }
                      onOpenAction={onOpenAction}
                      onOpenRun={onOpenRun}
                    />
                  ))}
                </div>
              );
            })
          )}
        </PageContainer>
      </div>
    </section>
  );
}

function DossierCard({
  tenant,
  dossier,
  onChange,
  onRemove,
  onOpenAction,
  onOpenRun,
}: {
  tenant: Tenant;
  dossier: Dossier;
  onChange: (work: Promise<Dossier>) => void;
  onRemove: () => void;
  onOpenAction: Props['onOpenAction'];
  onOpenRun: Props['onOpenRun'];
}) {
  const [confirming, setConfirming] = useState(false);
  const [text, setText] = useState('');
  const [due, setDue] = useState('');
  const now = today();
  const lastRun = dossier.runs.at(-1);
  const facts = [
    dossier.user !== dossier.name && dossier.user,
    dossier.roleTemplate && `profiel ${dossier.roleTemplate}`,
    dossier.ticket && `ticket ${dossier.ticket}`,
    dossier.requestedBy && `aangevraagd door ${dossier.requestedBy}`,
  ].filter(Boolean);

  const add = (event: FormEvent) => {
    event.preventDefault();
    if (!text.trim()) return;
    onChange(api.updateDossier(tenant.id, dossier.id, { text: text.trim(), due }));
    setText('');
    setDue('');
  };

  return (
    <Card
      title={
        <span className="flex flex-wrap items-baseline gap-x-2">
          <span className="text-xs font-medium tracking-wide text-muted uppercase">{KIND_LABEL[dossier.kind]}</span>
          <span>{dossier.name}</span>
        </span>
      }
      description={
        <>
          <span className={cx(dossier.status === 'planned' && dossier.date && dossier.date <= now && 'font-medium text-risk-change')}>
            {dossier.date ? `${dossier.kind === 'onboarding' ? 'Start' : 'Laatste werkdag'} ${formatDay(dossier.date)}` : 'Geen datum'}
          </span>
          {facts.length > 0 && ` · ${facts.join(' · ')}`}
        </>
      }
      action={
        <div className="flex items-center gap-2">
          {lastRun && (
            <button type="button" onClick={() => onOpenRun(lastRun.runId)} className={buttonClass.secondary}>
              <FileText className="size-3.5" aria-hidden="true" />
              Laatste run
            </button>
          )}
          {dossier.status === 'planned' && dossier.values && (
            <button
              type="button"
              onClick={() => onOpenAction(`workflow.${dossier.kind}`, dossier.values ?? {})}
              className={buttonClass.primary}
            >
              Starten
            </button>
          )}
        </div>
      }
    >
      {dossier.tasks.length > 0 && (
        <ul className="space-y-1" aria-label={`Taken voor ${dossier.name}`}>
          {dossier.tasks.map((task) => {
            const late = !task.done && task.due !== null && task.due < now;
            return (
              <li key={task.id} className="flex min-h-8 items-center gap-2.5">
                <input
                  id={`task-${dossier.id}-${task.id}`}
                  type="checkbox"
                  checked={task.done}
                  onChange={(event) => onChange(api.updateDossier(tenant.id, dossier.id, { taskId: task.id, done: event.target.checked }))}
                  className="size-4 shrink-0 accent-accent"
                />
                <label
                  htmlFor={`task-${dossier.id}-${task.id}`}
                  className={cx(
                    'min-w-0 flex-1 text-[13px] transition-colors duration-200',
                    task.done ? 'text-muted line-through' : 'text-fg-2',
                  )}
                >
                  {task.text}
                  {task.due && (
                    <span className={cx('ml-2 text-xs', late ? 'font-medium text-risk-change' : 'text-subtle')}>
                      <CalendarClock className="mr-1 inline size-3.5 align-[-2px]" aria-hidden="true" />
                      {formatDay(task.due)}
                    </span>
                  )}
                </label>
                {task.action && !task.done && (
                  <button type="button" onClick={() => onOpenAction(task.action!, task.values ?? {})} className={buttonClass.secondary}>
                    <ExternalLink className="size-3.5" aria-hidden="true" />
                    Openen
                  </button>
                )}
              </li>
            );
          })}
        </ul>
      )}

      <div className="mt-3 flex flex-wrap items-center gap-2 border-t border-line/60 pt-3">
        <form onSubmit={add} className="grid min-w-0 flex-1 grid-cols-[minmax(10rem,1fr)_10rem_auto] items-center gap-2">
          <input
            type="text"
            value={text}
            maxLength={200}
            onChange={(event) => setText(event.target.value)}
            placeholder="Taak toevoegen"
            aria-label={`Taak toevoegen aan ${dossier.name}`}
            className={cx(inputClass, 'h-8 text-[13px]')}
          />
          <input
            type="date"
            value={due}
            onChange={(event) => setDue(event.target.value)}
            aria-label="Datum van de taak (optioneel)"
            className={cx(inputClass, 'h-8 text-[13px]')}
          />
          <button type="submit" disabled={!text.trim()} className={buttonClass.secondary}>
            <Plus className="size-3.5" aria-hidden="true" />
            Toevoegen
          </button>
        </form>
        {confirming ? (
          <span className="flex items-center gap-2">
            <span className="text-xs text-fg-3">Dossier verwijderen? Runs blijven in de historie.</span>
            <button
              type="button"
              onClick={onRemove}
              className="h-7 rounded-md bg-risk-destructive px-2.5 text-xs font-medium text-on-accent disabled:opacity-50"
            >
              Verwijderen
            </button>
            <button type="button" onClick={() => setConfirming(false)} className="h-7 rounded-md px-2 text-xs text-muted hover:text-fg">
              Annuleren
            </button>
          </span>
        ) : (
          <button
            type="button"
            onClick={() => setConfirming(true)}
            className="flex items-center gap-1.5 text-xs text-muted transition hover:text-risk-destructive"
          >
            <Trash2 className="size-3.5" aria-hidden="true" />
            Verwijderen
          </button>
        )}
      </div>
    </Card>
  );
}
