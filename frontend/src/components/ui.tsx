import type { ReactNode } from 'react';
import { CircleCheck, CircleSlash, CircleX, LoaderCircle, TriangleAlert, type LucideIcon } from 'lucide-react';
import type { RunStatus } from '../types';
import { cx } from '../lib/util';

/** The head of every screen: title, one line of explanation, and the actions of the screen on the right. */
export function PageHeader({
  title,
  description,
  icon: Icon,
  leading,
  actions,
  children,
  className,
}: {
  title: ReactNode;
  description?: ReactNode;
  icon?: LucideIcon;
  /** Shown before the title instead of an icon, e.g. the tenant color. */
  leading?: ReactNode;
  actions?: ReactNode;
  /** Below the title: tabs, filters or facts. */
  children?: ReactNode;
  className?: string;
}) {
  return (
    <header className={cx('shrink-0 border-b border-line bg-canvas px-6 pt-5 pb-4', className)}>
      <div className="flex flex-wrap items-start gap-x-4 gap-y-3">
        <div className="flex min-w-0 flex-1 items-start gap-3">
          {leading}
          {Icon && !leading && (
            <span className="mt-0.5 grid size-9 shrink-0 place-items-center rounded-lg border border-line bg-raised text-fg-3">
              <Icon className="size-4.5" aria-hidden="true" />
            </span>
          )}
          <div className="min-w-0">
            <h1 className="truncate text-xl leading-7 font-semibold tracking-tight text-fg">{title}</h1>
            {description && <div className="mt-0.5 text-[13px] text-muted">{description}</div>}
          </div>
        </div>
        {actions && <div className="flex shrink-0 flex-wrap items-center gap-2">{actions}</div>}
      </div>
      {children && <div className="mt-4">{children}</div>}
    </header>
  );
}

/** A block of content on an overview screen (bg-page). */
export function Card({
  title,
  description,
  action,
  children,
  className,
  bodyClassName,
}: {
  title?: ReactNode;
  description?: ReactNode;
  action?: ReactNode;
  children: ReactNode;
  className?: string;
  bodyClassName?: string;
}) {
  return (
    <section className={cx('flex min-w-0 flex-col rounded-xl border border-line bg-card shadow-(--shadow-card)', className)}>
      {(title || action) && (
        <div className="flex items-start justify-between gap-3 px-5 pt-4">
          <div className="min-w-0">
            {title && <h2 className="text-sm font-semibold text-fg">{title}</h2>}
            {description && <p className="mt-0.5 text-xs text-muted">{description}</p>}
          </div>
          {action && <div className="shrink-0">{action}</div>}
        </div>
      )}
      <div className={cx('min-w-0 flex-1 px-5 pt-3 pb-4', bodyClassName)}>{children}</div>
    </section>
  );
}

/** A link-like button in the corner of a card. */
export function CardLink({ onClick, children }: { onClick: () => void; children: ReactNode }) {
  return (
    <button type="button" onClick={onClick} className="rounded-md px-1.5 py-0.5 text-xs font-medium text-accent transition hover:bg-raised">
      {children}
    </button>
  );
}

/** One number with a label: the tiles at the top of a dashboard. */
export function Stat({
  label,
  value,
  unit,
  hint,
  tone = 'default',
  icon: Icon,
}: {
  label: string;
  value: ReactNode;
  unit?: string;
  hint?: ReactNode;
  tone?: 'default' | 'good' | 'warn' | 'bad';
  icon?: LucideIcon;
}) {
  const toneClass = { default: 'text-fg', good: 'text-risk-read', warn: 'text-risk-change', bad: 'text-risk-destructive' }[tone];
  return (
    <div className="min-w-0 rounded-xl border border-line bg-card px-5 py-4 shadow-(--shadow-card)">
      <div className="flex items-center justify-between gap-2">
        <span className="truncate text-xs font-medium text-muted">{label}</span>
        {Icon && <Icon className="size-4 shrink-0 text-subtle" aria-hidden="true" />}
      </div>
      <div className="mt-2 flex items-baseline gap-1.5">
        <span className={cx('text-[28px] leading-none font-semibold tracking-tight tabular-nums', toneClass)}>{value}</span>
        {unit && <span className="text-xs text-muted">{unit}</span>}
      </div>
      {hint && <div className="mt-2 truncate text-xs text-subtle">{hint}</div>}
    </div>
  );
}

const RUN_STATUS: Record<RunStatus, { label: string; icon: LucideIcon; className: string }> = {
  running: { label: 'Loopt', icon: LoaderCircle, className: 'text-accent bg-accent/10 ring-accent/30' },
  success: { label: 'Gereed', icon: CircleCheck, className: 'text-risk-read bg-risk-read/10 ring-risk-read/30' },
  failed: { label: 'Mislukt', icon: CircleX, className: 'text-risk-destructive bg-risk-destructive/10 ring-risk-destructive/35' },
  cancelled: { label: 'Gestopt', icon: CircleSlash, className: 'text-muted bg-raised ring-line' },
  interrupted: { label: 'Onderbroken', icon: TriangleAlert, className: 'text-risk-change bg-risk-change/10 ring-risk-change/35' },
};

/** Status of a run as a small label with an icon, never color alone. */
export function RunStatusBadge({ status, className }: { status: RunStatus; className?: string }) {
  const meta = RUN_STATUS[status];
  const Icon = meta.icon;
  return (
    <span
      className={cx(
        'inline-flex shrink-0 items-center gap-1 rounded-md px-1.5 py-px text-[11px] font-medium ring-1 ring-inset',
        meta.className,
        className,
      )}
    >
      <Icon className={cx('size-3', status === 'running' && 'animate-spin')} aria-hidden="true" />
      {meta.label}
    </span>
  );
}

/** Initials in a circle: the person in the top bar, or a tenant. */
export function Avatar({ name, color, className }: { name: string; color?: string; className?: string }) {
  const initials =
    name
      .split(/[\s._@\\-]+/)
      .filter(Boolean)
      .slice(0, 2)
      .map((part) => part[0]?.toUpperCase() ?? '')
      .join('') || '?';
  return (
    <span
      aria-hidden="true"
      className={cx('grid size-7 shrink-0 place-items-center rounded-full text-[11px] font-semibold text-white', className)}
      style={{ backgroundColor: color ?? 'var(--color-accent)' }}
    >
      {initials}
    </span>
  );
}

export const buttonClass = {
  primary:
    'inline-flex h-8 items-center gap-1.5 rounded-md bg-accent px-3 text-xs font-medium text-on-accent transition enabled:hover:bg-accent-hover enabled:motion-safe:active:scale-[.97] disabled:opacity-50',
  secondary:
    'inline-flex h-8 items-center gap-1.5 rounded-md border border-line bg-canvas px-3 text-xs font-medium text-fg-2 transition enabled:hover:border-line-strong enabled:hover:bg-raised enabled:hover:text-fg enabled:motion-safe:active:scale-[.97] disabled:opacity-50',
};

/** The icon square at the start of a page head (same as PageHeader's icon). */
export function HeaderIcon({ icon: Icon }: { icon: LucideIcon }) {
  return (
    <span className="grid size-9 shrink-0 place-items-center rounded-lg border border-line bg-raised text-fg-3" aria-hidden="true">
      <Icon className="size-4.5" />
    </span>
  );
}
