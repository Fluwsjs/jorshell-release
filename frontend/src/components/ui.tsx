import { Component, useEffect, useId, useRef, useState, type CSSProperties, type ReactNode } from 'react';
import {
  ArrowRight,
  Building2,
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
import type { RunStatus } from '../types';
import { cx, safeColor } from '../lib/util';
import { copyText } from '../lib/toast';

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
  /** Only on a detail screen (one tool, one item); overview screens have no icon by the title. */
  icon?: LucideIcon;
  /** Shown before the title instead of an icon, e.g. the tenant color. */
  leading?: ReactNode;
  actions?: ReactNode;
  /** Below the title: tabs, filters or facts. */
  children?: ReactNode;
  className?: string;
}) {
  return (
    <header className={cx('relative shrink-0 border-b border-line bg-canvas pt-6 pb-5', className)}>
      <PageContainer>
        <div className="flex flex-wrap items-center gap-x-4 gap-y-3">
          {/* basis-64: the actions wrap below the title before the title can shrink to nothing. */}
          <div className="flex min-w-0 flex-1 basis-64 items-center gap-3">
            {leading}
            {Icon && !leading && (
              <span className="grid size-10 shrink-0 place-items-center rounded-xl border border-accent/25 bg-accent/10 text-accent">
                <Icon className="size-5" strokeWidth={1.75} aria-hidden="true" />
              </span>
            )}
            <div className="min-w-0">
              <h1 className="truncate text-title font-semibold tracking-[-0.02em] text-fg">{title}</h1>
              {description && <div className="mt-1 text-body text-muted">{description}</div>}
            </div>
          </div>
          {/* max-w-full: in a narrow column the actions wrap among themselves instead of sticking out. */}
          {actions && <div className="flex max-w-full shrink-0 flex-wrap items-center gap-2">{actions}</div>}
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
  icon,
  action,
  footer,
  children,
  className,
  bodyClassName,
}: {
  title?: ReactNode;
  description?: ReactNode;
  /** A small icon before the title. */
  icon?: LucideIcon;
  /** A link or button next to the title; in a narrow card it moves to the foot. */
  action?: ReactNode;
  /** Always in the foot of the card, on the right. */
  footer?: ReactNode;
  children: ReactNode;
  className?: string;
  bodyClassName?: string;
}) {
  return (
    <section className={cx('surface @container flex min-w-0 flex-col rounded-2xl', className)}>
      {(title || action) && <CardHeader title={title} description={description} icon={icon} action={action} />}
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
export function CardHeader({
  title,
  description,
  icon: Icon,
  action,
}: {
  title?: ReactNode;
  description?: ReactNode;
  icon?: LucideIcon;
  action?: ReactNode;
}) {
  return (
    <div className="flex items-center justify-between gap-3 px-5 pt-4">
      <div className="flex min-w-0 items-center gap-2.5">
        {Icon && <Icon className="size-4 shrink-0 text-subtle" strokeWidth={1.75} aria-hidden="true" />}
        <div className="min-w-0">
          {title && <h2 className="truncate text-card-title font-semibold tracking-[-0.01em] text-fg">{title}</h2>}
          {description && <p className="mt-0.5 text-xs text-muted">{description}</p>}
        </div>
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

const TILE_TONE = {
  accent: 'border-accent/25 bg-accent/12 text-accent',
  default: 'border-line-strong/70 bg-raised-2 text-fg-3',
  good: 'border-risk-read/25 bg-risk-read/12 text-risk-read',
  warn: 'border-risk-change/25 bg-risk-change/12 text-risk-change',
  bad: 'border-risk-destructive/25 bg-risk-destructive/12 text-risk-destructive',
};

/** An icon in a small tinted tile, where the tone carries meaning: action rows (risk), feed items (status), tool cards. */
export function IconTile({
  icon: Icon,
  tone = 'accent',
  size = 'md',
  className,
}: {
  icon: LucideIcon;
  tone?: keyof typeof TILE_TONE;
  size?: 'sm' | 'md' | 'lg';
  className?: string;
}) {
  return (
    <span
      className={cx(
        'grid shrink-0 place-items-center border',
        { sm: 'size-7 rounded-lg', md: 'size-8 rounded-lg', lg: 'size-10 rounded-xl' }[size],
        TILE_TONE[tone],
        className,
      )}
      aria-hidden="true"
    >
      <Icon className={{ sm: 'size-3.5', md: 'size-4', lg: 'size-5' }[size]} strokeWidth={1.75} />
    </span>
  );
}

/**
 * A key figure; with onClick the whole card is a button to the page behind the figure. The tone
 * colors the figure and the icon; chart (a Sparkline) sits beside the figure.
 */
export function Stat({
  label,
  value,
  unit,
  hint,
  tone = 'default',
  icon: Icon,
  chart,
  onClick,
  title,
}: {
  label: ReactNode;
  value: ReactNode;
  unit?: string;
  hint?: ReactNode;
  tone?: 'default' | 'good' | 'warn' | 'bad';
  icon?: LucideIcon;
  /** A small chart beside the figure, e.g. a Sparkline of the last days. */
  chart?: ReactNode;
  onClick?: () => void;
  /** Tooltip with what the figure counts. */
  title?: string;
}) {
  const valueClass = { default: 'text-fg', good: 'text-risk-read', warn: 'text-risk-change', bad: 'text-risk-destructive' }[tone];
  const body = (
    <>
      <span className="flex items-center gap-2">
        {Icon && (
          <Icon
            className={cx('size-3.5 shrink-0', tone === 'default' ? 'text-subtle' : valueClass)}
            strokeWidth={1.75}
            aria-hidden="true"
          />
        )}
        <span className="flex min-w-0 items-center gap-2 truncate text-xs font-medium text-muted">{label}</span>
      </span>
      <span className="mt-3 flex items-end justify-between gap-3">
        <span className="flex items-baseline gap-1.5">
          <span className={cx('text-[2rem] leading-none font-semibold tracking-[-0.03em] tabular-nums', valueClass)}>
            {typeof value === 'number' && Number.isInteger(value) ? <CountUp value={value} /> : value}
          </span>
          {unit && <span className="text-xs text-muted">{unit}</span>}
        </span>
        {chart && <span className="mb-0.5 shrink-0">{chart}</span>}
      </span>
      {/* One line, so the figures of a row of tiles stand on one baseline. */}
      {hint && <span className="mt-2.5 block truncate border-t border-line-subtle pt-2.5 text-xs leading-snug text-subtle">{hint}</span>}
    </>
  );
  const className = 'surface block h-full min-w-0 rounded-2xl px-4 pt-4 pb-3';
  return onClick ? (
    <button
      type="button"
      onClick={onClick}
      data-tip={title}
      className={cx(
        className,
        'group w-full text-left transition duration-150 hover:-translate-y-px hover:border-line-strong motion-reduce:hover:translate-y-0',
      )}
    >
      {body}
    </button>
  ) : (
    <div className={className} data-tip={title}>
      {body}
    </div>
  );
}

/**
 * A row of values as a small line with a soft area under it; the last point is marked. Decorative
 * next to a figure that says the same, so it is hidden from screen readers.
 */
export function Sparkline({
  values,
  tone = 'accent',
  width = 88,
  height = 32,
}: {
  values: number[];
  tone?: 'accent' | 'good' | 'warn' | 'bad';
  width?: number;
  height?: number;
}) {
  const id = useId();
  // Without at least two points or with nothing but zeros the line says nothing: leave it out.
  if (values.length < 2 || values.every((v) => v === 0)) return null;
  const max = Math.max(...values, 1);
  const min = Math.min(...values, 0);
  const step = width / (values.length - 1);
  const y = (v: number) => 3 + (height - 6) * (1 - (v - min) / (max - min || 1));
  const points = values.map((v, i) => `${(i * step).toFixed(1)},${y(v).toFixed(1)}`);
  const color = {
    accent: 'var(--color-accent)',
    good: 'var(--color-risk-read)',
    warn: 'var(--color-risk-change-fill)',
    bad: 'var(--color-risk-destructive)',
  }[tone];
  return (
    <svg width={width} height={height} viewBox={`0 0 ${width} ${height}`} aria-hidden="true" className="overflow-visible">
      <defs>
        <linearGradient id={id} x1="0" x2="0" y1="0" y2="1">
          <stop offset="0%" stopColor={color} stopOpacity="0.28" />
          <stop offset="100%" stopColor={color} stopOpacity="0" />
        </linearGradient>
      </defs>
      <polygon points={`0,${height} ${points.join(' ')} ${width},${height}`} fill={`url(#${CSS.escape(id)})`} />
      <polyline points={points.join(' ')} fill="none" stroke={color} strokeWidth="1.75" strokeLinejoin="round" strokeLinecap="round" />
      <circle cx={width} cy={y(values[values.length - 1])} r="2.5" fill={color} />
    </svg>
  );
}

/**
 * The security score as a 270° gauge with tick marks and a gradient arc, the figure large in the
 * middle. The figure and the label carry the meaning; the color only supports it.
 */
export function ScoreGauge({
  score,
  tone,
  size = 208,
  label,
  children,
}: {
  score: number | null;
  tone: 'default' | 'good' | 'warn' | 'bad';
  size?: number;
  label: string;
  children?: ReactNode;
}) {
  const id = useId();
  const stroke = 12;
  const radius = (size - stroke) / 2 - 8;
  const c = size / 2;
  const sweep = 270;
  const length = (2 * Math.PI * radius * sweep) / 360;
  const color = {
    default: 'var(--color-accent)',
    good: 'var(--color-risk-read)',
    warn: 'var(--color-risk-change-fill)',
    bad: 'var(--color-risk-destructive)',
  }[tone];
  const arc = (deg: number) => {
    const a = ((135 + deg) * Math.PI) / 180;
    return [c + radius * Math.cos(a), c + radius * Math.sin(a)];
  };
  const [sx, sy] = arc(0);
  const [ex, ey] = arc(sweep);
  const path = `M ${sx} ${sy} A ${radius} ${radius} 0 1 1 ${ex} ${ey}`;
  const ticks = Array.from({ length: 28 }, (_, i) => {
    const a = ((135 + (i * sweep) / 27) * Math.PI) / 180;
    const r1 = radius + stroke / 2 + 4;
    const r2 = r1 + (i % 9 === 0 ? 6 : 3);
    return { x1: c + r1 * Math.cos(a), y1: c + r1 * Math.sin(a), x2: c + r2 * Math.cos(a), y2: c + r2 * Math.sin(a), major: i % 9 === 0 };
  });
  return (
    <div
      className="relative grid shrink-0 place-items-center"
      style={{ width: size, height: size }}
      role="img"
      aria-label={score === null ? `${label}: geen score` : `${label}: ${score} van 100`}
    >
      <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} className="absolute inset-0" aria-hidden="true">
        <defs>
          <linearGradient id={id} x1="0" x2="1" y1="1" y2="0">
            <stop offset="0%" stopColor={color} stopOpacity="0.55" />
            <stop offset="100%" stopColor={color} />
          </linearGradient>
        </defs>
        {ticks.map((t, i) => (
          <line key={i} {...t} strokeWidth={t.major ? 1.5 : 1} className={t.major ? 'stroke-line-strong' : 'stroke-line'} />
        ))}
        <path d={path} fill="none" strokeWidth={stroke} strokeLinecap="round" className="stroke-raised-2" />
        {score !== null && score > 0 && (
          <path
            d={path}
            fill="none"
            strokeWidth={stroke}
            strokeLinecap="round"
            stroke={`url(#${CSS.escape(id)})`}
            className="ring-draw"
            strokeDasharray={length}
            strokeDashoffset={length * (1 - Math.min(100, score) / 100)}
            style={{ '--ring-length': `${length}px` } as CSSProperties}
          />
        )}
      </svg>
      <div className="relative text-center" aria-hidden="true">
        <span className="block text-hero font-semibold tracking-[-0.04em] text-fg tabular-nums">
          {score === null ? '–' : <CountUp value={score} />}
        </span>
        {children}
      </div>
    </div>
  );
}

/** Below 50 bad, below 80 attention, else good: the same bands on every screen with a score. */
export function scoreTone(score: number | null): 'default' | 'good' | 'warn' | 'bad' {
  if (score === null) return 'default';
  return score >= 80 ? 'good' : score >= 50 ? 'warn' : 'bad';
}

/**
 * A score of 0-100 as a ring, with the figure in the middle. The tone colors the arc; the figure and
 * the label carry the meaning, so it never rests on color alone.
 */
export function ScoreRing({
  score,
  tone,
  size = 128,
  label,
  children,
}: {
  score: number | null;
  tone: 'default' | 'good' | 'warn' | 'bad';
  size?: number;
  /** What the score measures, for screen readers. */
  label: string;
  /** Below the figure, inside the ring. */
  children?: ReactNode;
}) {
  const stroke = size >= 96 ? 8 : 5;
  const radius = (size - stroke) / 2;
  const length = 2 * Math.PI * radius;
  const arc = { default: 'stroke-raised-2', good: 'stroke-risk-read', warn: 'stroke-risk-change-fill', bad: 'stroke-risk-destructive' }[
    tone
  ];
  return (
    <div
      className="relative grid shrink-0 place-items-center"
      style={{ width: size, height: size }}
      role="img"
      aria-label={score === null ? `${label}: geen score` : `${label}: ${score} van 100`}
    >
      <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} className="absolute inset-0 -rotate-90" aria-hidden="true">
        <circle cx={size / 2} cy={size / 2} r={radius} fill="none" strokeWidth={stroke} className="stroke-raised-2" />
        {score !== null && score > 0 && (
          <circle
            cx={size / 2}
            cy={size / 2}
            r={radius}
            fill="none"
            strokeWidth={stroke}
            strokeLinecap="round"
            className={cx('ring-draw', arc)}
            strokeDasharray={length}
            strokeDashoffset={length * (1 - Math.min(100, score) / 100)}
            style={{ '--ring-length': `${length}px` } as CSSProperties}
          />
        )}
      </svg>
      <div className="relative text-center" aria-hidden="true">
        <span
          className={cx('block leading-none font-semibold tracking-tight tabular-nums', size >= 96 ? 'text-display' : 'text-card-title')}
        >
          {score === null ? '–' : <CountUp value={score} />}
        </span>
        {children}
      </div>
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

/** The colors of a small status label: one set for run, check, table, risk and finding badges. */
export const toneClass = {
  good: 'text-risk-read bg-risk-read/10 ring-risk-read/30',
  warn: 'text-risk-change bg-risk-change/10 ring-risk-change/35',
  bad: 'text-risk-destructive bg-risk-destructive/10 ring-risk-destructive/35',
  info: 'text-info bg-info/10 ring-info/30',
  neutral: 'text-muted bg-raised ring-line',
};

/** The shape of every small status label; combine with a toneClass. */
export const badgeClass = 'inline-flex shrink-0 items-center gap-1 rounded-md px-1.5 py-px text-meta font-medium ring-1 ring-inset';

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
  'inline-flex h-8 shrink-0 items-center justify-center gap-1.5 rounded-md px-3 text-xs font-medium transition duration-150 enabled:motion-safe:active:scale-[.97] disabled:cursor-not-allowed disabled:text-subtle';

/** The buttons of the app. primary: the one main action of a screen or panel; danger: a destructive confirmation. */
export const buttonClass = {
  primary: `${buttonBase} bg-accent-solid text-on-accent shadow-[inset_0_1px_0_rgb(255_255_255/0.12)] enabled:hover:bg-accent-solid-hover disabled:bg-raised disabled:shadow-none`,
  secondary: `${buttonBase} border border-line-strong/70 bg-raised/70 text-fg-2 shadow-[inset_0_1px_0_var(--surface-edge)] enabled:hover:border-line-strong enabled:hover:bg-raised-2 enabled:hover:text-fg disabled:bg-transparent disabled:shadow-none`,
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
export const segmentedClass = 'flex items-center gap-0.5 rounded-lg border border-line bg-well/60 p-0.5';

/** One option in a segmentedClass frame. */
export const segmentClass = (active: boolean) =>
  cx(
    'flex h-full items-center gap-1.5 rounded-md px-2.5 text-xs transition duration-150',
    active
      ? 'bg-raised-2 font-medium text-fg shadow-[inset_0_1px_0_var(--surface-edge),0_1px_2px_rgb(0_0_0/0.3)] ring-1 ring-line-strong ring-inset'
      : 'text-muted hover:text-fg-2',
  );

/** A filter that switches on and off on its own (several can be on): a pill with aria-pressed. */
export const chipClass = (active: boolean) =>
  cx(
    'inline-flex h-7 items-center gap-1.5 rounded-full border px-2.5 text-xs transition duration-150',
    active ? 'border-accent/60 bg-accent/10 text-fg' : 'border-line text-muted hover:border-line-strong hover:bg-raised/60 hover:text-fg-2',
  );

/** A menu or popover that hangs under its button: add the position (top-full right-0 mt-1.5) and a width. */
export const popoverClass = 'pop-in absolute z-40 rounded-xl border border-line-strong/70 bg-card shadow-(--shadow-pop)';

/** One row in a menu: icon, label and an optional mark on the right. */
export const menuItemClass =
  'flex h-8 w-full items-center gap-2.5 rounded-md px-2.5 text-left text-body text-fg-2 transition duration-150 enabled:hover:bg-raised enabled:hover:text-fg disabled:cursor-not-allowed disabled:opacity-50';

/** A key on the keyboard, as in Ctrl K or Esc. */
export const kbdClass = 'rounded-sm border border-line bg-raised px-1.5 py-px font-sans text-meta leading-4 text-muted';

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
        'flex flex-wrap items-center gap-x-4 gap-y-2 rounded-xl border px-4 py-3 text-body text-fg-2',
        meta.className,
        className,
      )}
    >
      <Icon className={cx('size-4.5 shrink-0', meta.iconClass, busy && 'animate-spin')} aria-hidden="true" />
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
      className="reveal fixed inset-0 z-50 grid place-items-center bg-well/70 p-6 backdrop-blur-sm"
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
        className="pop-in flex max-h-full w-full max-w-md flex-col rounded-2xl border border-line-strong/70 bg-card shadow-pop focus:outline-none"
      >
        <div className="flex items-start gap-3 px-5 pt-5 pb-3">
          {tone === 'danger' && (
            <span className="grid size-8 shrink-0 place-items-center rounded-lg bg-risk-destructive/12 text-risk-destructive">
              <TriangleAlert className="size-4" aria-hidden="true" />
            </span>
          )}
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

/** The tenant's own color as a block with a building: recognisable at a glance. */
export function TenantMark({ color, className }: { color: string; className?: string }) {
  const tint = safeColor(color);
  return (
    <span
      className={cx('grid size-10 shrink-0 place-items-center rounded-lg border', className)}
      style={{
        backgroundColor: `color-mix(in srgb, ${tint} 16%, transparent)`,
        borderColor: `color-mix(in srgb, ${tint} 45%, transparent)`,
        color: tint,
      }}
      aria-hidden="true"
    >
      <Building2 className="size-5" />
    </span>
  );
}
