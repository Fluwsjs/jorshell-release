import { useEffect, useMemo, useState, type ReactNode } from 'react';
import { LoaderCircle, Plus, RotateCcw, Save, Trash2, UserCog } from 'lucide-react';
import { Banner, buttonClass, PageHeader } from './ui';
import { api, ApiError } from '../api';
import type { RoleTemplate, RoleTemplateDefaults, SharedMailboxGrant, Tenant } from '../types';
import { toast } from '../lib/toast';
import { cx } from '../lib/util';
import { EmptyState } from './EmptyState';
import { ErrorState, ListSkeleton } from './Table';
import { inputClass } from './ParameterField';

interface Props {
  tenant: Tenant;
}

/** The editable state: lists as text, one name per line. */
interface DraftProfile {
  key: number;
  id: string;
  name: string;
  description: string;
  department: string;
  jobTitle: string;
  groups: string;
  licenses: string;
  adGroups: string;
  distributionLists: string;
  teams: string;
  checklist: string;
  sharedMailboxes: SharedMailboxGrant[];
}

interface DraftDefaults {
  usageLocation: string;
  upnFormat: string;
  companyName: string;
  mailboxWaitMinutes: string;
  passwordLength: string;
  tapLifetimeHours: string;
  onboardingChecklist: string;
  offboardingChecklist: string;
  ou: string;
  syncServer: string;
  remoteRoutingDomain: string;
}

type Load = { kind: 'loading' } | { kind: 'error'; message: string } | { kind: 'ready' };

const ID_PATTERN = /^[a-z0-9][a-z0-9-]{0,49}$/;
let nextKey = 1;

const lines = (text: string) =>
  text
    .split(/[\r\n]+/)
    .map((line) => line.trim())
    .filter(Boolean);

const toDraft = (p: RoleTemplate): DraftProfile => ({
  key: nextKey++,
  id: p.id,
  name: p.name,
  description: p.description ?? '',
  department: p.department ?? '',
  jobTitle: p.jobTitle ?? '',
  groups: p.groups.join('\n'),
  licenses: p.licenses.join('\n'),
  adGroups: p.adGroups.join('\n'),
  distributionLists: p.distributionLists.join('\n'),
  teams: p.teams.join('\n'),
  checklist: (p.checklist ?? []).join('\n'),
  sharedMailboxes: p.sharedMailboxes.map((m) => ({ ...m })),
});

const toDraftDefaults = (d: RoleTemplateDefaults | null): DraftDefaults => ({
  usageLocation: d?.usageLocation ?? 'NL',
  upnFormat: d?.upnFormat ?? '{voornaam}.{achternaam}',
  companyName: d?.companyName ?? '',
  mailboxWaitMinutes: String(d?.mailboxWaitMinutes ?? 15),
  passwordLength: String(d?.passwordLength ?? 16),
  tapLifetimeHours: String(d?.tapLifetimeHours ?? 8),
  onboardingChecklist: (d?.onboardingChecklist ?? []).join('\n'),
  offboardingChecklist: (d?.offboardingChecklist ?? []).join('\n'),
  ou: d?.onPrem.ou ?? '',
  syncServer: d?.onPrem.syncServer ?? '',
  remoteRoutingDomain: d?.onPrem.remoteRoutingDomain ?? '',
});

const orNull = (text: string) => (text.trim() ? text.trim() : null);

const fromDraft = (p: DraftProfile): RoleTemplate => ({
  id: p.id.trim(),
  name: p.name.trim(),
  description: orNull(p.description),
  department: orNull(p.department),
  jobTitle: orNull(p.jobTitle),
  groups: lines(p.groups),
  licenses: lines(p.licenses),
  adGroups: lines(p.adGroups),
  distributionLists: lines(p.distributionLists),
  teams: lines(p.teams),
  checklist: lines(p.checklist),
  sharedMailboxes: p.sharedMailboxes.filter((m) => m.mailbox.trim()).map((m) => ({ mailbox: m.mailbox.trim(), sendAs: m.sendAs })),
});

const fromDraftDefaults = (d: DraftDefaults): RoleTemplateDefaults => ({
  usageLocation: d.usageLocation.trim().toUpperCase(),
  upnFormat: d.upnFormat.trim(),
  companyName: orNull(d.companyName),
  mailboxWaitMinutes: Number(d.mailboxWaitMinutes),
  passwordLength: Number(d.passwordLength),
  tapLifetimeHours: Number(d.tapLifetimeHours),
  onboardingChecklist: lines(d.onboardingChecklist),
  offboardingChecklist: lines(d.offboardingChecklist),
  onPrem: { ou: orNull(d.ou), syncServer: orNull(d.syncServer), remoteRoutingDomain: orNull(d.remoteRoutingDomain) },
});

/** Suggests an id from a name: "Binnendienst Verkoop" -> "binnendienst-verkoop". */
const idFromName = (name: string) =>
  name
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 50);

/** Mistakes the browser can see before saving; the server checks everything again. */
function localProblems(defaults: DraftDefaults, profiles: DraftProfile[]): string[] {
  const problems: string[] = [];
  const ids = new Set<string>();
  profiles.forEach((p, index) => {
    const label = p.name.trim() || `Profiel ${index + 1}`;
    if (!p.name.trim()) problems.push(`${label}: de naam is verplicht.`);
    if (!ID_PATTERN.test(p.id.trim())) problems.push(`${label}: het id bestaat uit kleine letters, cijfers en streepjes.`);
    else if (ids.has(p.id.trim())) problems.push(`${label}: id '${p.id.trim()}' staat er dubbel in.`);
    ids.add(p.id.trim());
  });
  if (!/^[A-Za-z]{2}$/.test(defaults.usageLocation.trim())) problems.push('Gebruikslocatie: twee letters, zoals NL.');
  const wait = Number(defaults.mailboxWaitMinutes);
  if (!Number.isInteger(wait) || wait < 0 || wait > 30) problems.push('Wachten op mailbox: 0 tot en met 30 minuten.');
  const length = Number(defaults.passwordLength);
  if (!Number.isInteger(length) || length < 12 || length > 64) problems.push('Wachtwoordlengte: 12 tot en met 64 tekens.');
  const tap = Number(defaults.tapLifetimeHours);
  if (!Number.isInteger(tap) || tap < 1 || tap > 24) problems.push('Geldigheid toegangspas: 1 tot en met 24 uur.');
  return problems;
}

/** Unsaved changes per tenant, in memory only. `saved` is the version they were made on. */
const unsaved = new Map<string, { saved: string; defaults: DraftDefaults; profiles: DraftProfile[]; selectedKey: number | null }>();

export function RoleTemplateEditor({ tenant }: Props) {
  const [load, setLoad] = useState<Load>({ kind: 'loading' });
  const [defaults, setDefaults] = useState<DraftDefaults>(toDraftDefaults(null));
  const [profiles, setProfiles] = useState<DraftProfile[]>([]);
  const [fileProblems, setFileProblems] = useState<string[]>([]);
  const [saved, setSaved] = useState<string>('');
  const [selectedKey, setSelectedKey] = useState<number | null>(null);
  const [saving, setSaving] = useState(false);
  const [saveProblems, setSaveProblems] = useState<string[]>([]);
  const [notice, setNotice] = useState<string | null>(null);
  const [reloadCount, setReloadCount] = useState(0);

  useEffect(() => {
    let cancelled = false;
    setLoad({ kind: 'loading' });
    setNotice(null);
    setSaveProblems([]);
    api
      .roleTemplates(tenant.id)
      .then((list) => {
        if (cancelled) return;
        const drafts = list.profiles.map(toDraft);
        const draftDefaults = toDraftDefaults(list.defaults);
        const current = JSON.stringify([draftDefaults, drafts.map(fromDraft)]);
        const kept = unsaved.get(tenant.id);
        // Changes made on an older version would overwrite the newer one: drop them, and say so.
        const restore = kept?.saved === current ? kept : null;
        if (kept && !restore) toast('De functieprofielen zijn intussen gewijzigd; je niet-opgeslagen wijzigingen zijn vervallen.', 'error');
        setProfiles(restore?.profiles ?? drafts);
        setDefaults(restore?.defaults ?? draftDefaults);
        setFileProblems(list.problems);
        setSaved(current);
        setSelectedKey(restore ? restore.selectedKey : (drafts[0]?.key ?? null));
        setLoad({ kind: 'ready' });
      })
      .catch((error: unknown) => {
        if (!cancelled) setLoad({ kind: 'error', message: error instanceof Error ? error.message : 'Laden is mislukt.' });
      });
    return () => {
      cancelled = true;
    };
  }, [tenant.id, reloadCount]);

  const dirty = load.kind === 'ready' && JSON.stringify([defaults, profiles.map(fromDraft)]) !== saved;
  useEffect(() => {
    if (load.kind !== 'ready') return;
    if (dirty) unsaved.set(tenant.id, { saved, defaults, profiles, selectedKey });
    else unsaved.delete(tenant.id);
  }, [load.kind, dirty, tenant.id, saved, defaults, profiles, selectedKey]);
  const problems = useMemo(() => localProblems(defaults, profiles), [defaults, profiles]);
  const selected = profiles.find((p) => p.key === selectedKey) ?? null;

  const updateSelected = (change: Partial<DraftProfile>) =>
    setProfiles((current) => current.map((p) => (p.key === selectedKey ? { ...p, ...change } : p)));

  const addProfile = () => {
    const draft: DraftProfile = {
      key: nextKey++,
      id: '',
      name: '',
      description: '',
      department: '',
      jobTitle: '',
      groups: '',
      licenses: '',
      adGroups: '',
      distributionLists: '',
      teams: '',
      checklist: '',
      sharedMailboxes: [],
    };
    setProfiles((current) => [...current, draft]);
    setSelectedKey(draft.key);
  };

  const removeSelected = () => {
    if (!selected) return;
    const index = profiles.findIndex((p) => p.key === selected.key);
    const rest = profiles.filter((p) => p.key !== selected.key);
    setProfiles(rest);
    setSelectedKey(rest[Math.min(index, rest.length - 1)]?.key ?? null);
  };

  const save = () => {
    if (problems.length > 0 || saving) return;
    setSaving(true);
    setSaveProblems([]);
    setNotice(null);
    api
      .saveRoleTemplates(tenant.id, { defaults: fromDraftDefaults(defaults), profiles: profiles.map(fromDraft) })
      .then((list) => {
        unsaved.delete(tenant.id);
        const drafts = list.profiles.map(toDraft);
        const draftDefaults = toDraftDefaults(list.defaults);
        const keep = profiles.findIndex((p) => p.key === selectedKey);
        setProfiles(drafts);
        setDefaults(draftDefaults);
        setFileProblems(list.problems);
        setSaved(JSON.stringify([draftDefaults, drafts.map(fromDraft)]));
        setSelectedKey(drafts[Math.max(0, keep)]?.key ?? null);
        setNotice(`${drafts.length} functieprofiel(en) opgeslagen in config/roletemplates.json.`);
      })
      .catch((error: unknown) => {
        if (error instanceof ApiError && error.problems.length > 0) {
          setSaveProblems(error.problems.map((p) => p.message));
        } else {
          setSaveProblems([error instanceof Error ? error.message : 'Opslaan is mislukt.']);
        }
      })
      .finally(() => setSaving(false));
  };

  const field = (
    label: string,
    value: string,
    onChange: (value: string) => void,
    options: { placeholder?: string; help?: string; mono?: boolean } = {},
  ) => {
    const id = `rt-${label.replace(/\W+/g, '-').toLowerCase()}`;
    return (
      <div>
        <label htmlFor={id} className="mb-1.5 block text-body font-medium text-fg-2">
          {label}
        </label>
        <input
          id={id}
          type="text"
          value={value}
          placeholder={options.placeholder}
          onChange={(event) => onChange(event.target.value)}
          className={cx(inputClass, 'h-9', options.mono && 'font-mono')}
        />
        {options.help && <p className="mt-1 text-xs text-subtle">{options.help}</p>}
      </div>
    );
  };

  const listField = (label: string, value: string, onChange: (value: string) => void, help: string) => {
    const id = `rt-${label.replace(/\W+/g, '-').toLowerCase()}`;
    return (
      <div>
        <label htmlFor={id} className="mb-1.5 block text-body font-medium text-fg-2">
          {label}
        </label>
        <textarea
          id={id}
          rows={3}
          value={value}
          onChange={(event) => onChange(event.target.value)}
          placeholder="Eén per regel"
          className={cx(inputClass, 'resize-y py-2 font-mono text-body')}
        />
        <p className="mt-1 text-xs text-subtle">{help}</p>
      </div>
    );
  };

  return (
    <section aria-label="Functieprofielen" className="flex min-w-0 flex-1 flex-col">
      <PageHeader
        title="Functieprofielen"
        description={<>{tenant.displayName} · groepen, licenties en mailboxen per functie, voor de onboarding</>}
        actions={
          <>
            {dirty && <span className="text-xs text-muted">Niet opgeslagen</span>}
            {notice && !dirty && (
              <span role="status" className="text-xs text-risk-read">
                {notice}
              </span>
            )}
            <button
              type="button"
              onClick={() => {
                unsaved.delete(tenant.id);
                setReloadCount((count) => count + 1);
              }}
              disabled={!dirty || saving}
              className={buttonClass.secondary}
            >
              <RotateCcw className="size-3.5" aria-hidden="true" />
              Wijzigingen ongedaan maken
            </button>
            <button
              type="button"
              onClick={save}
              disabled={!dirty || saving || problems.length > 0}
              data-tip={problems.length > 0 ? 'Los eerst de problemen op' : undefined}
              className={buttonClass.primary}
            >
              {saving ? (
                <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
              ) : (
                <Save className="size-3.5" aria-hidden="true" />
              )}
              Opslaan
            </button>
          </>
        }
      />

      {load.kind === 'loading' ? (
        <ListSkeleton rows={5} label="Functieprofielen laden…" className="max-w-xl px-6 py-6" />
      ) : load.kind === 'error' ? (
        <ErrorState title="Functieprofielen niet geladen" message={load.message} onRetry={() => setReloadCount((count) => count + 1)} />
      ) : (
        <div className="min-h-0 flex-1 overflow-auto">
          {(fileProblems.length > 0 || saveProblems.length > 0 || (dirty && problems.length > 0)) && (
            <div className="space-y-2 px-6 pt-4">
              {fileProblems.length > 0 && (
                <Banner>
                  <p className="mb-1 font-medium text-fg">roletemplates.json bevat fouten; die profielen staan hier niet.</p>
                  <ul className="list-inside list-disc">
                    {fileProblems.map((problem) => (
                      <li key={problem}>{problem}</li>
                    ))}
                  </ul>
                  <p className="mt-1">Opslaan haalt ze weg uit het bestand. Herstel ze liever eerst in het bestand zelf.</p>
                </Banner>
              )}
              {(saveProblems.length > 0 || (dirty && problems.length > 0)) && (
                <Banner tone="danger">
                  <ul className="list-inside list-disc">
                    {[...problems, ...saveProblems].map((problem) => (
                      <li key={problem}>{problem}</li>
                    ))}
                  </ul>
                </Banner>
              )}
            </div>
          )}

          <details className="mx-5 mt-4 surface rounded-xl">
            <summary className="cursor-pointer rounded-xl px-4 py-2.5 text-body font-medium text-fg-2 hover:text-fg">
              Standaardwaarden van deze tenant
            </summary>
            <div className="grid grid-cols-1 gap-4 border-t border-line-subtle p-4 md:grid-cols-3">
              {field('Gebruikslocatie', defaults.usageLocation, (v) => setDefaults({ ...defaults, usageLocation: v }), {
                help: 'Landcode voor licenties, zoals NL.',
              })}
              {field('UPN-formaat', defaults.upnFormat, (v) => setDefaults({ ...defaults, upnFormat: v }), {
                mono: true,
                help: '{voornaam}, {achternaam} en {v} (eerste letter).',
              })}
              {field('Bedrijfsnaam', defaults.companyName, (v) => setDefaults({ ...defaults, companyName: v }))}
              {field(
                'Wachten op mailbox (minuten)',
                defaults.mailboxWaitMinutes,
                (v) => setDefaults({ ...defaults, mailboxWaitMinutes: v }),
                {
                  help: '0 tot en met 30; daarna Onboarding afronden.',
                },
              )}
              {field('Wachtwoordlengte', defaults.passwordLength, (v) => setDefaults({ ...defaults, passwordLength: v }), {
                help: '12 tot en met 64 tekens.',
              })}
              {field('Geldigheid toegangspas (uren)', defaults.tapLifetimeHours, (v) => setDefaults({ ...defaults, tapLifetimeHours: v }), {
                help: '1 tot en met 24, vanaf de startdatum; het TAP-beleid van de tenant kan korter zijn.',
              })}
              {listField(
                'Checklist onboarding',
                defaults.onboardingChecklist,
                (v) => setDefaults({ ...defaults, onboardingChecklist: v }),
                'Taken die elke onboarding krijgt, zoals laptop klaarzetten.',
              )}
              {listField(
                'Checklist offboarding',
                defaults.offboardingChecklist,
                (v) => setDefaults({ ...defaults, offboardingChecklist: v }),
                'Taken die elke offboarding krijgt, zoals laptop en pasje innemen.',
              )}
              {tenant.isHybrid && (
                <>
                  {field('OU voor nieuwe accounts', defaults.ou, (v) => setDefaults({ ...defaults, ou: v }), {
                    mono: true,
                    placeholder: 'OU=Medewerkers,DC=contoso,DC=local',
                  })}
                  {field('Entra Connect-server', defaults.syncServer, (v) => setDefaults({ ...defaults, syncServer: v }), { mono: true })}
                  {field(
                    'Routeringsdomein (Exchange hybride)',
                    defaults.remoteRoutingDomain,
                    (v) => setDefaults({ ...defaults, remoteRoutingDomain: v }),
                    {
                      mono: true,
                      placeholder: 'contoso.mail.onmicrosoft.com',
                    },
                  )}
                </>
              )}
            </div>
          </details>

          <div className="flex min-h-0 gap-0 p-5">
            <div className="w-64 shrink-0 pr-4">
              <ul className="space-y-0.5" aria-label="Functieprofielen">
                {profiles.map((p) => (
                  <li key={p.key}>
                    <button
                      type="button"
                      onClick={() => setSelectedKey(p.key)}
                      aria-current={p.key === selectedKey ? 'true' : undefined}
                      className={cx(
                        'relative flex w-full flex-col items-start rounded-lg px-3 py-2 text-left transition',
                        p.key === selectedKey ? 'bg-raised-2 text-fg' : 'text-fg-3 hover:bg-raised',
                      )}
                    >
                      <span className="truncate text-body font-medium">{p.name || 'Nieuw profiel'}</span>
                      <span className="truncate font-mono text-meta text-subtle">{p.id || '(geen id)'}</span>
                    </button>
                  </li>
                ))}
              </ul>
              <button
                type="button"
                onClick={addProfile}
                className="mt-2 flex h-8 w-full items-center justify-center gap-1.5 rounded-lg border border-dashed border-line text-xs text-fg-3 transition hover:border-accent/60 hover:text-fg"
              >
                <Plus className="size-3.5" aria-hidden="true" />
                Nieuw profiel
              </button>
            </div>

            <div className="min-w-0 flex-1 border-l border-line-subtle pl-5">
              {!selected ? (
                <EmptyState icon={UserCog} title="Geen functieprofielen">
                  Maak een profiel per functie: welke groepen (en daarmee licenties), Teams, distributielijsten en gedeelde mailboxen een
                  nieuwe medewerker krijgt.
                </EmptyState>
              ) : (
                <div className="max-w-3xl space-y-4">
                  <ProfileSection title="Profiel">
                    <div className="grid grid-cols-1 gap-4 md:grid-cols-2">
                      {field('Naam', selected.name, (v) =>
                        updateSelected({
                          name: v,
                          // A new profile follows its name until the id is typed by hand.
                          ...(selected.id === '' || selected.id === idFromName(selected.name) ? { id: idFromName(v) } : {}),
                        }),
                      )}
                      {field('Id', selected.id, (v) => updateSelected({ id: v }), {
                        mono: true,
                        help: 'Kleine letters, cijfers en streepjes. Wijzig je dit, pas dan ook eigen scripts aan die het id gebruiken.',
                      })}
                      {field('Omschrijving', selected.description, (v) => updateSelected({ description: v }))}
                      <div />
                      {field('Afdeling', selected.department, (v) => updateSelected({ department: v }))}
                      {field('Functie', selected.jobTitle, (v) => updateSelected({ jobTitle: v }))}
                    </div>
                  </ProfileSection>
                  <ProfileSection title="Toegang en checklist">
                    <div className="grid grid-cols-1 gap-4 md:grid-cols-2">
                      {listField(
                        'Groepen',
                        selected.groups,
                        (v) => updateSelected({ groups: v }),
                        'Cloudgroepen, ook voor licenties via groepen. Naam, e-mailadres of object-ID.',
                      )}
                      {listField(
                        'Licenties (direct)',
                        selected.licenses,
                        (v) => updateSelected({ licenses: v }),
                        'Alleen zonder licenties via groepen (Entra ID P1). SKU, zoals SPB of O365_BUSINESS_PREMIUM.',
                      )}
                      {listField('Teams', selected.teams, (v) => updateSelected({ teams: v }), 'Naam of object-ID van het team.')}
                      {listField(
                        'Distributielijsten',
                        selected.distributionLists,
                        (v) => updateSelected({ distributionLists: v }),
                        'E-mailadres van de lijst.',
                      )}
                      {listField(
                        'Checklist (extra)',
                        selected.checklist,
                        (v) => updateSelected({ checklist: v }),
                        'Taken voor deze functie, bovenop de checklist onboarding.',
                      )}
                      {tenant.isHybrid &&
                        listField(
                          'AD-groepen',
                          selected.adGroups,
                          (v) => updateSelected({ adGroups: v }),
                          'Groepen in on-prem AD (hybride tenants).',
                        )}
                    </div>
                  </ProfileSection>

                  <fieldset className="surface rounded-xl p-4">
                    <legend className="eyebrow float-left mb-3 w-full">Gedeelde mailboxen</legend>
                    <div className="space-y-1.5">
                      {selected.sharedMailboxes.map((m, index) => (
                        <div key={index} className="flex items-center gap-3">
                          <input
                            type="text"
                            aria-label={`Gedeelde mailbox ${index + 1}`}
                            value={m.mailbox}
                            placeholder="info@contoso.nl"
                            onChange={(event) =>
                              updateSelected({
                                sharedMailboxes: selected.sharedMailboxes.map((x, i) =>
                                  i === index ? { ...x, mailbox: event.target.value } : x,
                                ),
                              })
                            }
                            className={cx(inputClass, 'h-9 flex-1 font-mono text-body')}
                          />
                          <label className="flex shrink-0 items-center gap-1.5 text-xs text-fg-3">
                            <input
                              type="checkbox"
                              checked={m.sendAs}
                              onChange={(event) =>
                                updateSelected({
                                  sharedMailboxes: selected.sharedMailboxes.map((x, i) =>
                                    i === index ? { ...x, sendAs: event.target.checked } : x,
                                  ),
                                })
                              }
                              className="accent-accent"
                            />
                            Verzenden als
                          </label>
                          <button
                            type="button"
                            aria-label={`Gedeelde mailbox ${index + 1} verwijderen`}
                            onClick={() => updateSelected({ sharedMailboxes: selected.sharedMailboxes.filter((_, i) => i !== index) })}
                            className="rounded-md p-1.5 text-subtle transition hover:bg-raised hover:text-risk-destructive"
                          >
                            <Trash2 className="size-3.5" aria-hidden="true" />
                          </button>
                        </div>
                      ))}
                      <button
                        type="button"
                        onClick={() => updateSelected({ sharedMailboxes: [...selected.sharedMailboxes, { mailbox: '', sendAs: false }] })}
                        className="flex h-7 items-center gap-1.5 rounded-md px-2 text-xs text-muted transition hover:bg-raised hover:text-fg"
                      >
                        <Plus className="size-3.5" aria-hidden="true" />
                        Mailbox toevoegen
                      </button>
                      <p className="text-xs text-subtle">
                        Volledige toegang (met automatische koppeling in Outlook); vink aan voor ook Verzenden als.
                      </p>
                    </div>
                  </fieldset>

                  <div className="flex items-center justify-between gap-4 pt-1">
                    <p className="text-xs text-subtle">
                      JorShell controleert groepen, lijsten en mailboxen bij elke onboarding, vóór de eerste wijziging.
                    </p>
                    <button type="button" onClick={removeSelected} className={buttonClass.dangerOutline}>
                      <Trash2 className="size-3.5" aria-hidden="true" />
                      Profiel verwijderen
                    </button>
                  </div>
                </div>
              )}
            </div>
          </div>
        </div>
      )}
    </section>
  );
}

/** A group of fields in the profile form, as one card. */
function ProfileSection({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="surface rounded-xl p-4">
      <h3 className="eyebrow mb-3">{title}</h3>
      {children}
    </section>
  );
}
