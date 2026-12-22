import { useEffect, useMemo, useRef, useState, type FormEvent, type ReactNode } from 'react';
import { KeyRound, LoaderCircle, Save, UserRound, type LucideIcon } from 'lucide-react';
import { api, ApiError } from '../api';
import type { AuthMode, CertificateInfo, FoundTenant, Tenant, TenantProfile } from '../types';
import { formatDate } from '../lib/connection';
import { cx, safeColor } from '../lib/util';
import { TenantChip } from './Badges';
import { inputClass } from './ParameterField';
import { TenantDiscovery } from './TenantDiscovery';
import { Banner, buttonClass } from './ui';
import { toast } from '../lib/toast';

const SWATCHES = [
  '#3B82F6',
  '#14B8A6',
  '#22C55E',
  '#84CC16',
  '#EAB308',
  '#F97316',
  '#EF4444',
  '#EC4899',
  '#D946EF',
  '#8B5CF6',
  '#06B6D4',
  '#94A3B8',
];

const GUID = /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/;
const SLUG = /^[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9])$/;
const DOMAIN = /^(?=.{4,253}$)([a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,63}$/;
const HOST = /^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$/;
const THUMBPRINT = /^[0-9a-fA-F]{40}$/;
const HEX = /^#[0-9a-fA-F]{6}$/;
const UPN = /^[^@\s]+@([a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/i;

interface FormState {
  id: string;
  displayName: string;
  tenantId: string;
  primaryDomain: string;
  initialDomain: string;
  accentColor: string;
  authMode: AuthMode;
  signInAccount: string;
  isHybrid: boolean;
  readerAppId: string;
  readerThumbprint: string;
  operatorAppId: string;
  operatorThumbprint: string;
  adServer: string;
  adCredentialSecretName: string;
  exchangeHybrid: boolean;
  exchangeServer: string;
  notes: string;
}

function toForm(tenant: Tenant | null): FormState {
  return {
    id: tenant?.id ?? '',
    displayName: tenant?.displayName ?? '',
    tenantId: tenant?.tenantId ?? '',
    primaryDomain: tenant?.primaryDomain ?? '',
    initialDomain: tenant?.initialDomain ?? '',
    accentColor: tenant?.accentColor ?? SWATCHES[0],
    authMode: tenant?.authMode ?? 'delegated',
    signInAccount: tenant?.signInAccount ?? '',
    isHybrid: tenant?.isHybrid ?? false,
    readerAppId: tenant?.apps.reader?.appId ?? '',
    readerThumbprint: tenant?.apps.reader?.certThumbprint ?? '',
    operatorAppId: tenant?.apps.operator?.appId ?? '',
    operatorThumbprint: tenant?.apps.operator?.certThumbprint ?? '',
    adServer: tenant?.adServer ?? '',
    adCredentialSecretName: tenant?.adCredentialSecretName ?? '',
    exchangeHybrid: tenant?.exchangeHybrid ?? false,
    exchangeServer: tenant?.exchangeServer ?? '',
    notes: tenant?.notes ?? '',
  };
}

const orNull = (value: string) => (value.trim() === '' ? null : value.trim());
const cleanThumbprint = (value: string) => value.replace(/[\s:]/g, '').toUpperCase();

function toProfile(form: FormState): TenantProfile {
  const app = (appId: string, thumbprint: string) =>
    appId.trim() === '' && thumbprint.trim() === ''
      ? null
      : { appId: appId.trim().toLowerCase(), certThumbprint: cleanThumbprint(thumbprint) };
  return {
    id: form.id.trim(),
    displayName: form.displayName.trim(),
    tenantId: form.tenantId.trim().toLowerCase(),
    primaryDomain: form.primaryDomain.trim().toLowerCase(),
    initialDomain: orNull(form.initialDomain.toLowerCase()),
    accentColor: form.accentColor.toUpperCase(),
    authMode: form.authMode,
    signInAccount: orNull(form.signInAccount.toLowerCase()),
    isHybrid: form.isHybrid,
    apps: { reader: app(form.readerAppId, form.readerThumbprint), operator: app(form.operatorAppId, form.operatorThumbprint) },
    adServer: form.isHybrid ? orNull(form.adServer) : null,
    adCredentialSecretName: form.isHybrid ? orNull(form.adCredentialSecretName) : null,
    exchangeHybrid: form.isHybrid && form.exchangeHybrid,
    exchangeServer: form.isHybrid && form.exchangeHybrid ? orNull(form.exchangeServer) : null,
    notes: orNull(form.notes),
  };
}

/** Same rules as Test-JorTenantProfile, for immediate feedback. The server checks again. */
function validate(form: FormState): Record<string, string> {
  const errors: Record<string, string> = {};
  if (!SLUG.test(form.id.trim())) errors.id = '2 tot 40 kleine letters, cijfers of koppeltekens.';
  if (form.displayName.trim() === '' || form.displayName.trim().length > 60) errors.displayName = 'Verplicht, maximaal 60 tekens.';
  if (!GUID.test(form.tenantId.trim())) errors.tenantId = 'Vul de tenant-ID (GUID) in.';
  if (!DOMAIN.test(form.primaryDomain.trim())) errors.primaryDomain = 'Vul een geldige domeinnaam in.';
  if (form.initialDomain.trim() !== '' && !/\.onmicrosoft\.com$/i.test(form.initialDomain.trim()))
    errors.initialDomain = 'Moet eindigen op .onmicrosoft.com.';
  if (!HEX.test(form.accentColor)) errors.accentColor = 'Gebruik de vorm #RRGGBB.';
  const account = form.signInAccount.trim();
  if (account !== '' && (account.length > 113 || !UPN.test(account))) errors.signInAccount = 'Vul een account in de vorm naam@domein in.';
  if (form.authMode === 'app' && form.readerAppId.trim() === '' && form.readerThumbprint.trim() === '')
    errors['apps.reader.appId'] = 'Vul de Reader-app in, of kies Eigen account.';
  for (const role of ['reader', 'operator'] as const) {
    const appId = role === 'reader' ? form.readerAppId : form.operatorAppId;
    const thumbprint = role === 'reader' ? form.readerThumbprint : form.operatorThumbprint;
    if (appId.trim() === '' && thumbprint.trim() === '') continue;
    if (!GUID.test(appId.trim())) errors[`apps.${role}.appId`] = 'App-ID (client-ID) moet een GUID zijn.';
    if (!THUMBPRINT.test(cleanThumbprint(thumbprint))) errors[`apps.${role}.certThumbprint`] = '40 hexadecimale tekens.';
  }
  if (form.readerAppId.trim() !== '' && form.readerAppId.trim().toLowerCase() === form.operatorAppId.trim().toLowerCase())
    errors['apps.operator.appId'] = 'Reader en Operator moeten verschillende app-registraties zijn.';
  if (form.readerThumbprint.trim() !== '' && cleanThumbprint(form.readerThumbprint) === cleanThumbprint(form.operatorThumbprint))
    errors['apps.operator.certThumbprint'] = 'Reader en Operator hebben elk een eigen certificaat nodig.';
  if (form.isHybrid) {
    if (form.adServer.trim() !== '' && !HOST.test(form.adServer.trim())) errors.adServer = 'Geldige hostnaam of FQDN.';
    if (form.adCredentialSecretName.trim() !== '' && !/^[\w.-]{1,128}$/.test(form.adCredentialSecretName.trim()))
      errors.adCredentialSecretName = 'Alleen letters, cijfers, punt, koppel- en onderstreepteken.';
    if (form.exchangeHybrid && !HOST.test(form.exchangeServer.trim())) errors.exchangeServer = 'Vul de Exchange-server in.';
  }
  if (form.notes.length > 500) errors.notes = 'Maximaal 500 tekens.';
  return errors;
}

function slugify(text: string): string {
  return text
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 40)
    .replace(/-+$/g, '');
}

interface Props {
  tenant: Tenant | null;
  onSaved: (tenant: Tenant) => void;
  onCancel?: () => void;
}

/** Unsaved input per tenant ('' = a new one), in memory only. `base` is the profile it was typed over. */
const drafts = new Map<string, { base: string; form: FormState; idTouched: boolean }>();

export function TenantForm({ tenant, onSaved, onCancel }: Props) {
  const isNew = tenant === null;
  const draftKey = tenant?.id ?? '';
  const base = JSON.stringify(toForm(tenant));
  const [draft] = useState(() => {
    const found = drafts.get(draftKey);
    return found?.base === base ? found : null;
  });
  const [form, setForm] = useState<FormState>(() => draft?.form ?? toForm(tenant));
  const [idTouched, setIdTouched] = useState(draft?.idTouched ?? !isNew);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [certificates, setCertificates] = useState<CertificateInfo[]>([]);
  // Sign-in of "Aanmelden en invullen" that the server keeps for this form until it is saved.
  const discovery = useRef<{ active: boolean; tenantId: string | null }>({ active: false, tenantId: null });

  useEffect(() => {
    if (JSON.stringify(form) === base) drafts.delete(draftKey);
    else drafts.set(draftKey, { base, form, idTouched });
  }, [form, idTouched, base, draftKey]);

  const cancel = () => {
    drafts.delete(draftKey);
    onCancel?.();
  };

  // Leaving the form without saving: let the server forget that sign-in.
  useEffect(
    () => () => {
      if (discovery.current.active) api.cancelDiscovery().catch(() => undefined);
    },
    [],
  );

  const applyFound = (found: FoundTenant, existing: Tenant | null) => {
    if (existing) {
      discovery.current = { active: false, tenantId: null };
      return;
    }
    discovery.current = { active: true, tenantId: found.tenantId };
    setForm((current) => ({
      ...current,
      displayName: found.displayName.slice(0, 60),
      id: idTouched ? current.id : slugify(found.displayName),
      tenantId: found.tenantId,
      primaryDomain: found.primaryDomain ?? current.primaryDomain,
      initialDomain: found.initialDomain ?? '',
      authMode: 'delegated',
      signInAccount: found.account,
      isHybrid: current.isHybrid || found.onPremisesSyncEnabled,
    }));
    setErrors({});
    setFormError(null);
  };

  useEffect(() => {
    let cancelled = false;
    api
      .certificates()
      .then((list) => {
        if (!cancelled) setCertificates(list);
      })
      .catch(() => {
        // The list is only a convenience: the thumbprint can still be typed.
      });
    return () => {
      cancelled = true;
    };
  }, []);

  const set = <K extends keyof FormState>(key: K, value: FormState[K]) => {
    setForm((current) => {
      const next = { ...current, [key]: value };
      if (key === 'displayName' && !idTouched) {
        next.id = slugify(String(value));
      }
      return next;
    });
  };

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    const found = validate(form);
    setErrors(found);
    setFormError(null);
    if (Object.keys(found).length > 0) {
      setFormError('Controleer de gemarkeerde velden.');
      return;
    }
    setSaving(true);
    try {
      const profile = toProfile(form);
      const saved = isNew ? await api.createTenant(profile) : await api.updateTenant(tenant.id, profile);
      drafts.delete(draftKey);
      // The server hands the sign-in to the new profile when the tenant ID matches; otherwise it can go.
      if (discovery.current.active && discovery.current.tenantId !== saved.tenantId) api.cancelDiscovery().catch(() => undefined);
      discovery.current = { active: false, tenantId: null };
      toast(isNew ? `Tenant ${saved.displayName} toegevoegd` : `Wijzigingen in ${saved.displayName} opgeslagen`);
      onSaved(saved);
    } catch (error) {
      if (error instanceof ApiError) {
        const fieldErrors: Record<string, string> = {};
        for (const problem of error.problems) fieldErrors[problem.field] = problem.message;
        setErrors(fieldErrors);
        setFormError(error.message);
      } else {
        setFormError('Opslaan mislukt.');
      }
    } finally {
      setSaving(false);
    }
  };

  // App fields stay in the profile when you switch to your own account; show them again if they need fixing.
  const showApps = form.authMode === 'app' || Object.keys(errors).some((key) => key.startsWith('apps.'));

  const preview = useMemo(
    () => ({ displayName: form.displayName.trim() || 'Nieuwe tenant', accentColor: safeColor(form.accentColor) }),
    [form.displayName, form.accentColor],
  );

  return (
    <form onSubmit={submit} noValidate className="flex min-h-0 flex-1 flex-col">
      <div className="flex items-center justify-between gap-3 border-b border-line-subtle px-6 py-4">
        <div>
          <h2 className="text-card-title font-semibold text-fg">{isNew ? 'Tenant toevoegen' : `${tenant.displayName} bewerken`}</h2>
          <p className="mt-0.5 text-xs text-muted">
            {isNew
              ? 'Meld je aan om de gegevens automatisch in te vullen, of vul ze zelf in. Een app-registratie is niet nodig.'
              : 'Het id blijft gelijk: run-historie en audit verwijzen ernaar.'}
          </p>
        </div>
        <TenantChip tenant={preview} />
      </div>

      <div className="min-h-0 flex-1 space-y-6 overflow-y-auto px-6 py-5">
        {formError && <Banner tone="danger">{formError}</Banner>}

        {isNew && (
          <TenantDiscovery
            onStart={() => {
              discovery.current = { active: true, tenantId: null };
            }}
            onFound={applyFound}
            onReset={() => {
              discovery.current = { active: false, tenantId: null };
            }}
            onOpenExisting={onSaved}
          />
        )}

        <Section title="Tenant">
          <div className="grid gap-4 md:grid-cols-2">
            <Field label="Weergavenaam" name="displayName" required error={errors.displayName}>
              <input
                id="displayName"
                value={form.displayName}
                onChange={(e) => set('displayName', e.target.value)}
                className={cx(inputClass, 'h-9')}
                aria-invalid={Boolean(errors.displayName) || undefined}
              />
            </Field>
            <Field
              label="Id"
              name="id"
              required
              error={errors.id}
              hint={isNew ? 'Korte naam in mappen en de audit.' : 'Kan niet worden gewijzigd.'}
            >
              <input
                id="id"
                value={form.id}
                disabled={!isNew}
                onChange={(e) => {
                  setIdTouched(true);
                  set('id', e.target.value.toLowerCase());
                }}
                className={cx(inputClass, 'h-9 font-mono disabled:opacity-50')}
                aria-invalid={Boolean(errors.id) || undefined}
              />
            </Field>
            <Field label="Tenant-ID" name="tenantId" required error={errors.tenantId} hint="Entra ID → Overzicht → Tenant-ID">
              <input
                id="tenantId"
                value={form.tenantId}
                onChange={(e) => set('tenantId', e.target.value)}
                placeholder="00000000-0000-0000-0000-000000000000"
                className={cx(inputClass, 'h-9 font-mono')}
                aria-invalid={Boolean(errors.tenantId) || undefined}
              />
            </Field>
            <Field label="Primair domein" name="primaryDomain" required error={errors.primaryDomain}>
              <input
                id="primaryDomain"
                value={form.primaryDomain}
                onChange={(e) => set('primaryDomain', e.target.value)}
                placeholder="contoso.nl"
                className={cx(inputClass, 'h-9')}
                aria-invalid={Boolean(errors.primaryDomain) || undefined}
              />
            </Field>
            <Field label="Initieel domein" name="initialDomain" error={errors.initialDomain} hint="Nodig voor Exchange Online (app-only).">
              <input
                id="initialDomain"
                value={form.initialDomain}
                onChange={(e) => set('initialDomain', e.target.value)}
                placeholder="contoso.onmicrosoft.com"
                className={cx(inputClass, 'h-9')}
                aria-invalid={Boolean(errors.initialDomain) || undefined}
              />
            </Field>
            <Field label="Accentkleur" name="accentColor" error={errors.accentColor} hint="Altijd zichtbaar zolang deze tenant actief is.">
              <div className="flex items-center gap-2">
                <input
                  id="accentColor"
                  value={form.accentColor}
                  onChange={(e) => set('accentColor', e.target.value)}
                  className={cx(inputClass, 'h-9 w-28! shrink-0 font-mono')}
                  aria-invalid={Boolean(errors.accentColor) || undefined}
                />
                <div className="grid grid-cols-6 gap-1.5" role="radiogroup" aria-label="Kleur kiezen">
                  {SWATCHES.map((color) => (
                    <button
                      key={color}
                      type="button"
                      role="radio"
                      aria-checked={form.accentColor.toUpperCase() === color}
                      aria-label={color}
                      onClick={() => set('accentColor', color)}
                      className={cx(
                        'size-5 rounded-full ring-offset-2 ring-offset-panel transition',
                        form.accentColor.toUpperCase() === color ? 'ring-2 ring-fg' : 'hover:scale-110',
                      )}
                      style={{ backgroundColor: color }}
                    />
                  ))}
                </div>
              </div>
            </Field>
          </div>
        </Section>

        <Section title="Verbinden" description="Hoe JorShell met deze tenant verbindt. Je kunt dit later wijzigen.">
          <div role="radiogroup" aria-label="Manier van verbinden" className="grid gap-3 md:grid-cols-2">
            <ModeOption
              mode="delegated"
              current={form.authMode}
              icon={UserRound}
              title="Eigen account (aanbevolen)"
              onSelect={(mode) => set('authMode', mode)}
            >
              Je meldt je per JorShell-sessie aan met je beheerdersaccount van deze klant. Er komt geen app-registratie bij; wat je mag,
              volgt je rollen (ook via PIM).
            </ModeOption>
            <ModeOption
              mode="app"
              current={form.authMode}
              icon={KeyRound}
              title="App-registratie"
              onSelect={(mode) => set('authMode', mode)}
            >
              JorShell-Reader en JorShell-Operator met een certificaat op deze computer. Aanmaken met setup/New-JorShellTenantApp.ps1.
            </ModeOption>
          </div>
          {form.authMode === 'delegated' && (
            <div className="mt-4 max-w-md">
              <Field
                label="Beheerdersaccount"
                name="signInAccount"
                error={errors.signInAccount}
                hint="Optioneel. Wordt voorgesteld bij het aanmelden; JorShell waarschuwt als je met een ander account aanmeldt."
              >
                <input
                  id="signInAccount"
                  type="email"
                  autoComplete="off"
                  value={form.signInAccount}
                  onChange={(e) => set('signInAccount', e.target.value)}
                  placeholder="beheerder@klant.onmicrosoft.com"
                  className={cx(inputClass, 'h-9')}
                  aria-invalid={Boolean(errors.signInAccount) || undefined}
                />
              </Field>
            </div>
          )}
        </Section>

        {showApps && (
          <Section
            title="App-registraties"
            description="Lezen gebeurt altijd met de Reader-app; wijzigen alleen met de Operator-app. Het certificaat staat in Cert:\CurrentUser\My."
          >
            <datalist id="jorshell-certificates">
              {certificates.map((certificate) => (
                <option key={certificate.thumbprint} value={certificate.thumbprint}>
                  {`${certificate.subject} · geldig tot ${formatDate(certificate.notAfter)}`}
                </option>
              ))}
            </datalist>
            <div className="grid gap-4 md:grid-cols-2">
              {(['reader', 'operator'] as const).map((role) => {
                const appKey = role === 'reader' ? 'readerAppId' : 'operatorAppId';
                const thumbKey = role === 'reader' ? 'readerThumbprint' : 'operatorThumbprint';
                const match = certificates.find((c) => c.thumbprint === cleanThumbprint(form[thumbKey]));
                return (
                  <fieldset key={role} className="space-y-3 rounded-lg border border-line-subtle bg-canvas/50 p-3.5">
                    <legend className="px-1 text-body font-semibold text-fg-2">
                      {role === 'reader' ? 'JorShell-Reader (lezen)' : 'JorShell-Operator (wijzigen)'}
                    </legend>
                    <Field label="App-ID (client-ID)" name={`apps.${role}.appId`} error={errors[`apps.${role}.appId`]}>
                      <input
                        id={`apps.${role}.appId`}
                        value={form[appKey]}
                        onChange={(e) => set(appKey, e.target.value)}
                        className={cx(inputClass, 'h-9 font-mono')}
                        aria-invalid={Boolean(errors[`apps.${role}.appId`]) || undefined}
                      />
                    </Field>
                    <Field
                      label="Certificaat-thumbprint"
                      name={`apps.${role}.certThumbprint`}
                      error={errors[`apps.${role}.certThumbprint`]}
                    >
                      <input
                        id={`apps.${role}.certThumbprint`}
                        list="jorshell-certificates"
                        value={form[thumbKey]}
                        onChange={(e) => set(thumbKey, e.target.value)}
                        placeholder="Kies of plak een thumbprint"
                        className={cx(inputClass, 'h-9 font-mono text-xs')}
                        aria-invalid={Boolean(errors[`apps.${role}.certThumbprint`]) || undefined}
                      />
                    </Field>
                    {form[thumbKey].trim() !== '' && (
                      <p className="flex items-start gap-1.5 text-meta leading-relaxed text-muted">
                        <KeyRound className="mt-px size-3.5 shrink-0" aria-hidden="true" />
                        {match ? (
                          <span>
                            {match.subject} · geldig tot {formatDate(match.notAfter)}
                            {match.daysRemaining < 30 && (
                              <span className="text-risk-change"> · verloopt over {match.daysRemaining} dagen</span>
                            )}
                          </span>
                        ) : (
                          <span className="text-risk-change">Niet gevonden in Cert:\CurrentUser\My op deze computer.</span>
                        )}
                      </p>
                    )}
                  </fieldset>
                );
              })}
            </div>
          </Section>
        )}

        <Section
          title="Hybride"
          description="On-premises AD en Exchange hybrid. Inloggegevens staan in SecretManagement, nooit in dit profiel."
        >
          <Toggle
            label="Hybride tenant (on-premises AD)"
            checked={form.isHybrid}
            onChange={(value) => set('isHybrid', value)}
            error={errors.isHybrid}
          />
          {form.isHybrid && (
            <div className="mt-4 grid gap-4 md:grid-cols-2">
              <Field label="AD-server" name="adServer" error={errors.adServer} hint="Domeincontroller met ADWS (poort 9389).">
                <input
                  id="adServer"
                  value={form.adServer}
                  onChange={(e) => set('adServer', e.target.value)}
                  placeholder="dc01.contoso.local"
                  className={cx(inputClass, 'h-9')}
                  aria-invalid={Boolean(errors.adServer) || undefined}
                />
              </Field>
              <Field
                label="Naam van het secret"
                name="adCredentialSecretName"
                error={errors.adCredentialSecretName}
                hint="PSCredential in SecretManagement."
              >
                <input
                  id="adCredentialSecretName"
                  value={form.adCredentialSecretName}
                  onChange={(e) => set('adCredentialSecretName', e.target.value)}
                  placeholder="jorshell-contoso-ad"
                  className={cx(inputClass, 'h-9 font-mono')}
                  aria-invalid={Boolean(errors.adCredentialSecretName) || undefined}
                />
              </Field>
              <div className="md:col-span-2">
                <Toggle
                  label="Exchange hybrid (mailboxen via Enable-RemoteMailbox)"
                  checked={form.exchangeHybrid}
                  onChange={(value) => set('exchangeHybrid', value)}
                />
              </div>
              {form.exchangeHybrid && (
                <Field label="Exchange-server" name="exchangeServer" required error={errors.exchangeServer}>
                  <input
                    id="exchangeServer"
                    value={form.exchangeServer}
                    onChange={(e) => set('exchangeServer', e.target.value)}
                    placeholder="exch01.contoso.local"
                    className={cx(inputClass, 'h-9')}
                    aria-invalid={Boolean(errors.exchangeServer) || undefined}
                  />
                </Field>
              )}
            </div>
          )}
        </Section>

        <Section title="Notities">
          <Field label="Notities" name="notes" error={errors.notes} hint="Geen wachtwoorden of andere secrets.">
            <textarea
              id="notes"
              rows={3}
              value={form.notes}
              onChange={(e) => set('notes', e.target.value)}
              className={cx(inputClass, 'resize-y py-2')}
              aria-invalid={Boolean(errors.notes) || undefined}
            />
          </Field>
        </Section>
      </div>

      <div className="flex justify-end gap-2 border-t border-line px-6 py-3.5">
        {onCancel && (
          <button type="button" onClick={cancel} className={buttonClass.secondary}>
            Annuleren
          </button>
        )}
        <button type="submit" disabled={saving} className={cx(buttonClass.primary, 'disabled:cursor-wait')}>
          {saving ? (
            <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
          ) : (
            <Save className="size-3.5" aria-hidden="true" />
          )}
          {isNew ? 'Tenant toevoegen' : 'Opslaan'}
        </button>
      </div>
    </form>
  );
}

function ModeOption({
  mode,
  current,
  icon: Icon,
  title,
  onSelect,
  children,
}: {
  mode: AuthMode;
  current: AuthMode;
  icon: LucideIcon;
  title: string;
  onSelect: (mode: AuthMode) => void;
  children: ReactNode;
}) {
  const selected = mode === current;
  return (
    <button
      type="button"
      role="radio"
      aria-checked={selected}
      onClick={() => onSelect(mode)}
      className={cx(
        'flex items-start gap-3 rounded-lg border p-3.5 text-left transition',
        selected ? 'border-accent/70 bg-accent/8' : 'border-line-subtle bg-canvas/50 hover:border-line-strong',
      )}
    >
      <span
        aria-hidden="true"
        className={cx(
          'mt-0.5 grid size-4 shrink-0 place-items-center rounded-full ring-1 ring-inset',
          selected ? 'ring-accent' : 'ring-subtle',
        )}
      >
        {selected && <span className="size-2 rounded-full bg-accent" />}
      </span>
      <span className="min-w-0">
        <span className="flex items-center gap-1.5 text-body font-semibold text-fg">
          <Icon className="size-3.5 text-muted" aria-hidden="true" />
          {title}
        </span>
        <span className="mt-1 block text-xs leading-relaxed text-muted">{children}</span>
      </span>
    </button>
  );
}

function Section({ title, description, children }: { title: string; description?: string; children: ReactNode }) {
  return (
    <section>
      <h3 className="eyebrow">{title}</h3>
      {description && <p className="mt-1 text-xs text-muted">{description}</p>}
      <div className="mt-3">{children}</div>
    </section>
  );
}

function Field({
  label,
  name,
  required,
  error,
  hint,
  children,
}: {
  label: string;
  name: string;
  required?: boolean;
  error?: string;
  hint?: string;
  children: ReactNode;
}) {
  return (
    <div>
      <label htmlFor={name} className="mb-1.5 block text-body font-medium text-fg-2">
        {/* The space keeps the spoken name in two words: "Naam verplicht". */}
        {label}{' '}
        {required && (
          <span className="text-accent" aria-label="verplicht">
            *
          </span>
        )}
      </label>
      {children}
      {error ? <p className="mt-1 text-xs text-risk-destructive">{error}</p> : hint && <p className="mt-1 text-meta text-subtle">{hint}</p>}
    </div>
  );
}

function Toggle({
  label,
  checked,
  onChange,
  error,
}: {
  label: string;
  checked: boolean;
  onChange: (value: boolean) => void;
  error?: string;
}) {
  return (
    <div>
      <button
        type="button"
        role="switch"
        aria-checked={checked}
        onClick={() => onChange(!checked)}
        className="flex items-center gap-3 text-left text-body text-fg-2"
      >
        <span
          className={cx('relative inline-flex h-5 w-9 shrink-0 items-center rounded-full transition', checked ? 'bg-accent' : 'bg-line')}
        >
          <span
            className={cx(
              'inline-block size-4 rounded-full bg-fg shadow transition duration-200 ease-out',
              checked ? 'translate-x-[18px]' : 'translate-x-0.5',
            )}
          />
        </span>
        {label}
      </button>
      {error && <p className="mt-1 text-xs text-risk-destructive">{error}</p>}
    </div>
  );
}
