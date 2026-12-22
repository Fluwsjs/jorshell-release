import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import {
  ArrowRight,
  Check,
  ChevronDown,
  CircleAlert,
  CircleCheck,
  Copy,
  History,
  Info,
  LoaderCircle,
  LogIn,
  RefreshCw,
  ShieldAlert,
  TriangleAlert,
  UserSearch,
  type LucideIcon,
} from 'lucide-react';
import { Avatar, badgeClass, buttonClass, fieldClass, menuItemClass, PageHeader, popoverClass, toneClass } from './ui';
import { ApiError, api } from '../api';
import type {
  ActionManifest,
  AuditEntry,
  Dossier,
  FindingSeverity360,
  Row,
  Tenant,
  UserFinding,
  UserOverview as Overview,
  UserSignIn,
} from '../types';
import { formatDate, formatDateTime } from '../lib/connection';
import { usePopover } from '../lib/usePopover';
import { cx, flash } from '../lib/util';
import { DirectoryPicker } from './DirectoryPicker';
import { EmptyState } from './EmptyState';
import { RESULTS } from './AuditLog';
import { ListSkeleton, Skeleton } from './Table';
import { formatDay, KIND_LABEL } from './DossierView';
import { copyText } from '../lib/toast';

interface Props {
  tenant: Tenant;
  actions: ActionManifest[];
  /** The user to open with (from the view state). */
  user: string | undefined;
  onUserChange: (user: string | undefined) => void;
  onOpenAction: (actionId: string, values: Record<string, unknown>) => void;
  onOpenRun: (runId: string) => void;
  onOpenDossiers: () => void;
  onSignIn: () => void;
}

type Load =
  { kind: 'idle' } | { kind: 'loading' } | { kind: 'error'; message: string; signIn: boolean } | { kind: 'ready'; data: Overview };

const SEVERITY: Record<FindingSeverity360, { icon: typeof Info; className: string; label: string }> = {
  error: { icon: CircleAlert, className: 'text-risk-destructive', label: 'Probleem' },
  warning: { icon: TriangleAlert, className: 'text-risk-change', label: 'Let op' },
  info: { icon: Info, className: 'text-accent', label: 'Info' },
  ok: { icon: CircleCheck, className: 'text-risk-read', label: 'In orde' },
};

const inputClass = cx(fieldClass, 'w-full px-2.5');

/** Everything about one user and why sign-in fails, with the actions that help. */
export function UserOverview({ tenant, actions, user, onUserChange, onOpenAction, onOpenRun, onOpenDossiers, onSignIn }: Props) {
  const [query, setQuery] = useState(user ?? '');
  const [days, setDays] = useState(14);
  const [load, setLoad] = useState<Load>({ kind: 'idle' });

  const open = useCallback(
    (target: string, period: number) => {
      setLoad({ kind: 'loading' });
      api
        .userOverview(tenant.id, target, period)
        .then((data) => setLoad({ kind: 'ready', data }))
        .catch((error: unknown) =>
          setLoad({
            kind: 'error',
            message: error instanceof Error ? error.message : String(error),
            signIn: error instanceof ApiError && error.code === 'sign-in',
          }),
        );
    },
    [tenant.id],
  );

  const signedIn = tenant.session?.state === 'signed-in';
  useEffect(() => {
    if (user) open(user, days);
    else setLoad({ kind: 'idle' });
    // Reload when another user is chosen, the tenant changes or you sign in; days has its own button.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [user, open, signedIn]);

  const submit = () => {
    const target = query.trim();
    if (!target) return;
    if (target === user) open(target, days);
    else onUserChange(target);
  };

  // Recently viewed users come from the audit log, where every view is recorded: nothing extra is stored in the browser.
  const [recent, setRecent] = useState<string[]>([]);
  useEffect(() => {
    if (load.kind !== 'idle') return;
    let current = true;
    api
      .audit({ tenant: tenant.id, search: 'jorshell.users.view', limit: 50 })
      .then(({ entries }) => {
        const users = entries
          .filter((entry) => entry.action === 'jorshell.users.view')
          .map((entry) => entry.parameters?.user)
          .filter((value): value is string => typeof value === 'string');
        if (current) setRecent([...new Set(users)].slice(0, 8));
      })
      // Only shortcuts: without them the search box still works.
      .catch(() => undefined);
    return () => {
      current = false;
    };
  }, [tenant.id, load.kind]);

  const actionName = (id: string) => actions.find((a) => a.id === id)?.name ?? null;

  return (
    <section aria-label="Gebruiker 360°" className="flex min-w-0 flex-1 flex-col">
      <PageHeader
        title="Gebruiker 360°"
        description="Alles over één gebruiker, en waarom aanmelden mislukt."
        actions={
          <>
            <form
              className="ml-auto flex items-center gap-2"
              onSubmit={(event) => {
                event.preventDefault();
                submit();
              }}
            >
              <div className="w-80 shrink-0">
                <DirectoryPicker
                  id="user360-search"
                  tenantId={tenant.id}
                  kind="user"
                  value={query}
                  onChange={(value) => setQuery(String(value ?? ''))}
                  placeholder="Zoek op naam of UPN"
                  inputClassName={cx(inputClass, 'h-8')}
                  invalid={false}
                />
              </div>
              <select
                aria-label="Periode van de aanmeldingen"
                value={days}
                onChange={(event) => setDays(Number(event.target.value))}
                className={cx(inputClass, 'h-8 w-28! shrink-0')}
              >
                <option value={1}>1 dag</option>
                <option value={7}>7 dagen</option>
                <option value={14}>14 dagen</option>
                <option value={30}>30 dagen</option>
              </select>
              <button type="submit" disabled={!query.trim() || load.kind === 'loading'} className={buttonClass.primary}>
                {load.kind === 'loading' ? (
                  <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
                ) : (
                  <RefreshCw className="size-3.5" aria-hidden="true" />
                )}
                Bekijken
              </button>
            </form>
          </>
        }
      />

      <div className="min-h-0 flex-1 overflow-y-auto">
        {load.kind === 'idle' && (
          <EmptyState
            icon={UserSearch}
            title="Kies een gebruiker"
            action={
              recent.length === 0 ? (
                <button type="button" onClick={() => document.getElementById('user360-search')?.focus()} className={buttonClass.secondary}>
                  <UserSearch className="size-3.5" aria-hidden="true" />
                  Zoek een gebruiker
                </button>
              ) : (
                <div className="flex max-w-xl flex-col items-center gap-2">
                  <p className="flex items-center gap-1.5 text-xs text-subtle">
                    <History className="size-3.5" aria-hidden="true" />
                    Laatst bekeken
                  </p>
                  <div className="flex flex-wrap justify-center gap-1.5">
                    {recent.map((upn) => (
                      <button
                        key={upn}
                        type="button"
                        onClick={() => {
                          setQuery(upn);
                          onUserChange(upn);
                        }}
                        className="inline-flex h-7 items-center gap-2 rounded-md border border-line px-2 text-xs text-fg-2 transition hover:border-line-strong hover:bg-raised hover:text-fg"
                      >
                        <Avatar name={upn.split('@')[0]} className="size-5 text-micro" />
                        {upn}
                      </button>
                    ))}
                  </div>
                </div>
              )
            }
          >
            Je ziet profiel, account, MFA-methodes, licenties, rollen, groepen, apparaten en de aanmeldingen van de laatste dagen. JorShell
            legt mislukte aanmeldingen uit en wijst de actie aan die helpt. Alleen lezen; het bekijken komt in het auditlog.
          </EmptyState>
        )}
        {load.kind === 'loading' && (
          <div className="px-8 py-6">
            <p className="flex items-center gap-2 text-xs text-muted">
              <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
              Gegevens en aanmeldingen lezen…
            </p>
            <div className="mt-5 flex items-center gap-4" aria-hidden="true">
              <Skeleton className="size-12 rounded-full" />
              <div className="flex-1 space-y-2">
                <Skeleton className="h-4 w-48" />
                <Skeleton className="w-72" />
              </div>
            </div>
            <div className="mt-5 grid grid-cols-2 gap-2 sm:grid-cols-3 xl:grid-cols-6" aria-hidden="true">
              {Array.from({ length: 6 }, (_, index) => (
                <Skeleton key={index} className="h-14 rounded-xl" />
              ))}
            </div>
            <ListSkeleton rows={4} label="Gegevens en aanmeldingen lezen" className="mt-6" />
          </div>
        )}
        {load.kind === 'error' && (
          <EmptyState
            icon={load.signIn ? LogIn : TriangleAlert}
            title={load.signIn ? 'Aanmelden nodig' : 'Gebruiker niet gelezen'}
            action={
              load.signIn && (
                <button type="button" onClick={onSignIn} className={buttonClass.primary}>
                  <LogIn className="size-3.5" aria-hidden="true" />
                  Aanmelden bij {tenant.displayName}
                </button>
              )
            }
          >
            <span role="alert">{load.message}</span>
          </EmptyState>
        )}
        {load.kind === 'ready' && (
          <OverviewBody
            key={load.data.user.userPrincipalName}
            data={load.data}
            tenant={tenant}
            actionName={actionName}
            onOpenAction={onOpenAction}
            onOpenRun={onOpenRun}
            onOpenDossiers={onOpenDossiers}
            onSignIn={onSignIn}
          />
        )}
      </div>
    </section>
  );
}

type QuickAction = { id: string; label: string; values: Record<string, unknown> };
type Tone = 'neutral' | 'warn' | 'bad';
interface Tile {
  label: string;
  value: string;
  tone: Tone;
  /** The block the tile scrolls to. */
  target: string;
  hint?: string;
}

const DAY = 86_400_000;
const SEVERITY_ORDER: Record<FindingSeverity360, number> = { error: 0, warning: 1, info: 2, ok: 3 };
const TONE: Record<Tone, { box: string; text: string; icon: LucideIcon | null }> = {
  neutral: { box: 'border-line bg-card hover:bg-raised', text: 'text-fg', icon: null },
  warn: { box: 'border-risk-change/40 bg-risk-change/8', text: 'text-risk-change', icon: TriangleAlert },
  bad: { box: 'border-risk-destructive/40 bg-risk-destructive/8', text: 'text-risk-destructive', icon: CircleAlert },
};
const quickClass =
  'inline-flex h-8 items-center gap-1.5 rounded-md border border-line px-2.5 text-xs text-fg-2 transition hover:border-line-strong hover:bg-raised hover:text-fg';

/** How long ago, the way people say it: "3 uur geleden", "gisteren", "12 dagen geleden". */
function ago(iso: string | null, now: number): string | null {
  const ms = iso ? now - Date.parse(iso) : NaN;
  if (!Number.isFinite(ms)) return null;
  if (ms < 3_600_000) return 'binnen het uur';
  if (ms < DAY) return `${Math.floor(ms / 3_600_000)} uur geleden`;
  const days = Math.floor(ms / DAY);
  if (days < 2) return 'gisteren';
  return days < 60 ? `${days} dagen geleden` : `${Math.floor(days / 30)} maanden geleden`;
}

/** Added within the period you look at: a new MFA method is the first sign of a taken-over account. */
const isRecent = (iso: string | null, now: number, days: number) => iso !== null && now - Date.parse(iso) <= days * DAY;

const available = (section?: { available: boolean }) => section?.available !== false;

/** The state of the account at a glance; color only where something needs a look. */
function statusTiles(data: Overview): Tile[] {
  const { user } = data;
  const now = Date.parse(data.readAt);
  const methods = data.authMethods.filter((method) => method.type !== 'password');
  const fresh = methods.filter((method) => isRecent(method.created, now, data.days));
  const failures = data.signIns.filter((signIn) => signIn.status === 'failure').length;
  const capped = data.signIns.length >= 50;
  const compliant = data.devices.filter((device) => device.compliance === 'compliant').length;
  const lastSignIn = user.lastSuccessfulSignIn ?? user.lastSignIn;
  const unknown = { value: 'Onbekend', tone: 'neutral' as Tone };
  return [
    {
      label: 'Account',
      target: 'u360-account',
      ...(user.accountEnabled ? { value: 'Actief', tone: 'neutral' } : { value: 'Uitgeschakeld', tone: 'bad' }),
    },
    {
      label: 'MFA',
      target: 'u360-mfa',
      ...(!available(data.sections.authMethods)
        ? unknown
        : methods.length === 0
          ? { value: 'Geen methode', tone: 'bad' }
          : fresh.length > 0
            ? { value: `${fresh.length} nieuw`, tone: 'warn', hint: `Toegevoegd in de laatste ${data.days} dagen` }
            : { value: `${methods.length} ${methods.length === 1 ? 'methode' : 'methodes'}`, tone: 'neutral' }),
    },
    {
      label: 'Laatst aangemeld',
      target: 'u360-account',
      value: ago(lastSignIn, now) ?? 'Onbekend',
      tone: lastSignIn && now - Date.parse(lastSignIn) > 90 * DAY ? 'warn' : 'neutral',
      hint: lastSignIn ? formatDateTime(lastSignIn) : undefined,
    },
    {
      label: `Mislukt (${data.days} d)`,
      target: 'u360-signins',
      ...(!available(data.sections.signIns)
        ? unknown
        : failures === 0
          ? { value: 'Geen', tone: 'neutral' }
          : { value: `${failures}${capped ? '+' : ''} keer`, tone: failures >= 5 ? 'bad' : 'warn' }),
      hint: capped ? 'Van de laatste 50 aanmeldingen' : undefined,
    },
    {
      label: 'Licentie',
      target: 'u360-licenses',
      ...(!available(data.sections.licenses)
        ? unknown
        : data.licenses.length === 0
          ? { value: 'Geen', tone: user.accountEnabled && user.userType !== 'Guest' ? 'warn' : 'neutral' }
          : {
              value: `${data.licenses[0].name}${data.licenses.length > 1 ? ` +${data.licenses.length - 1}` : ''}`,
              tone: 'neutral',
              hint: data.licenses.length > 1 ? data.licenses.map((license) => license.name).join(', ') : undefined,
            }),
    },
    {
      label: 'Apparaten',
      target: 'u360-devices',
      ...(!available(data.sections.devices)
        ? unknown
        : data.devices.length === 0
          ? { value: 'Geen', tone: 'neutral' }
          : { value: `${compliant} van ${data.devices.length} compliant`, tone: compliant < data.devices.length ? 'warn' : 'neutral' }),
    },
  ] as Tile[];
}

function OverviewBody({
  data,
  tenant,
  actionName,
  onOpenAction,
  onOpenRun,
  onOpenDossiers,
  onSignIn,
}: {
  data: Overview;
  tenant: Tenant;
  actionName: (id: string) => string | null;
  onOpenAction: (actionId: string, values: Record<string, unknown>) => void;
  onOpenRun: (runId: string) => void;
  onOpenDossiers: () => void;
  onSignIn: () => void;
}) {
  const { user } = data;
  const upn = user.userPrincipalName;
  const now = Date.parse(data.readAt);
  const mailbox = useMailboxCheck(tenant.id, user.mail);
  const exchangeReady =
    tenant.authMode !== 'delegated' || (tenant.session?.state === 'signed-in' && tenant.session.services.some((s) => s === 'exchange'));
  const tags = [
    !user.accountEnabled && { label: 'Uitgeschakeld', className: toneClass.bad },
    user.userType === 'Guest' && { label: 'Gast', className: toneClass.neutral },
    user.synced && { label: 'Uit on-prem AD', className: toneClass.neutral },
    data.risk && data.risk.riskState === 'atRisk' && { label: `Risico ${data.risk.riskLevel}`, className: toneClass.warn },
  ].filter((tag): tag is { label: string; className: string } => Boolean(tag));

  const has = (item: QuickAction) => actionName(item.id) !== null;
  const primary: QuickAction[] = [
    { id: 'workflow.compromised', label: 'Gehackt account herstellen', values: { User: upn } },
    { id: 'entra.users.password.reset', label: 'Wachtwoord resetten', values: { Users: upn } },
    user.accountEnabled
      ? { id: 'entra.users.signin.set', label: 'Aanmelden blokkeren', values: { Users: upn, Mode: 'Block', RevokeSessions: true } }
      : { id: 'entra.users.signin.set', label: 'Aanmelden toestaan', values: { Users: upn, Mode: 'Allow' } },
  ].filter(has);
  const more = [
    {
      group: 'Account',
      items: [
        { id: 'entra.users.sessions.revoke', label: 'Sessies intrekken', values: { Users: upn } },
        { id: 'entra.users.authmethods.list', label: 'MFA-methodes', values: { Users: upn } },
        { id: 'entra.users.licenses.set', label: 'Licentie', values: { Users: upn } },
        { id: 'entra.users.update', label: 'Gegevens wijzigen', values: { Users: upn } },
      ],
    },
    {
      group: 'Mailbox',
      items: user.mail
        ? [
            { id: 'exo.mailboxes.permissions.list', label: 'Mailboxrechten', values: { Mailbox: user.mail } },
            { id: 'exo.mailboxes.inboxrules.list', label: 'Inboxregels', values: { Mailbox: user.mail } },
            { id: 'exo.mailboxes.autoreply.set', label: 'Automatisch antwoord', values: { Mailbox: user.mail } },
            { id: 'exo.messagetrace', label: 'Message trace', values: { RecipientAddress: user.mail } },
          ]
        : [],
    },
  ]
    .map((group) => ({ ...group, items: group.items.filter(has) }))
    .filter((group) => group.items.length > 0);

  return (
    <div>
      <div className="border-b border-line px-8 pt-6 pb-5">
        <div className="flex flex-wrap items-start gap-x-4 gap-y-3">
          <Avatar name={user.displayName} className="size-12 text-sm" />
          <div className="min-w-0 flex-1">
            <div className="flex flex-wrap items-baseline gap-x-2.5 gap-y-1">
              <h2 className="text-title font-semibold tracking-tight text-fg">{user.displayName}</h2>
              {tags.map((tag) => (
                <span key={tag.label} className={cx(badgeClass, tag.className)}>
                  {tag.label}
                </span>
              ))}
            </div>
            <p className="font-mono text-xs text-fg-3">{upn}</p>
            <p className="mt-0.5 text-xs text-muted">
              {[user.jobTitle, user.department, user.officeLocation, user.companyName].filter(Boolean).join(' · ') ||
                'Geen functie of afdeling ingevuld'}
              {user.manager && <> · manager {user.manager.displayName}</>}
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-1.5">
            {primary.map((item) => (
              <button
                key={item.label}
                type="button"
                onClick={() => onOpenAction(item.id, item.values)}
                className={cx(
                  quickClass,
                  item.id === 'workflow.compromised' &&
                    'border-risk-destructive/35 text-risk-destructive hover:border-risk-destructive/60 hover:bg-risk-destructive/10 hover:text-risk-destructive',
                )}
              >
                {item.id === 'workflow.compromised' && <ShieldAlert className="size-3.5" aria-hidden="true" />}
                {item.label}
              </button>
            ))}
            {more.length > 0 && <MoreActions groups={more} onOpenAction={onOpenAction} />}
            <CopySummary text={() => summaryText(data, mailbox.state.kind === 'ready' ? mailbox.state.rows : null)} />
          </div>
        </div>
        <div className="stagger mt-4 grid grid-cols-2 gap-2 sm:grid-cols-3 xl:grid-cols-6">
          {statusTiles(data).map((tile) => (
            <StatusTile key={tile.label} tile={tile} />
          ))}
        </div>
      </div>

      <Diagnosis findings={data.diagnosis} days={data.days} actionName={actionName} onOpenAction={onOpenAction} />

      <div className="grid gap-4 px-8 pb-5 lg:grid-cols-2 2xl:grid-cols-3">
        <Block id="u360-account" title="Account">
          <Facts
            rows={[
              ['Aangemaakt', formatDateTime(user.createdDateTime)],
              ['Laatste aanmelding', formatDateTime(user.lastSignIn)],
              ['Laatste gelukte aanmelding', formatDateTime(user.lastSuccessfulSignIn)],
              ['Laatste niet-interactieve', formatDateTime(user.lastNonInteractiveSignIn)],
              ['Wachtwoord gewijzigd', formatDateTime(user.lastPasswordChange)],
              ['Wachtwoord verloopt', user.passwordNeverExpires ? 'Nooit' : 'Volgens het tenantbeleid'],
              ['Gebruikslocatie', user.usageLocation ?? '–'],
              ...(user.synced
                ? ([
                    ['On-prem account', user.samAccountName ?? '–'],
                    ['Laatste synchronisatie', formatDateTime(user.onPremisesLastSync)],
                  ] as [string, string][])
                : []),
              ['Telefoon', [user.mobilePhone, ...user.businessPhones].filter(Boolean).join(', ') || '–'],
              ['Aliassen', user.aliases.join(', ') || '–'],
            ]}
          />
        </Block>

        <Block id="u360-mfa" title="MFA-methodes" section={data.sections.authMethods}>
          {data.authMethods.length === 0 ? (
            <p className="text-xs text-muted">Geen methodes.</p>
          ) : (
            <ul className="space-y-1.5 text-xs">
              {data.authMethods.map((method, index) => {
                const recent = method.type !== 'password' && isRecent(method.created, now, data.days);
                return (
                  <li key={`${method.type}-${index}`} className="flex items-baseline gap-2">
                    <span className="shrink-0 text-fg-2">{method.label}</span>
                    {method.detail && <span className="min-w-0 truncate text-muted">{method.detail}</span>}
                    {method.created && (
                      <span
                        className={cx('ml-auto shrink-0 tabular-nums', recent ? 'text-risk-change' : 'text-subtle')}
                        data-tip={`Toegevoegd op ${formatDateTime(method.created)}`}
                      >
                        {recent && <span className="mr-1.5 rounded-sm bg-risk-change/12 px-1 py-px text-micro font-semibold">nieuw</span>}
                        {formatDate(method.created)}
                      </span>
                    )}
                  </li>
                );
              })}
            </ul>
          )}
        </Block>

        <Block id="u360-licenses" title="Licenties en rollen" section={data.sections.licenses}>
          <ul className="space-y-1 text-xs">
            {data.licenses.length === 0 && <li className="text-muted">Geen licenties.</li>}
            {data.licenses.map((license) => (
              <li key={license.sku} className="text-fg-2" data-tip={license.sku}>
                {license.name}
              </li>
            ))}
          </ul>
          <h4 className="mt-3 mb-1 text-meta font-medium text-subtle">Beheerdersrollen</h4>
          {data.sections.roles && !data.sections.roles.available ? (
            <p className="text-xs text-muted">{data.sections.roles.message}</p>
          ) : (
            <ul className="space-y-1 text-xs">
              {data.roles.length === 0 && <li className="text-muted">Geen.</li>}
              {data.roles.map((role) => (
                <li key={`${role.name}-${role.scope}`} className="text-fg-2">
                  {role.name}
                  {role.scope !== 'Hele tenant' && <span className="text-muted"> · {role.scope}</span>}
                </li>
              ))}
            </ul>
          )}
        </Block>

        <Block title={`Groepen (${data.groups.length})`} section={data.sections.groups}>
          <ul className="max-h-52 space-y-1 overflow-y-auto text-xs">
            {data.groups.length === 0 && <li className="text-muted">Geen groepen.</li>}
            {data.groups.map((group) => (
              <li key={group.id} className="flex gap-2">
                <span className="truncate text-fg-2">{group.displayName}</span>
                <span className="shrink-0 text-subtle">
                  {group.kind}
                  {group.dynamic && ', dynamisch'}
                  {group.synced && ', uit AD'}
                </span>
              </li>
            ))}
          </ul>
        </Block>

        <Block id="u360-devices" title={`Apparaten (${data.devices.length})`} section={data.sections.devices}>
          {data.devices.length === 0 ? (
            <p className="text-xs text-muted">Geen Intune-apparaten.</p>
          ) : (
            <ul className="space-y-2 text-xs">
              {data.devices.map((device) => (
                <li key={device.id}>
                  <div className="flex items-baseline gap-2">
                    <span className="font-medium text-fg-2">{device.deviceName}</span>
                    <span
                      className={cx(
                        device.compliance === 'compliant'
                          ? 'text-risk-read'
                          : device.compliance === 'noncompliant'
                            ? 'text-risk-destructive'
                            : 'text-muted',
                      )}
                    >
                      {device.compliance === 'compliant'
                        ? 'compliant'
                        : device.compliance === 'noncompliant'
                          ? 'niet compliant'
                          : (device.compliance ?? 'onbekend')}
                    </span>
                  </div>
                  <div className="text-muted">
                    {device.operatingSystem} · laatst gesynchroniseerd {formatDateTime(device.lastSync)}
                  </div>
                </li>
              ))}
            </ul>
          )}
        </Block>

        <Block title="Risico" section={data.sections.risk}>
          {data.risk ? (
            <Facts
              rows={[
                ['Niveau', data.risk.riskLevel],
                ['Status', data.risk.riskState],
                ['Reden', data.risk.riskDetail],
                ['Bijgewerkt', formatDateTime(data.risk.lastUpdated)],
              ]}
            />
          ) : (
            <p className="text-xs text-muted">Geen risico gemeld door Entra ID Protection.</p>
          )}
        </Block>

        <MailboxBlock
          mail={user.mail}
          exchangeReady={exchangeReady}
          check={mailbox.state}
          onCheck={() => void mailbox.start()}
          onSignIn={onSignIn}
          onOpenRun={onOpenRun}
        />
        <HistoryBlock tenantId={tenant.id} upn={upn} actionName={actionName} onOpenRun={onOpenRun} onOpenDossiers={onOpenDossiers} />
      </div>

      <SignIns signIns={data.signIns} days={data.days} readAt={data.readAt} section={data.sections.signIns} />
      <p className="px-8 py-3 text-meta text-subtle">Gelezen op {formatDateTime(data.readAt)}. Alleen interactieve aanmeldingen.</p>
    </div>
  );
}

/** One tile of the status row: a click jumps to the block with the details. */
function StatusTile({ tile }: { tile: Tile }) {
  const tone = TONE[tile.tone];
  const Icon = tone.icon;
  return (
    <button
      type="button"
      data-tip={tile.hint}
      onClick={() => {
        const element = document.getElementById(tile.target);
        element?.scrollIntoView({
          behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth',
          block: 'start',
        });
        flash(element);
      }}
      className={cx('min-w-0 rounded-xl border px-3 py-2.5 text-left transition duration-150 hover:border-line-strong', tone.box)}
    >
      <span className="block truncate text-meta text-muted">{tile.label}</span>
      <span className={cx('mt-0.5 flex items-center gap-1.5 text-body font-semibold', tone.text)}>
        {Icon && <Icon className="size-3.5 shrink-0" aria-hidden="true" />}
        <span className="truncate">{tile.value}</span>
      </span>
    </button>
  );
}

/** The less frequent actions for this user, grouped, behind one button. */
function MoreActions({
  groups,
  onOpenAction,
}: {
  groups: { group: string; items: QuickAction[] }[];
  onOpenAction: (actionId: string, values: Record<string, unknown>) => void;
}) {
  const { open, setOpen, ref } = usePopover();
  return (
    <div ref={ref} className="relative">
      <button type="button" onClick={() => setOpen((value) => !value)} aria-expanded={open} aria-haspopup="menu" className={quickClass}>
        Meer acties
        <ChevronDown className={cx('size-3.5 transition', open && 'rotate-180')} aria-hidden="true" />
      </button>
      {open && (
        <div role="menu" className={cx(popoverClass, 'top-10 right-0 w-56 origin-top-right p-1.5')}>
          {groups.map(({ group, items }, index) => (
            <div key={group}>
              {index > 0 && <div className="my-1 border-t border-line" />}
              <p className="eyebrow px-2.5 pt-1.5 pb-1">{group}</p>
              {items.map((item) => (
                <button
                  key={item.label}
                  type="button"
                  role="menuitem"
                  onClick={() => {
                    setOpen(false);
                    onOpenAction(item.id, item.values);
                  }}
                  className={menuItemClass}
                >
                  {item.label}
                </button>
              ))}
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

function Diagnosis({
  findings,
  days,
  actionName,
  onOpenAction,
}: {
  findings: UserFinding[];
  days: number;
  actionName: (id: string) => string | null;
  onOpenAction: (actionId: string, values: Record<string, unknown>) => void;
}) {
  const [showFine, setShowFine] = useState(false);
  const problems = findings.filter((f) => f.severity !== 'ok').sort((a, b) => SEVERITY_ORDER[a.severity] - SEVERITY_ORDER[b.severity]);
  const fine = findings.filter((f) => f.severity === 'ok');
  const row = (finding: UserFinding, index: number) => {
    const meta = SEVERITY[finding.severity];
    const Icon = meta.icon;
    const name = finding.action ? actionName(finding.action.id) : null;
    return (
      <li key={`${finding.title}-${index}`} className="flex gap-3 py-2.5">
        <Icon className={cx('mt-0.5 size-4 shrink-0', meta.className)} aria-label={meta.label} />
        <div className="min-w-0 flex-1">
          <p className="text-body font-medium text-fg">{finding.title}</p>
          {finding.detail && <p className="mt-0.5 text-xs text-fg-3">{finding.detail}</p>}
          {finding.advice && <p className="mt-0.5 text-xs text-muted">{finding.advice}</p>}
        </div>
        {finding.action && name && (
          <button
            type="button"
            onClick={() => finding.action && onOpenAction(finding.action.id, finding.action.values)}
            className="flex h-7 shrink-0 items-center gap-1 self-center rounded-md px-2 text-xs text-accent transition hover:bg-raised"
          >
            {name}
            <ArrowRight className="size-3.5" aria-hidden="true" />
          </button>
        )}
      </li>
    );
  };
  return (
    <div className="px-8 py-5">
      <div className="surface rounded-xl px-4 pt-3.5 pb-1">
        <h3 className="mb-1 text-body font-semibold text-fg">Diagnose aanmelden · laatste {days} dagen</h3>
        <ul className="divide-y divide-line-subtle">
          {problems.map(row)}
          {fine.length > 0 && (
            <li>
              <button
                type="button"
                onClick={() => setShowFine((value) => !value)}
                aria-expanded={showFine}
                className="flex w-full items-center gap-3 py-2.5 text-left text-xs text-muted transition hover:text-fg-2"
              >
                <CircleCheck className="size-4 shrink-0 text-risk-read" aria-hidden="true" />
                {problems.length === 0 ? 'Geen problemen gevonden: ' : ''}
                {fine.length} {fine.length === 1 ? 'controle' : 'controles'} in orde
                <ChevronDown className={cx('size-3.5 transition', showFine && 'rotate-180')} aria-hidden="true" />
              </button>
              {showFine && <ul className="divide-y divide-line-subtle border-t border-line-subtle pl-7">{fine.map(row)}</ul>}
            </li>
          )}
        </ul>
      </div>
    </div>
  );
}

const STATUS_STYLE: Record<UserSignIn['status'], { label: string; className: string }> = {
  success: { label: 'Gelukt', className: 'text-risk-read' },
  interrupt: { label: 'Onderbroken', className: 'text-muted' },
  failure: { label: 'Mislukt', className: 'text-risk-destructive' },
};

/** Sign-ins per day as small stacked bars: failed on top, so a burst of failures stands out. */
function SignInDays({ signIns, days, readAt }: { signIns: UserSignIn[]; days: number; readAt: string }) {
  const today = new Date(readAt);
  today.setHours(0, 0, 0, 0);
  const dayOf = (index: number) => {
    const date = new Date(today);
    date.setDate(today.getDate() - (days - 1 - index));
    return date;
  };
  const buckets = Array.from({ length: days }, () => ({ ok: 0, failed: 0, other: 0 }));
  for (const signIn of signIns) {
    const day = new Date(signIn.time);
    day.setHours(0, 0, 0, 0);
    // Rounded: a day with a clock change lasts 23 or 25 hours.
    const bucket = buckets[days - 1 - Math.round((today.getTime() - day.getTime()) / DAY)];
    if (!bucket) continue;
    if (signIn.status === 'success') bucket.ok++;
    else if (signIn.status === 'failure') bucket.failed++;
    else bucket.other++;
  }
  const max = Math.max(1, ...buckets.map((b) => b.ok + b.failed + b.other));
  const total = (key: 'ok' | 'failed') => buckets.reduce((sum, b) => sum + b[key], 0);
  const height = (count: number) => ({ height: `${(count / max) * 100}%` });
  return (
    <figure className="mb-3" style={{ maxWidth: days * 36 }}>
      <div
        role="img"
        aria-label={`Aanmeldingen per dag: ${total('ok')} gelukt, ${total('failed')} mislukt`}
        className="flex h-12 items-end gap-[3px]"
      >
        {buckets.map((bucket, index) => (
          <div
            key={index}
            data-tip={`${formatDate(dayOf(index).toISOString())}: ${bucket.ok} gelukt, ${bucket.failed} mislukt`}
            className="flex h-full min-w-0 flex-1 flex-col-reverse overflow-hidden rounded-sm bg-raised/70"
          >
            <span className="bg-risk-read/70" style={height(bucket.ok)} />
            <span className="bg-line-strong" style={height(bucket.other)} />
            <span className="bg-risk-destructive" style={height(bucket.failed)} />
          </div>
        ))}
      </div>
      <figcaption className="mt-1 flex justify-between text-meta text-subtle">
        <span>{days > 1 ? formatDate(dayOf(0).toISOString()) : ''}</span>
        <span>vandaag</span>
      </figcaption>
    </figure>
  );
}

function SignIns({
  signIns,
  days,
  readAt,
  section,
}: {
  signIns: UserSignIn[];
  days: number;
  readAt: string;
  section?: { available: boolean; message: string | null };
}) {
  const [onlyProblems, setOnlyProblems] = useState(false);
  const [reason, setReason] = useState<number | null>(null);
  const reasons = useMemo(() => {
    const counts = new Map<number, { title: string; count: number }>();
    for (const signIn of signIns) {
      if (signIn.status !== 'failure') continue;
      const entry = counts.get(signIn.errorCode) ?? { title: signIn.title, count: 0 };
      entry.count++;
      counts.set(signIn.errorCode, entry);
    }
    return [...counts.entries()].sort((a, b) => b[1].count - a[1].count);
  }, [signIns]);
  const shown = signIns.filter(
    (s) => (!onlyProblems || s.status === 'failure' || s.legacy) && (reason === null || (s.status === 'failure' && s.errorCode === reason)),
  );
  return (
    <div id="u360-signins" className="mx-8 scroll-mt-4 surface rounded-xl px-4 py-3.5">
      <div className="mb-2.5 flex items-baseline gap-3">
        <h3 className="text-body font-semibold text-fg">
          Aanmeldingen · laatste {days} dagen ({signIns.length >= 50 ? 'de laatste 50' : signIns.length})
        </h3>
        <label className="ml-auto flex items-center gap-1.5 text-xs text-muted">
          <input type="checkbox" checked={onlyProblems} onChange={(event) => setOnlyProblems(event.target.checked)} />
          Alleen problemen
        </label>
      </div>
      {section && !section.available ? (
        <p className="text-xs text-muted">{section.message}</p>
      ) : (
        <>
          {signIns.length > 0 && <SignInDays signIns={signIns} days={days} readAt={readAt} />}
          {reasons.length > 0 && (
            <div className="mb-2 flex flex-wrap items-center gap-1.5 text-xs">
              <span className="text-muted">Mislukt door</span>
              {reasons.map(([code, entry]) => (
                <button
                  key={code}
                  type="button"
                  aria-pressed={reason === code}
                  onClick={() => setReason(reason === code ? null : code)}
                  data-tip={`Foutcode ${code}`}
                  className={cx(
                    'inline-flex h-6 items-center gap-1.5 rounded-md border px-2 transition',
                    reason === code
                      ? 'border-risk-destructive/50 bg-risk-destructive/10 text-fg'
                      : 'border-line text-fg-2 hover:border-line-strong',
                  )}
                >
                  {entry.title}
                  <span className="font-medium text-risk-destructive tabular-nums">{entry.count}</span>
                </button>
              ))}
            </div>
          )}
          {shown.length === 0 ? (
            <p className="text-xs text-muted">Geen aanmeldingen.</p>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-xs">
                <thead className="text-left text-muted">
                  <tr className="border-b border-line">
                    <th className="py-1.5 pr-3 font-medium">Tijd</th>
                    <th className="py-1.5 pr-3 font-medium">Resultaat</th>
                    <th className="py-1.5 pr-3 font-medium">App</th>
                    <th className="py-1.5 pr-3 font-medium">Client</th>
                    <th className="py-1.5 pr-3 font-medium">Locatie</th>
                    <th className="py-1.5 pr-3 font-medium">IP-adres</th>
                    <th className="py-1.5 pr-3 font-medium">Apparaat</th>
                  </tr>
                </thead>
                <tbody>
                  {shown.map((signIn, index) => (
                    <tr key={`${signIn.time}-${index}`} className="border-b border-line-subtle align-top">
                      <td className="py-1.5 pr-3 font-mono text-meta whitespace-nowrap text-fg-3">{formatDateTime(signIn.time)}</td>
                      <td className="py-1.5 pr-3">
                        <span className={STATUS_STYLE[signIn.status].className}>{STATUS_STYLE[signIn.status].label}</span>
                        {signIn.status !== 'success' && (
                          <span className="block text-muted" data-tip={signIn.failureReason ?? undefined}>
                            {signIn.title} <span className="font-mono text-meta text-subtle">{signIn.errorCode}</span>
                            {signIn.blockedBy.length > 0 && <> · {signIn.blockedBy.join(', ')}</>}
                          </span>
                        )}
                      </td>
                      <td className="py-1.5 pr-3 text-fg-2">{signIn.app}</td>
                      <td className={cx('py-1.5 pr-3', signIn.legacy ? 'text-risk-change' : 'text-fg-3')}>{signIn.client}</td>
                      <td className="py-1.5 pr-3 text-fg-3">{[signIn.city, signIn.country].filter(Boolean).join(', ')}</td>
                      <td className="py-1.5 pr-3 font-mono text-meta text-fg-3">{signIn.ipAddress}</td>
                      <td className="py-1.5 pr-3 text-muted">{signIn.device}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </>
      )}
    </div>
  );
}

const MAILBOX_CHECK = 'exo.mailboxes.check';
type MailboxCheck =
  { kind: 'idle' } | { kind: 'running' } | { kind: 'error'; message: string } | { kind: 'ready'; rows: Row[]; runId: string };
const DOSSIER_STATUS: Record<Dossier['status'], string> = { planned: 'Gepland', active: 'Bezig', done: 'Afgerond' };

/** Runs the read action exo.mailboxes.check for one mailbox and waits for its rows. */
function useMailboxCheck(tenantId: string, mailbox: string | null) {
  const [state, setState] = useState<MailboxCheck>({ kind: 'idle' });
  const alive = useRef(true);
  useEffect(() => {
    alive.current = true;
    return () => {
      alive.current = false;
    };
  }, []);
  const start = useCallback(async () => {
    if (!mailbox) return;
    setState({ kind: 'running' });
    try {
      let record = await api.startRun(tenantId, MAILBOX_CHECK, { Mailbox: mailbox });
      // shortcut: polls every 2 s instead of following the live log; fine for a run of seconds.
      while (record.status === 'running') {
        await new Promise((resolve) => window.setTimeout(resolve, 2000));
        if (!alive.current) return;
        record = (await api.run(tenantId, record.runId)).run;
      }
      if (record.status !== 'success') throw new Error(record.error ?? 'Het nakijken van de mailbox is niet gelukt.');
      const result = await api.runResult(tenantId, record.runId);
      if (alive.current) setState({ kind: 'ready', rows: result.rows, runId: record.runId });
    } catch (error) {
      if (alive.current)
        setState({ kind: 'error', message: error instanceof Error ? error.message : 'Het nakijken van de mailbox is niet gelukt.' });
    }
  }, [tenantId, mailbox]);
  return { state, start };
}

/** Plain text for a ticket: the status row, what needs a look, and the mailbox when it was checked. */
function summaryText(data: Overview, mailbox: Row[] | null): string {
  const { user } = data;
  const lines = [
    `${user.displayName} (${user.userPrincipalName})`,
    [user.jobTitle, user.department, user.officeLocation].filter(Boolean).join(', '),
    '',
    ...statusTiles(data).map((tile) => `${tile.label}: ${tile.value}${tile.hint ? ` (${tile.hint})` : ''}`),
  ];
  const problems = data.diagnosis
    .filter((finding) => finding.severity !== 'ok')
    .sort((a, b) => SEVERITY_ORDER[a.severity] - SEVERITY_ORDER[b.severity]);
  if (problems.length > 0) {
    lines.push('', 'Diagnose:');
    for (const finding of problems) {
      const title = /[.!?]$/.test(finding.title) ? finding.title : `${finding.title}.`;
      lines.push(`- ${SEVERITY[finding.severity].label}: ${[title, finding.detail, finding.advice].filter(Boolean).join(' ')}`);
    }
  }
  if (mailbox) {
    lines.push('', 'Mailbox:');
    for (const row of mailbox) lines.push(`- ${String(row.Item)}: ${String(row.Value ?? '')}${row.Attention === true ? ' (let op)' : ''}`);
  }
  lines.push('', `Gelezen met JorShell op ${formatDateTime(data.readAt)}, tenant ${data.tenant}.`);
  return lines.filter((line, index) => index !== 1 || line !== '').join('\n');
}

/** Copies the summary for a ticket; the text is made on the click, so it has what is on screen then. */
function CopySummary({ text }: { text: () => string }) {
  const [copied, setCopied] = useState(false);
  return (
    <button
      type="button"
      data-tip="Kopieer een samenvatting voor een ticket"
      onClick={() => {
        void copyText(text(), 'Samenvatting gekopieerd').then((ok) => {
          if (!ok) return;
          setCopied(true);
          window.setTimeout(() => setCopied(false), 1500);
        });
      }}
      className={quickClass}
    >
      {copied ? <Check className="pop size-3.5 text-risk-read" aria-hidden="true" /> : <Copy className="size-3.5" aria-hidden="true" />}
      {copied ? 'Gekopieerd' : 'Samenvatting'}
    </button>
  );
}

/** Forwarding, inbox rules, delegates, automatic reply and size: read on request with the action exo.mailboxes.check. */
function MailboxBlock({
  mail,
  exchangeReady,
  check,
  onCheck,
  onSignIn,
  onOpenRun,
}: {
  mail: string | null;
  exchangeReady: boolean;
  check: MailboxCheck;
  onCheck: () => void;
  onSignIn: () => void;
  onOpenRun: (runId: string) => void;
}) {
  const linkClass = 'text-xs text-accent hover:underline';
  return (
    <Block
      id="u360-mailbox"
      title="Mailbox"
      action={
        mail && exchangeReady && (check.kind === 'ready' || check.kind === 'error') ? (
          <button type="button" onClick={onCheck} className={linkClass}>
            Opnieuw nakijken
          </button>
        ) : null
      }
    >
      {!mail ? (
        <p className="text-xs text-muted">Geen mailbox.</p>
      ) : !exchangeReady ? (
        <p className="text-xs text-muted">
          Meld je aan bij Exchange om doorsturen, inboxregels, gemachtigden en het automatische antwoord te zien.{' '}
          <button type="button" onClick={onSignIn} className={linkClass}>
            Aanmelden
          </button>
        </p>
      ) : check.kind === 'idle' ? (
        <div className="flex items-start gap-3">
          <p className="flex-1 text-xs text-muted">
            Doorsturen, inboxregels, gemachtigden, automatisch antwoord en grootte. Alleen lezen; de run komt in de run-historie.
          </p>
          <button type="button" onClick={onCheck} className={quickClass}>
            Nakijken
          </button>
        </div>
      ) : check.kind === 'running' ? (
        <p className="flex items-center gap-2 text-xs text-muted">
          <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
          Mailbox nakijken… Exchange laden kan even duren.
        </p>
      ) : check.kind === 'error' ? (
        <p className="text-xs text-risk-destructive">{check.message}</p>
      ) : (
        <>
          <dl className="grid grid-cols-[auto_1fr] gap-x-4 gap-y-1 text-xs">
            {check.rows.map((row, index) => {
              const attention = row.Attention === true;
              return (
                <div key={index} className="contents">
                  <dt className={attention ? 'text-risk-change' : 'text-muted'}>{String(row.Item)}</dt>
                  <dd className={cx('break-words', attention ? 'text-risk-change' : 'text-fg-2')}>
                    {attention && <TriangleAlert className="mr-1 inline size-3.5 align-[-2px]" aria-label="Let op" />}
                    {String(row.Value ?? '')}
                  </dd>
                </div>
              );
            })}
          </dl>
          <button type="button" onClick={() => onOpenRun(check.runId)} className="mt-2 text-meta text-subtle hover:text-fg hover:underline">
            Run bekijken
          </button>
        </>
      )}
    </Block>
  );
}

/** What JorShell already did for this user: runs about them (from the audit log) and their on- or offboarding dossiers. */
function HistoryBlock({
  tenantId,
  upn,
  actionName,
  onOpenRun,
  onOpenDossiers,
}: {
  tenantId: string;
  upn: string;
  actionName: (id: string) => string | null;
  onOpenRun: (runId: string) => void;
  onOpenDossiers: () => void;
}) {
  const [state, setState] = useState<{ entries: AuditEntry[]; dossiers: Dossier[] } | 'loading' | 'error'>('loading');
  useEffect(() => {
    let current = true;
    const needle = upn.toLowerCase();
    // shortcut: finds runs by UPN only; a run started with another address of the user is missed.
    Promise.all([api.audit({ tenant: tenantId, search: upn, limit: 100 }), api.dossiers(tenantId)])
      .then(([page, dossiers]) => {
        if (!current) return;
        setState({
          // The search also looks at the run id, computer and detail: keep the records whose parameters name this user.
          entries: page.entries
            .filter(
              (entry) =>
                entry.kind !== 'Admin' &&
                JSON.stringify(entry.parameters ?? {})
                  .toLowerCase()
                  .includes(needle),
            )
            .slice(0, 8),
          dossiers: dossiers.filter(
            (dossier) =>
              dossier.user?.toLowerCase() === needle ||
              JSON.stringify(dossier.values ?? {})
                .toLowerCase()
                .includes(needle),
          ),
        });
      })
      .catch(() => {
        if (current) setState('error');
      });
    return () => {
      current = false;
    };
  }, [tenantId, upn]);

  return (
    <Block
      title="In JorShell"
      className="2xl:col-span-2"
      action={
        typeof state === 'object' && state.dossiers.length > 0 ? (
          <button type="button" onClick={onOpenDossiers} className="text-xs text-accent hover:underline">
            Naar on- en offboarding
          </button>
        ) : null
      }
    >
      {state === 'loading' && (
        <p className="flex items-center gap-2 text-xs text-muted">
          <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
          Runs en on- en offboardings lezen…
        </p>
      )}
      {state === 'error' && <p className="text-xs text-muted">De runs en on- en offboardings konden niet worden gelezen.</p>}
      {typeof state === 'object' && (
        <>
          {state.dossiers.length > 0 && (
            <ul className="mb-2 space-y-1 text-xs">
              {state.dossiers.map((dossier) => (
                <li key={dossier.id} className="flex items-baseline gap-2">
                  <span className="rounded-sm bg-raised px-1.5 py-px text-meta font-medium text-fg-2">{KIND_LABEL[dossier.kind]}</span>
                  <span className="text-fg-2">{dossier.date ? formatDay(dossier.date) : 'Zonder datum'}</span>
                  <span className="text-muted">{DOSSIER_STATUS[dossier.status]}</span>
                </li>
              ))}
            </ul>
          )}
          {state.entries.length === 0 ? (
            <p className="text-xs text-muted">Nog geen runs over deze gebruiker.</p>
          ) : (
            <ul className="-mx-2 text-xs">
              {state.entries.map((entry, index) => {
                const incident = entry.action === 'workflow.compromised';
                const result = RESULTS[entry.result];
                return (
                  <li key={`${entry.timestamp}-${index}`}>
                    <button
                      type="button"
                      disabled={!entry.runId}
                      onClick={() => entry.runId && onOpenRun(entry.runId)}
                      data-tip={entry.runId ? 'Run bekijken' : undefined}
                      className="flex w-full items-baseline gap-3 rounded-md px-2 py-1 text-left transition enabled:hover:bg-raised"
                    >
                      <span className="w-28 shrink-0 text-subtle tabular-nums">{formatDateTime(entry.timestamp)}</span>
                      <span className={cx('min-w-0 flex-1 truncate', incident ? 'font-medium text-risk-destructive' : 'text-fg-2')}>
                        {incident && <ShieldAlert className="mr-1 inline size-3.5 align-[-2px]" aria-hidden="true" />}
                        {actionName(entry.action) ?? entry.action}
                      </span>
                      <span className={cx('shrink-0', entry.whatIf ? 'text-muted' : result?.className)}>
                        {entry.whatIf ? 'Preview' : (result?.label ?? entry.result)}
                      </span>
                      <span className="w-32 shrink-0 truncate text-right text-subtle" data-tip={entry.user}>
                        {entry.user}
                      </span>
                    </button>
                  </li>
                );
              })}
            </ul>
          )}
        </>
      )}
    </Block>
  );
}

function Block({
  id,
  title,
  section,
  className,
  action,
  children,
}: {
  id?: string;
  title: string;
  section?: { available: boolean; message: string | null };
  className?: string;
  /** A small link on the right of the title. */
  action?: ReactNode;
  children: ReactNode;
}) {
  return (
    <div id={id} className={cx('scroll-mt-4 surface rounded-xl px-4 py-3.5', className)}>
      <div className="mb-2.5 flex items-baseline gap-3">
        <h3 className="text-body font-semibold text-fg">{title}</h3>
        {action && <div className="ml-auto">{action}</div>}
      </div>
      {section && !section.available ? <p className="text-xs text-muted">Niet beschikbaar: {section.message}</p> : children}
    </div>
  );
}

function Facts({ rows }: { rows: [string, string][] }) {
  return (
    <dl className="grid grid-cols-[auto_1fr] gap-x-4 gap-y-1 text-xs">
      {rows.map(([label, value]) => (
        <div key={label} className="contents">
          <dt className="text-muted">{label}</dt>
          <dd className="break-all text-fg-2">{value}</dd>
        </div>
      ))}
    </dl>
  );
}
