import { useCallback, useEffect, useState, type ReactNode } from 'react';
import { ArrowRight, CircleAlert, CircleCheck, Info, LoaderCircle, RefreshCw, ShieldAlert, TriangleAlert, UserSearch } from 'lucide-react';
import { buttonClass, PageHeader } from './ui';
import { ApiError, api } from '../api';
import type { ActionManifest, FindingSeverity360, Tenant, UserFinding, UserOverview as Overview, UserSignIn } from '../types';
import { formatDateTime } from '../lib/connection';
import { cx } from '../lib/util';
import { DirectoryPicker } from './DirectoryPicker';
import { EmptyState } from './EmptyState';

interface Props {
  tenant: Tenant;
  actions: ActionManifest[];
  /** The user to open with (from the view state). */
  user: string | undefined;
  onUserChange: (user: string | undefined) => void;
  onOpenAction: (actionId: string, values: Record<string, unknown>) => void;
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

const inputClass =
  'w-full rounded-md border border-line-input bg-canvas px-2.5 text-[13px] text-fg placeholder:text-subtle focus:border-accent focus:outline-none';

/** Everything about one user and why sign-in fails, with the actions that help. */
export function UserOverview({ tenant, actions, user, onUserChange, onOpenAction, onSignIn }: Props) {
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

  const actionName = (id: string) => actions.find((a) => a.id === id)?.name ?? null;

  return (
    <section aria-label="Gebruiker 360°" className="flex min-w-0 flex-1 flex-col">
      <PageHeader
        icon={UserSearch}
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
              <div className="w-80">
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
                className={cx(inputClass, 'h-8 w-28')}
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
          <EmptyState icon={UserSearch} title="Kies een gebruiker">
            Je ziet profiel, account, MFA-methodes, licenties, rollen, groepen, apparaten en de aanmeldingen van de laatste dagen. JorShell
            legt mislukte aanmeldingen uit en wijst de actie aan die helpt. Alleen lezen; het bekijken komt in het auditlog.
          </EmptyState>
        )}
        {load.kind === 'loading' && (
          <p className="flex items-center gap-2 px-6 py-6 text-xs text-muted">
            <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
            Gegevens en aanmeldingen lezen…
          </p>
        )}
        {load.kind === 'error' && (
          <div className="px-6 py-6">
            <p className="text-[13px] text-risk-destructive">{load.message}</p>
            {load.signIn && (
              <button type="button" onClick={onSignIn} className={cx(buttonClass.primary, 'mt-3')}>
                Aanmelden bij {tenant.displayName}
              </button>
            )}
          </div>
        )}
        {load.kind === 'ready' && <OverviewBody data={load.data} actionName={actionName} onOpenAction={onOpenAction} />}
      </div>
    </section>
  );
}

function OverviewBody({
  data,
  actionName,
  onOpenAction,
}: {
  data: Overview;
  actionName: (id: string) => string | null;
  onOpenAction: (actionId: string, values: Record<string, unknown>) => void;
}) {
  const { user } = data;
  const upn = user.userPrincipalName;
  const tags = [
    !user.accountEnabled && { label: 'Uitgeschakeld', className: 'text-risk-destructive' },
    user.userType === 'Guest' && { label: 'Gast', className: 'text-fg-3' },
    user.synced && { label: 'Uit on-prem AD', className: 'text-fg-3' },
    data.risk && data.risk.riskState === 'atRisk' && { label: `Risico ${data.risk.riskLevel}`, className: 'text-risk-change' },
  ].filter((tag): tag is { label: string; className: string } => Boolean(tag));

  const quick: { id: string; label: string; values: Record<string, unknown> }[] = [
    { id: 'workflow.compromised', label: 'Gehackt account herstellen', values: { User: upn } },
    { id: 'entra.users.password.reset', label: 'Wachtwoord resetten', values: { Users: upn } },
    { id: 'entra.users.sessions.revoke', label: 'Sessies intrekken', values: { Users: upn } },
    user.accountEnabled
      ? { id: 'entra.users.signin.set', label: 'Aanmelden blokkeren', values: { Users: upn, Mode: 'Block', RevokeSessions: true } }
      : { id: 'entra.users.signin.set', label: 'Aanmelden toestaan', values: { Users: upn, Mode: 'Allow' } },
    { id: 'entra.users.authmethods.list', label: 'MFA-methodes', values: { Users: upn } },
    { id: 'entra.users.licenses.set', label: 'Licentie', values: { Users: upn } },
    { id: 'entra.users.update', label: 'Gegevens wijzigen', values: { Users: upn } },
    ...(user.mail
      ? [
          { id: 'exo.mailboxes.permissions.list', label: 'Mailboxrechten', values: { Mailbox: user.mail } },
          { id: 'exo.mailboxes.inboxrules.list', label: 'Inboxregels', values: { Mailbox: user.mail } },
          { id: 'exo.mailboxes.autoreply.set', label: 'Automatisch antwoord', values: { Mailbox: user.mail } },
          { id: 'exo.messagetrace', label: 'Message trace', values: { RecipientAddress: user.mail } },
        ]
      : []),
  ].filter((item) => actionName(item.id) !== null);

  return (
    <div>
      <div className="border-b border-line px-6 pt-5 pb-4">
        <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
          <h2 className="text-lg font-semibold">{user.displayName}</h2>
          <span className="font-mono text-[12px] text-fg-3">{upn}</span>
          {tags.map((tag) => (
            <span key={tag.label} className={cx('rounded-sm bg-raised px-1.5 py-px text-[11px] font-medium', tag.className)}>
              {tag.label}
            </span>
          ))}
        </div>
        <p className="mt-1 text-xs text-muted">
          {[user.jobTitle, user.department, user.officeLocation, user.companyName].filter(Boolean).join(' · ') ||
            'Geen functie of afdeling ingevuld'}
          {user.manager && <> · manager {user.manager.displayName}</>}
        </p>
        <div className="mt-3 flex flex-wrap gap-1.5">
          {quick.map((item) => (
            <button
              key={item.label}
              type="button"
              onClick={() => onOpenAction(item.id, item.values)}
              className={cx(
                'inline-flex h-7 items-center gap-1.5 rounded-md border px-2.5 text-xs transition',
                item.id === 'workflow.compromised'
                  ? 'border-risk-destructive/35 text-risk-destructive hover:bg-risk-destructive/10'
                  : 'border-line text-fg-2 hover:border-line-strong hover:bg-raised hover:text-fg',
              )}
            >
              {item.id === 'workflow.compromised' && <ShieldAlert className="size-3.5" aria-hidden="true" />}
              {item.label}
            </button>
          ))}
        </div>
      </div>

      <Diagnosis findings={data.diagnosis} days={data.days} actionName={actionName} onOpenAction={onOpenAction} />

      <div className="grid gap-px border-y border-line bg-line lg:grid-cols-2 2xl:grid-cols-3">
        <Block title="Account">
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

        <Block title="MFA-methodes" section={data.sections.authMethods}>
          {data.authMethods.length === 0 ? (
            <p className="text-xs text-muted">Geen methodes.</p>
          ) : (
            <ul className="space-y-1.5 text-xs">
              {data.authMethods.map((method, index) => (
                <li key={`${method.type}-${index}`} className="flex gap-2">
                  <span className="text-fg-2">{method.label}</span>
                  {method.detail && <span className="truncate text-muted">{method.detail}</span>}
                </li>
              ))}
            </ul>
          )}
        </Block>

        <Block title="Licenties en rollen" section={data.sections.licenses}>
          <ul className="space-y-1 text-xs">
            {data.licenses.length === 0 && <li className="text-muted">Geen licenties.</li>}
            {data.licenses.map((license) => (
              <li key={license.sku} className="text-fg-2" title={license.sku}>
                {license.name}
              </li>
            ))}
          </ul>
          <h4 className="mt-3 mb-1 text-[11px] font-medium text-subtle">Beheerdersrollen</h4>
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

        <Block title={`Apparaten (${data.devices.length})`} section={data.sections.devices}>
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
      </div>

      <SignIns signIns={data.signIns} days={data.days} section={data.sections.signIns} />
      <p className="px-6 py-3 text-[11px] text-subtle">Gelezen op {formatDateTime(data.readAt)}. Alleen interactieve aanmeldingen.</p>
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
  return (
    <div className="px-6 py-4">
      <h3 className="mb-2 text-[13px] font-semibold text-fg-2">Diagnose aanmelden · laatste {days} dagen</h3>
      <ul className="divide-y divide-line/70 border-y border-line/70">
        {findings.map((finding, index) => {
          const meta = SEVERITY[finding.severity];
          const Icon = meta.icon;
          const name = finding.action ? actionName(finding.action.id) : null;
          return (
            <li key={`${finding.title}-${index}`} className="flex gap-3 py-2.5">
              <Icon className={cx('mt-0.5 size-4 shrink-0', meta.className)} aria-label={meta.label} />
              <div className="min-w-0 flex-1">
                <p className="text-[13px] font-medium text-fg">{finding.title}</p>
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
        })}
      </ul>
    </div>
  );
}

const STATUS_STYLE: Record<UserSignIn['status'], { label: string; className: string }> = {
  success: { label: 'Gelukt', className: 'text-risk-read' },
  interrupt: { label: 'Onderbroken', className: 'text-muted' },
  failure: { label: 'Mislukt', className: 'text-risk-destructive' },
};

function SignIns({
  signIns,
  days,
  section,
}: {
  signIns: UserSignIn[];
  days: number;
  section?: { available: boolean; message: string | null };
}) {
  const [onlyProblems, setOnlyProblems] = useState(false);
  const shown = onlyProblems ? signIns.filter((s) => s.status === 'failure' || s.legacy) : signIns;
  return (
    <div className="px-6 py-4">
      <div className="mb-2 flex items-baseline gap-3">
        <h3 className="text-[13px] font-semibold text-fg-2">
          Aanmeldingen · laatste {days} dagen ({signIns.length})
        </h3>
        <label className="ml-auto flex items-center gap-1.5 text-xs text-muted">
          <input type="checkbox" checked={onlyProblems} onChange={(event) => setOnlyProblems(event.target.checked)} />
          Alleen problemen
        </label>
      </div>
      {section && !section.available ? (
        <p className="text-xs text-muted">{section.message}</p>
      ) : shown.length === 0 ? (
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
                <tr key={`${signIn.time}-${index}`} className="border-b border-line/60 align-top">
                  <td className="py-1.5 pr-3 font-mono text-[11.5px] whitespace-nowrap text-fg-3">{formatDateTime(signIn.time)}</td>
                  <td className="py-1.5 pr-3">
                    <span className={STATUS_STYLE[signIn.status].className}>{STATUS_STYLE[signIn.status].label}</span>
                    {signIn.status !== 'success' && (
                      <span className="block text-muted" title={signIn.failureReason ?? undefined}>
                        {signIn.title} <span className="font-mono text-[11px] text-subtle">{signIn.errorCode}</span>
                        {signIn.blockedBy.length > 0 && <> · {signIn.blockedBy.join(', ')}</>}
                      </span>
                    )}
                  </td>
                  <td className="py-1.5 pr-3 text-fg-2">{signIn.app}</td>
                  <td className={cx('py-1.5 pr-3', signIn.legacy ? 'text-risk-change' : 'text-fg-3')}>{signIn.client}</td>
                  <td className="py-1.5 pr-3 text-fg-3">{[signIn.city, signIn.country].filter(Boolean).join(', ')}</td>
                  <td className="py-1.5 pr-3 font-mono text-[11.5px] text-fg-3">{signIn.ipAddress}</td>
                  <td className="py-1.5 pr-3 text-muted">{signIn.device}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
}

function Block({
  title,
  section,
  children,
}: {
  title: string;
  section?: { available: boolean; message: string | null };
  children: ReactNode;
}) {
  return (
    <div className="bg-canvas px-6 py-4">
      <h3 className="mb-2 text-[13px] font-semibold text-fg-2">{title}</h3>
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
