import { Component, useEffect, useRef, useState, type ReactNode } from 'react';
import {
  ArrowRight,
  Check,
  CircleAlert,
  CircleCheck,
  CircleSlash,
  CircleX,
  Copy,
  Info,
  LoaderCircle,
  TriangleAlert,
  type LucideIcon,
} from 'lucide-react';
import type { RunStatus } from '../types';
import { cx } from '../lib/util';

/**
 * The content column of every page: 32 px on both sides, at most 1440 px wide, against the sidebar.
 * Banner, page head and content all sit in it, so their edges line up.
 */
export function PageContainer({ className, children }: { className?: string; children: ReactNode }) {
  return <div className={cx('w-full max-w-[1440px] px-8', className)}>{children}</div>;
}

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
    <header className={cx('shrink-0 border-b border-line bg-canvas pt-5 pb-4', className)}>
      <PageContainer>
        <div className="flex flex-wrap items-center gap-x-4 gap-y-3">
          {/* basis-64: the actions wrap below the title before the title can shrink to nothing. */}
          <div className="flex min-w-0 flex-1 basis-64 items-center gap-3">
            {leading}
            {Icon && !leading && (
              <span className="grid size-9 shrink-0 place-items-center rounded-lg border border-line bg-raised text-fg-3">
                <Icon className="size-4.5" aria-hidden="true" />
              </span>
            )}
            <div className="min-w-0">
              <h1 className="truncate text-title font-semibold tracking-tight text-fg">{title}</h1>
              {description && <div className="mt-0.5 text-[13px] text-muted">{description}</div>}
            </div>
          </div>
          {actions && <div className="flex shrink-0 flex-wrap items-center gap-2">{actions}</div>}
        </div>
        {children && <div className="mt-4">{children}</div>}
      </PageContainer>
    </header>
  );
}

/** A block of content on an overview screen (bg-page). */
export function Card({
  title,
  description,
  action,
  footer,
  children,
  className,
  bodyClassName,
}: {
  title?: ReactNode;
  description?: ReactNode;
  /** A link or button next to the title; in a narrow card it moves to the foot. */
  action?: ReactNode;
  /** Always in the foot of the card, on the right. */
  footer?: ReactNode;
  children: ReactNode;
  className?: string;
  bodyClassName?: string;
}) {
  return (
    <section className={cx('@container flex min-w-0 flex-col rounded-xl border border-line bg-card shadow-(--shadow-card)', className)}>
      {(title || action) && <CardHeader title={title} description={description} action={action} />}
      <div className={cx('min-w-0 flex-1 px-5 pt-3 pb-4', bodyClassName)}>{children}</div>
      {(footer || action) && (
        <div className={cx('-mt-2 flex items-center justify-end gap-2 px-5 pb-3', !footer && '@xs:hidden')}>
          {action && <div className="@xs:hidden">{action}</div>}
          {footer}
        </div>
      )}
    </section>
  );
}

/**
 * The head of a card: the title on one line (cut off with an ellipsis, never wrapped) and an
 * optional link on the right. Below 20rem of card width the link moves to the foot (see Card).
 */
export function CardHeader({ title, description, action }: { title?: ReactNode; description?: ReactNode; action?: ReactNode }) {
  return (
    <div className="flex items-center justify-between gap-3 px-5 pt-4">
      <div className="min-w-0">
        {title && <h2 className="truncate text-card-title font-semibold text-fg">{title}</h2>}
        {description && <p className="mt-0.5 text-xs text-muted">{description}</p>}
      </div>
      {action && <div className="hidden shrink-0 @xs:block">{action}</div>}
    </div>
  );
}

/** A link-like button in the corner of a card. */
export function CardLink({ onClick, children }: { onClick: () => void; children: ReactNode }) {
  return (
    <button
      type="button"
      onClick={onClick}
      className="group inline-flex items-center gap-1 rounded-md px-1.5 py-0.5 text-xs font-medium text-accent transition hover:bg-raised"
    >
      {children}
      <ArrowRight className="size-3 transition-transform motion-safe:group-hover:translate-x-0.5" aria-hidden="true" />
    </button>
  );
}

/** One number with a label: the tiles at the top of a dashboard. */
/** A key figure; with onClick the whole card is a button to the page behind the figure. */
export function Stat({
  label,
  value,
  unit,
  hint,
  tone = 'default',
  icon: Icon,
  onClick,
  title,
}: {
  label: ReactNode;
  value: ReactNode;
  unit?: string;
  hint?: ReactNode;
  tone?: 'default' | 'good' | 'warn' | 'bad';
  icon?: LucideIcon;
  onClick?: () => void;
  /** Tooltip with what the figure counts. */
  title?: string;
}) {
  const toneClass = { default: 'text-fg', good: 'text-risk-read', warn: 'text-risk-change', bad: 'text-risk-destructive' }[tone];
  const body = (
    <>
      <span className="flex items-center justify-between gap-2">
        <span className="flex min-w-0 items-center gap-2 truncate text-[13px] font-medium text-muted">{label}</span>
        {Icon && <Icon className="size-4 shrink-0 text-subtle" aria-hidden="true" />}
      </span>
      <span className="mt-2 flex items-baseline gap-1.5">
        <span className={cx('text-[28px] leading-none font-semibold tracking-tight tabular-nums', toneClass)}>
          {typeof value === 'number' && Number.isInteger(value) ? <CountUp value={value} /> : value}
        </span>
        {unit && <span className="text-xs text-muted">{unit}</span>}
      </span>
      {/* One line, so the figures of a row of tiles stand on one baseline. */}
      {hint && <span className="mt-2 block truncate text-xs leading-snug text-subtle">{hint}</span>}
    </>
  );
  const className = 'block h-full min-w-0 rounded-xl border border-line bg-card px-4 py-4 shadow-(--shadow-card)';
  return onClick ? (
    <button
      type="button"
      onClick={onClick}
      title={title}
      className={cx(className, 'lift w-full text-left hover:border-line-strong hover:bg-raised')}
    >
      {body}
    </button>
  ) : (
    <div className={className} title={title}>
      {body}
    </div>
  );
}

const reduceMotion = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches;

/** A whole number that counts up to its value when it appears or changes. */
export function CountUp({ value }: { value: number }) {
  const [shown, setShown] = useState(() => (reduceMotion() ? value : 0));
  const current = useRef(shown);
  useEffect(() => {
    const from = current.current;
    if (from === value || reduceMotion()) {
      current.current = value;
      setShown(value);
      return;
    }
    const start = performance.now();
    let frame = 0;
    const step = (now: number) => {
      const t = Math.min(1, (now - start) / 700);
      current.current = Math.round(from + (value - from) * (1 - (1 - t) ** 3));
      setShown(current.current);
      if (t < 1) frame = requestAnimationFrame(step);
    };
    frame = requestAnimationFrame(step);
    return () => cancelAnimationFrame(frame);
  }, [value]);
  return shown.toLocaleString('nl-NL');
}

const RUN_STATUS: Record<RunStatus, { label: string; icon: LucideIcon; className: string }> = {
  running: { label: 'Bezig', icon: LoaderCircle, className: 'text-risk-change bg-risk-change/10 ring-risk-change/35' },
  success: { label: 'Gereed', icon: CircleCheck, className: 'text-risk-read bg-risk-read/10 ring-risk-read/30' },
  failed: { label: 'Mislukt', icon: CircleX, className: 'text-risk-destructive bg-risk-destructive/10 ring-risk-destructive/35' },
  cancelled: { label: 'Gestopt', icon: CircleSlash, className: 'text-muted bg-raised ring-line' },
  interrupted: { label: 'Onderbroken', icon: TriangleAlert, className: 'text-muted bg-raised ring-line' },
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

/** Initials in a circle: the person in the top bar. */
export function Avatar({ name, className }: { name: string; className?: string }) {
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
      className={cx('grid size-7 shrink-0 place-items-center rounded-full bg-raised-2 text-[11px] font-semibold text-fg', className)}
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

const BANNER = {
  warning: { icon: TriangleAlert, className: 'border-risk-change/30 bg-risk-change/8', iconClass: 'text-risk-change' },
  danger: { icon: CircleAlert, className: 'border-risk-destructive/30 bg-risk-destructive/8', iconClass: 'text-risk-destructive' },
  info: { icon: Info, className: 'border-info/25 bg-info/8', iconClass: 'text-info' },
};

/** A message across the top of a screen, with an optional button on the right. */
export function Banner({
  tone = 'warning',
  action,
  children,
  className,
}: {
  tone?: keyof typeof BANNER;
  action?: ReactNode;
  children: ReactNode;
  className?: string;
}) {
  const meta = BANNER[tone];
  const Icon = meta.icon;
  return (
    <div
      role={tone === 'danger' ? 'alert' : 'status'}
      className={cx(
        'flex flex-wrap items-center gap-x-4 gap-y-2 rounded-xl border px-4 py-3 text-[13px] text-fg-2',
        meta.className,
        className,
      )}
    >
      <Icon className={cx('size-4.5 shrink-0', meta.iconClass)} aria-hidden="true" />
      <div className="min-w-0 flex-1 leading-relaxed">{children}</div>
      {action && <div className="shrink-0">{action}</div>}
    </div>
  );
}

/** Small icon button that copies a value, e.g. a tenant ID. */
export function CopyButton({ value, label }: { value: string; label: string }) {
  const [copied, setCopied] = useState(false);
  return (
    <button
      type="button"
      aria-label={copied ? 'Gekopieerd' : label}
      title={copied ? 'Gekopieerd' : label}
      onClick={() => {
        void navigator.clipboard.writeText(value).then(() => {
          setCopied(true);
          window.setTimeout(() => setCopied(false), 1500);
        });
      }}
      className="grid size-7 shrink-0 place-items-center rounded-md text-muted transition hover:bg-raised hover:text-fg"
    >
      {copied ? <Check className="pop size-3.5 text-risk-read" aria-hidden="true" /> : <Copy className="size-3.5" aria-hidden="true" />}
    </button>
  );
}

/**
 * Catches a render error in one part of the app, so the rest keeps working instead of the whole
 * page going blank. It tries again by itself when resetKey changes (another view, run or action).
 */
export class ErrorBoundary extends Component<
  { label: string; resetKey?: string | null; className?: string; children: ReactNode },
  { error: Error | null }
> {
  state: { error: Error | null } = { error: null };

  static getDerivedStateFromError(error: Error) {
    return { error };
  }

  componentDidUpdate(previous: { resetKey?: string | null }) {
    if (this.state.error && previous.resetKey !== this.props.resetKey) this.setState({ error: null });
  }

  render() {
    const { error } = this.state;
    if (!error) return this.props.children;
    return (
      <div role="alert" className={cx('flex min-w-0 items-start gap-3 bg-canvas px-6 py-5', this.props.className)}>
        <TriangleAlert className="mt-0.5 size-4 shrink-0 text-risk-destructive" aria-hidden="true" />
        <div className="min-w-0 flex-1">
          <p className="text-[13px] font-medium text-fg">{this.props.label} kon niet worden getoond.</p>
          <p className="mt-0.5 text-xs text-muted">Er ging iets mis bij het tonen. Runs die al liepen, lopen gewoon door.</p>
          <p className="mt-2 font-mono text-[11px] break-all text-subtle">{error.message}</p>
          <div className="mt-3 flex gap-2">
            <button type="button" onClick={() => this.setState({ error: null })} className={buttonClass.secondary}>
              Opnieuw proberen
            </button>
            <button type="button" onClick={() => window.location.reload()} className={buttonClass.secondary}>
              App opnieuw laden
            </button>
          </div>
        </div>
      </div>
    );
  }
}
