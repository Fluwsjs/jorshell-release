import { Component, useEffect, useId, useRef, useState, type ReactNode } from 'react';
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
  X,
  type LucideIcon,
} from 'lucide-react';
import type { RunStatus, Tenant } from '../types';
import { cx, safeColor } from '../lib/util';
import { copyText } from '../lib/toast';

/**
 * The content column of every page: 24 px on both sides, at most 1440 px wide, against the sidebar.
 * Banner, page head and content all sit in it, so their edges line up.
 */
export function PageContainer({ className, children }: { className?: string; children: ReactNode }) {
  return <div className={cx('w-full max-w-[1440px] px-6', className)}>{children}</div>;
}

/** The head of every screen: title, one line of explanation, and the actions of the screen on the right. */
export function PageHeader({
  title,
  description,
  icon: Icon,
  actions,
  children,
  className,
}: {
  title: ReactNode;
  description?: ReactNode;
  /** Only on a detail screen (one tool, one item); overview screens have no icon by the title. */
  icon?: LucideIcon;
  actions?: ReactNode;
  /** Below the title: tabs, filters or facts. */
  children?: ReactNode;
  className?: string;
}) {
  return (
    <header className={cx('relative shrink-0 border-b border-line bg-canvas py-4', className)}>
      <PageContainer>
        <div className="flex flex-wrap items-center gap-x-6 gap-y-3">
          {/* basis-64: the actions wrap below the title before the title can shrink to nothing. */}
          <div className="min-w-0 flex-1 basis-64">
            <div className="flex min-w-0 items-center gap-2.5">
              {Icon && <Icon className="size-5 shrink-0 text-accent" strokeWidth={1.75} aria-hidden="true" />}
              <h1 className="truncate text-title font-semibold tracking-[-0.015em] text-fg">{title}</h1>
            </div>
            {description && <div className="mt-0.5 text-dense text-muted">{description}</div>}
          </div>
          {/* max-w-full: in a narrow column the actions wrap among themselves instead of sticking out. */}
          {actions && <div className="flex max-w-full shrink-0 flex-wrap items-center gap-2">{actions}</div>}
        </div>
        {children && <div className="mt-3.5">{children}</div>}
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
    <section className={cx('surface @container flex min-w-0 flex-col rounded-xl', className)}>
      {(title || action) && <CardHeader title={title} description={description} action={action} />}
      <div className={cx('min-w-0 flex-1 px-4 pt-2.5 pb-4', bodyClassName)}>{children}</div>
      {(footer || action) && (
        <div className={cx('-mt-2 flex items-center justify-end gap-2 px-4 pb-3', !footer && '@xs:hidden')}>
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
    <div className="flex items-center justify-between gap-3 px-4 pt-3.5">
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

type ScoreTone = 'default' | 'good' | 'warn' | 'bad';

const TONE_FILL: Record<ScoreTone, string> = {
  default: 'bg-subtle',
  good: 'bg-risk-read',
  warn: 'bg-risk-change-fill',
  bad: 'bg-risk-destructive',
};

/**
 * A row of values as a small line; the last point is marked. Decorative next to a figure that says
 * the same, so it is hidden from screen readers.
 */
export function Sparkline({
  values,
  tone = 'accent',
  width = 88,
  height = 32,
}: {
  values: number[];
  tone?: 'accent' | 'bad';
  width?: number;
  height?: number;
}) {
  // Without at least two points or with nothing but zeros the line says nothing: leave it out.
  if (values.length < 2 || values.every((v) => v === 0)) return null;
  const max = Math.max(...values, 1);
  const min = Math.min(...values, 0);
  const step = width / (values.length - 1);
  const y = (v: number) => 3 + (height - 6) * (1 - (v - min) / (max - min || 1));
  const color = tone === 'bad' ? 'var(--color-risk-destructive)' : 'var(--color-accent)';
  return (
    <svg width={width} height={height} viewBox={`0 0 ${width} ${height}`} aria-hidden="true" className="overflow-visible">
      <polyline
        points={values.map((v, i) => `${(i * step).toFixed(1)},${y(v).toFixed(1)}`).join(' ')}
        fill="none"
        stroke={color}
        strokeWidth="1.5"
        strokeLinejoin="round"
        strokeLinecap="round"
      />
      <circle cx={width} cy={y(values[values.length - 1])} r="2.5" fill={color} />
    </svg>
  );
}

/** A score of 0-100 as a thin bar, in the color of its band. Always beside the figure itself. */
export function Meter({ score, className }: { score: number | null; className?: string }) {
  return (
    <span className={cx('block h-1 overflow-hidden rounded-full bg-raised-2', className)} aria-hidden="true">
      {score !== null && score > 0 && (
        <span
          className={cx('grow-x block h-full rounded-full', TONE_FILL[scoreTone(score)])}
          style={{ width: `${Math.min(100, score)}%` }}
        />
      )}
    </span>
  );
}

/**
 * The one score a screen is about: the figure large, and a bar with ticks at the borders of the
 * bands (50 and 80), so you see how far it is from the next one.
 */
export function ScoreFigure({ score, label }: { score: number | null; label: string }) {
  return (
    <div role="img" aria-label={score === null ? `${label}: geen score` : `${label}: ${score} van 100`}>
      <p className="flex items-baseline gap-2" aria-hidden="true">
        <span className="text-display font-semibold tracking-[-0.04em] text-fg tabular-nums">
          {score === null ? '–' : <CountUp value={score} />}
        </span>
        <span className="text-dense text-muted">van 100</span>
      </p>
      <div className="relative mt-3.5" aria-hidden="true">
        <Meter score={score} className="h-1.5" />
        <span className="absolute top-full left-1/2 mt-1 h-1 w-px bg-subtle" />
        <span className="absolute top-full left-[80%] mt-1 h-1 w-px bg-subtle" />
      </div>
    </div>
  );
}

/** Below 50 bad, below 80 attention, else good: the same bands on every screen with a score. */
export function scoreTone(score: number | null): ScoreTone {
  if (score === null) return 'default';
  return score >= 80 ? 'good' : score >= 50 ? 'warn' : 'bad';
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

/** The colors of a small status label: one set for run, check, table, risk and finding badges. */
export const toneClass = {
  good: 'text-risk-read bg-risk-read/12',
  warn: 'text-risk-change bg-risk-change/10',
  bad: 'text-risk-destructive bg-risk-destructive/10',
  info: 'text-info bg-info/10',
  neutral: 'text-fg-3 bg-raised-2',
};

/** The shape of every small status label; combine with a toneClass. */
export const badgeClass = 'inline-flex shrink-0 items-center gap-1 rounded-sm px-1.5 py-px text-meta font-medium';

const RUN_STATUS: Record<RunStatus, { label: string; icon: LucideIcon; className: string }> = {
  running: { label: 'Bezig', icon: LoaderCircle, className: toneClass.info },
  success: { label: 'Gereed', icon: CircleCheck, className: toneClass.good },
  failed: { label: 'Mislukt', icon: CircleX, className: toneClass.bad },
  cancelled: { label: 'Gestopt', icon: CircleSlash, className: toneClass.neutral },
  interrupted: { label: 'Onderbroken', icon: TriangleAlert, className: toneClass.neutral },
};

/** Status of a run as a small label with an icon, never color alone. */
export function RunStatusBadge({ status, className }: { status: RunStatus; className?: string }) {
  const meta = RUN_STATUS[status];
  const Icon = meta.icon;
  return (
    <span className={cx(badgeClass, meta.className, className)}>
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
      className={cx('grid size-7 shrink-0 place-items-center rounded-full bg-raised-2 text-meta font-semibold text-fg', className)}
    >
      {initials}
    </span>
  );
}

const buttonBase =
  'inline-flex h-8 shrink-0 items-center justify-center gap-1.5 rounded-md px-3 text-xs font-medium whitespace-nowrap transition-colors duration-(--duration-fast) disabled:cursor-not-allowed disabled:text-subtle';

/** The buttons of the app. primary: the one main action of a screen or panel; danger: a destructive confirmation. */
export const buttonClass = {
  primary: `${buttonBase} bg-accent-solid text-on-accent enabled:hover:bg-accent-solid-hover disabled:bg-raised`,
  secondary: `${buttonBase} border border-line text-fg-2 enabled:hover:border-line-strong enabled:hover:bg-raised enabled:hover:text-fg`,
  ghost: `${buttonBase} text-fg-3 enabled:hover:bg-raised enabled:hover:text-fg`,
  /** Blue outline, for a next step beside the main button, such as signing in. */
  outline: `${buttonBase} border border-accent/50 text-accent enabled:hover:bg-accent/10 disabled:border-line`,
  /** Red outline: a destructive step that is not the final confirmation (stop a run, remove an item). */
  dangerOutline: `${buttonBase} border border-risk-destructive/50 text-risk-destructive enabled:hover:bg-risk-destructive/10 disabled:border-line`,
  danger: `${buttonBase} bg-risk-destructive font-semibold text-on-risk enabled:hover:brightness-110 disabled:bg-raised`,
  /** Square, for an icon alone: always give it an aria-label and a title. */
  icon: 'grid size-7 shrink-0 place-items-center rounded-md text-muted transition duration-150 enabled:hover:bg-raised enabled:hover:text-fg disabled:cursor-not-allowed disabled:opacity-50',
};

/** A segmented control: options side by side in one frame, one chosen. Give the frame its height (h-7, h-9). */
export const segmentedClass = 'flex items-center gap-0.5 rounded-lg border border-line p-0.5';

/** One option in a segmentedClass frame. */
export const segmentClass = (active: boolean) =>
  cx(
    'flex h-full items-center gap-1.5 rounded-sm px-2.5 text-xs whitespace-nowrap transition-colors duration-(--duration-fast)',
    active ? 'bg-raised-2 font-medium text-fg' : 'text-muted hover:text-fg-2',
  );

/** A filter that switches on and off on its own (several can be on): a pill with aria-pressed. */
export const chipClass = (active: boolean) =>
  cx(
    'inline-flex h-7 items-center gap-1.5 rounded-md border px-2.5 text-xs transition-colors duration-(--duration-fast)',
    active
      ? 'border-line-strong bg-raised-2 text-fg'
      : 'border-line text-muted hover:border-line-strong hover:bg-raised/60 hover:text-fg-2',
  );

/** A menu or popover that hangs under its button: add the position (top-full right-0 mt-1.5) and a width. */
export const popoverClass = 'pop-in absolute z-40 rounded-xl border border-line bg-card shadow-pop';

/** One row in a menu: icon, label and an optional mark on the right. */
export const menuItemClass =
  'flex h-8 w-full items-center gap-2.5 rounded-md px-2.5 text-left text-body text-fg-2 transition duration-150 enabled:hover:bg-raised enabled:hover:text-fg disabled:cursor-not-allowed disabled:opacity-50';

/** A key on the keyboard, as in Ctrl K or Esc. */
export const kbdClass = 'rounded-sm border border-line px-1.5 py-px font-sans text-meta leading-4 text-muted';

/** Search fields and selects in a filter bar: one height, radius and focus ring on every page. Add the width and padding. */
export const fieldClass =
  'h-8 rounded-lg border border-line-input bg-canvas text-xs text-fg placeholder:text-subtle transition duration-150 focus:border-accent/70 focus:ring-2 focus:ring-accent/20 focus:outline-none';

const BANNER = {
  warning: { icon: TriangleAlert, className: 'border-risk-change/30 bg-risk-change/8', iconClass: 'text-risk-change' },
  danger: { icon: CircleAlert, className: 'border-risk-destructive/30 bg-risk-destructive/8', iconClass: 'text-risk-destructive' },
  info: { icon: Info, className: 'border-info/25 bg-info/8', iconClass: 'text-info' },
  success: { icon: CircleCheck, className: 'border-risk-read/30 bg-risk-read/8', iconClass: 'text-risk-read' },
};

/**
 * The one look for a message on a page or in a form (an error, a warning, a success, something
 * busy), with an optional button on the right. busy shows a spinner instead of the icon.
 */
export function Banner({
  tone = 'warning',
  busy = false,
  action,
  children,
  className,
}: {
  tone?: keyof typeof BANNER;
  busy?: boolean;
  action?: ReactNode;
  children: ReactNode;
  className?: string;
}) {
  const meta = BANNER[tone];
  const Icon = busy ? LoaderCircle : meta.icon;
  return (
    <div
      role={tone === 'danger' ? 'alert' : 'status'}
      className={cx(
        'flex flex-wrap items-center gap-x-4 gap-y-2 rounded-xl border px-4 py-2.5 text-dense text-fg-2',
        meta.className,
        className,
      )}
    >
      <Icon className={cx('size-4 shrink-0', meta.iconClass, busy && 'animate-spin')} aria-hidden="true" />
      <div className="min-w-0 flex-1 leading-relaxed">{children}</div>
      {action && <div className="shrink-0">{action}</div>}
    </div>
  );
}

const FOCUSABLE =
  'button:not(:disabled), input:not(:disabled), select:not(:disabled), textarea:not(:disabled), a[href], [tabindex]:not([tabindex="-1"])';

/**
 * A modal dialog: title, a short description, the content, and the buttons in the foot (cancel
 * first, the confirming button last). Escape, the close button and a click beside it close it; Tab
 * stays inside, and focus goes back to where it was. tone 'danger' marks a destructive confirmation.
 */
export function Dialog({
  title,
  description,
  tone,
  onClose,
  footer,
  children,
}: {
  title: ReactNode;
  description?: ReactNode;
  tone?: 'danger';
  onClose: () => void;
  footer?: ReactNode;
  children?: ReactNode;
}) {
  const titleId = useId();
  const descriptionId = useId();
  const box = useRef<HTMLDivElement>(null);
  // A ref, so a new onClose on every render does not re-run the effect (and move focus back).
  const close = useRef(onClose);
  close.current = onClose;

  useEffect(() => {
    const previous = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    if (box.current && !box.current.contains(document.activeElement)) box.current.focus();
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        close.current();
      } else if (event.key === 'Tab' && box.current) {
        const items = box.current.querySelectorAll<HTMLElement>(FOCUSABLE);
        const first = items[0];
        const last = items[items.length - 1];
        if (event.shiftKey && (document.activeElement === first || document.activeElement === box.current)) {
          event.preventDefault();
          last?.focus();
        } else if (!event.shiftKey && document.activeElement === last) {
          event.preventDefault();
          first?.focus();
        }
      }
    };
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('keydown', onKey);
      previous?.focus();
    };
  }, []);

  return (
    <div
      className="reveal fixed inset-0 z-50 grid place-items-center bg-black/55 p-6"
      role="presentation"
      onMouseDown={(event) => event.target === event.currentTarget && close.current()}
    >
      <div
        ref={box}
        tabIndex={-1}
        role={tone === 'danger' ? 'alertdialog' : 'dialog'}
        aria-modal="true"
        aria-labelledby={titleId}
        aria-describedby={description ? descriptionId : undefined}
        className="pop-in flex max-h-full w-full max-w-md flex-col rounded-3xl border border-line bg-card shadow-pop focus:outline-none"
      >
        <div className="flex items-start gap-3 px-5 pt-5 pb-3">
          {tone === 'danger' && <TriangleAlert className="mt-0.5 size-4 shrink-0 text-risk-destructive" aria-hidden="true" />}
          <div className="min-w-0 flex-1">
            <h2 id={titleId} className="text-card-title font-semibold text-fg">
              {title}
            </h2>
            {description && (
              <p id={descriptionId} className="mt-1 text-body text-muted">
                {description}
              </p>
            )}
          </div>
          <button
            type="button"
            onClick={() => close.current()}
            aria-label="Sluiten"
            data-tip="Sluiten"
            className={cx(buttonClass.icon, '-mt-1 -mr-1.5')}
          >
            <X className="size-4" aria-hidden="true" />
          </button>
        </div>
        {children && <div className="min-h-0 overflow-y-auto px-5 pb-4 text-body text-fg-3">{children}</div>}
        {footer && <div className="flex justify-end gap-2 border-t border-line px-5 py-3">{footer}</div>}
      </div>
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
      data-tip={copied ? 'Gekopieerd' : label}
      onClick={() => {
        void copyText(value).then((ok) => {
          if (!ok) return;
          setCopied(true);
          window.setTimeout(() => setCopied(false), 1500);
        });
      }}
      className={buttonClass.icon}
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
          <p className="text-body font-medium text-fg">{this.props.label} kon niet worden getoond.</p>
          <p className="mt-0.5 text-xs text-muted">Er ging iets mis bij het tonen. Runs die al liepen, lopen gewoon door.</p>
          <p className="mt-2 font-mono text-meta break-all text-subtle">{error.message}</p>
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

/** A tenant's mark: its first letter on its own color, recognisable at a glance. children: a status dot in the corner. */
export function TenantMark({
  tenant,
  className,
  children,
}: {
  tenant: Pick<Tenant, 'displayName' | 'accentColor'>;
  className?: string;
  children?: ReactNode;
}) {
  const tint = safeColor(tenant.accentColor);
  return (
    <span
      className={cx('relative grid size-7 shrink-0 place-items-center rounded-md text-dense font-semibold text-fg', className)}
      style={{ backgroundColor: `color-mix(in srgb, ${tint} 38%, var(--color-card))` }}
      aria-hidden="true"
    >
      {tenant.displayName.trim().charAt(0).toUpperCase() || '?'}
      {children}
    </span>
  );
}
