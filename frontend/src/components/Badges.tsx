import {
  Ban,
  CircleCheck,
  CircleX,
  Clock3,
  Eye,
  FlaskConical,
  KeyRound,
  PencilLine,
  SkipForward,
  TriangleAlert,
  UserRound,
  type LucideIcon,
} from 'lucide-react';
import type { AuthMode, ChangeStatus, CheckStatus, Risk, Tenant } from '../types';
import { STATUS_LABEL } from '../lib/connection';
import { cx, safeColor } from '../lib/util';

const RISK: Record<Risk, { label: string; icon: LucideIcon; className: string; title: string }> = {
  read: {
    label: 'Lezen',
    icon: Eye,
    // Quiet on purpose: most actions only read, so color is kept for the ones that change something.
    className: 'text-muted',
    title: 'Alleen lezen: wijzigt niets in de tenant',
  },
  change: {
    label: 'Wijzigen',
    icon: PencilLine,
    className: 'text-risk-change bg-risk-change/10 ring-risk-change/35',
    title: 'Wijzigt de tenant: eerst een preview',
  },
  destructive: {
    label: 'Destructief',
    icon: TriangleAlert,
    className: 'text-risk-destructive bg-risk-destructive/10 ring-risk-destructive/40',
    title: 'Destructief: preview en bevestiging met de tenantnaam',
  },
};

export function RiskBadge({ risk, className }: { risk: Risk; className?: string }) {
  const meta = RISK[risk];
  const Icon = meta.icon;
  return (
    <span
      title={meta.title}
      className={cx('inline-flex shrink-0 items-center gap-1 rounded-sm px-1.5 py-px text-[11px] font-medium', meta.className, className)}
    >
      <Icon className="size-3" aria-hidden="true" />
      {meta.label}
    </span>
  );
}

/** Status of a connection check: color plus shape, so it is never color alone. */
export function StatusDot({ status, busy = false }: { status: CheckStatus; busy?: boolean }) {
  if (busy) {
    return <span aria-hidden="true" className="inline-block size-2 shrink-0 animate-pulse rounded-full bg-accent" />;
  }
  return (
    <span
      aria-hidden="true"
      className={cx(
        'inline-block size-2 shrink-0',
        status === 'ok' && 'rounded-full bg-risk-read',
        status === 'warning' && 'rotate-45 rounded-[1px] bg-risk-change',
        status === 'error' && 'rounded-[1px] bg-risk-destructive',
        (status === 'untested' || status === 'skipped') && 'rounded-full ring-1 ring-subtle ring-inset',
      )}
    />
  );
}

const STATUS_PILL: Record<CheckStatus, string> = {
  ok: 'text-risk-read bg-risk-read/10 ring-risk-read/30',
  warning: 'text-risk-change bg-risk-change/10 ring-risk-change/35',
  error: 'text-risk-destructive bg-risk-destructive/10 ring-risk-destructive/40',
  untested: 'text-muted bg-raised ring-line',
  skipped: 'text-muted bg-raised ring-line',
};

export function StatusPill({ status, className }: { status: CheckStatus; className?: string }) {
  return (
    <span
      className={cx(
        'inline-flex shrink-0 items-center gap-1.5 rounded-sm px-1.5 py-px text-[11px] font-medium',
        STATUS_PILL[status],
        className,
      )}
    >
      <StatusDot status={status} />
      {STATUS_LABEL[status]}
    </span>
  );
}

/** How JorShell connects to a tenant: your own admin account or app registrations. */
export function AuthModeBadge({ mode, className }: { mode: AuthMode; className?: string }) {
  const delegated = mode === 'delegated';
  const Icon = delegated ? UserRound : KeyRound;
  return (
    <span
      title={
        delegated
          ? 'Verbindt met je eigen beheerdersaccount. Aanmelding blijft alleen in het geheugen van JorShell.'
          : 'Verbindt met de app-registraties JorShell-Reader en JorShell-Operator (certificaat).'
      }
      className={cx(
        'inline-flex shrink-0 items-center gap-1 rounded px-1.5 py-0.5 text-[10px] font-semibold tracking-wide uppercase',
        'bg-raised text-fg-3 ring-line',
        className,
      )}
    >
      <Icon className="size-3" aria-hidden="true" />
      {delegated ? 'Eigen account' : 'App-registratie'}
    </span>
  );
}
/** Tenant name in its own accent color: used wherever an action is tied to a tenant. */
export function TenantChip({ tenant, className }: { tenant: Pick<Tenant, 'accentColor' | 'displayName'>; className?: string }) {
  return (
    <span
      className={cx('inline-flex min-w-0 items-center gap-1.5 rounded-md border px-1.5 py-0.5 text-xs font-medium text-fg', className)}
      style={{
        borderColor: `color-mix(in srgb, ${safeColor(tenant.accentColor)} 65%, transparent)`,
        backgroundColor: `color-mix(in srgb, ${safeColor(tenant.accentColor)} 14%, transparent)`,
      }}
    >
      <span className="size-2 shrink-0 rounded-full" style={{ backgroundColor: safeColor(tenant.accentColor) }} />
      <span className="truncate">{tenant.displayName}</span>
    </span>
  );
}

/** Marks a preview (a -WhatIf run): the run planned its changes but changed nothing. */
export function WhatIfBadge({ className }: { className?: string }) {
  return (
    <span
      title="Preview: er is niets gewijzigd"
      className={cx(
        'inline-flex shrink-0 items-center gap-1 rounded px-1.5 py-px text-[10px] font-semibold tracking-wide uppercase',
        'bg-preview/10 text-preview ring-preview/35',
        className,
      )}
    >
      <FlaskConical className="size-3" aria-hidden="true" />
      Preview
    </span>
  );
}

const CHANGE: Record<ChangeStatus, { label: string; icon: LucideIcon; className: string }> = {
  planned: { label: 'Gepland', icon: Clock3, className: 'text-preview' },
  done: { label: 'Uitgevoerd', icon: CircleCheck, className: 'text-risk-read' },
  skipped: { label: 'Overgeslagen', icon: SkipForward, className: 'text-risk-change' },
  failed: { label: 'Mislukt', icon: CircleX, className: 'text-risk-destructive' },
  declined: { label: 'Niet uitgevoerd', icon: Ban, className: 'text-muted' },
};

export function changeStatusLabel(status: ChangeStatus): string {
  return CHANGE[status].label;
}

/** What happened to one change: icon plus label, never color alone. */
export function ChangeStatusBadge({ status, className }: { status: ChangeStatus; className?: string }) {
  const meta = CHANGE[status];
  const Icon = meta.icon;
  return (
    <span className={cx('inline-flex shrink-0 items-center gap-1.5 text-xs font-medium', meta.className, className)}>
      <Icon className="size-3.5" aria-hidden="true" />
      {meta.label}
    </span>
  );
}
