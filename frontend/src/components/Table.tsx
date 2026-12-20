import type { KeyboardEvent, MouseEvent, ReactNode } from 'react';
import { CircleCheck, CircleMinus, CircleX, RotateCw, TriangleAlert, type LucideIcon } from 'lucide-react';
import { EmptyState } from './EmptyState';
import { badgeClass, buttonClass, toneClass } from './ui';
import { cx } from '../lib/util';

/**
 * The shared look of every table: result tables, run history, audit log and package library.
 * Header cells align like their column (numbers right), rows have one hover and one selected style.
 */
export const tableClass = {
  table: 'w-full border-separate border-spacing-0 text-dense',
  thead: 'sticky top-0 z-10',
  th: 'h-9 border-b border-line bg-panel px-3 text-left text-micro font-semibold tracking-[0.06em] whitespace-nowrap text-subtle uppercase',
  td: 'border-b border-line-subtle px-3 py-2',
  // The row also lights up while its button has keyboard focus, not only the button's outline.
  row: 'transition-colors duration-100 hover:bg-accent/[0.045] has-[:focus-visible]:bg-accent/[0.07]',
  rowSelected: 'bg-accent/10 shadow-[inset_3px_0_0_var(--color-accent)] hover:bg-accent/12',
  /** A row that opens something on a click anywhere (see clickRow). */
  rowClickable: 'cursor-pointer',
  /** The cell's main button, the target of arrow-key navigation. */
  rowButton: 'rounded-sm text-left focus-visible:outline-offset-1',
};

/**
 * Arrow up/down, Home and End move focus between the rows' main buttons (marked data-row-focus);
 * Enter and Space are left to the button itself.
 */
export function moveRowFocus(event: KeyboardEvent<HTMLElement>): void {
  const keys = ['ArrowDown', 'ArrowUp', 'Home', 'End'];
  if (!keys.includes(event.key) || event.altKey || event.ctrlKey || event.metaKey) return;
  const target = event.target as HTMLElement;
  if (!target.matches('[data-row-focus]')) return;
  const all = Array.from(event.currentTarget.querySelectorAll<HTMLElement>('[data-row-focus]'));
  const index = all.indexOf(target);
  const next =
    event.key === 'Home'
      ? 0
      : event.key === 'End'
        ? all.length - 1
        : Math.min(all.length - 1, Math.max(0, index + (event.key === 'ArrowDown' ? 1 : -1)));
  if (next !== index && all[next]) {
    event.preventDefault();
    all[next].focus();
    all[next].scrollIntoView({ block: 'nearest' });
  }
}

/**
 * On a tbody: a click anywhere on a row, outside its own controls and not while selecting text,
 * does what the row's main button (data-row-focus) does. The keyboard uses that button itself.
 */
export function clickRow(event: MouseEvent<HTMLElement>): void {
  const target = event.target as HTMLElement;
  if (target.closest('button, a, input, select, textarea, label, summary')) return;
  if (window.getSelection()?.toString()) return;
  target.closest('tr')?.querySelector<HTMLElement>('[data-row-focus]')?.click();
}

/** A grey placeholder bar while content loads. */
export function Skeleton({ className }: { className?: string }) {
  return <span aria-hidden="true" className={cx('skeleton block h-3 rounded-sm', className)} />;
}

const WIDTHS = ['w-24', 'w-40', 'w-16', 'w-28', 'w-12', 'w-32', 'w-20'];

/** A table in the shape of the one that is loading: the real headers and a few placeholder rows. */
export function TableSkeleton({ columns, rows = 8, label }: { columns: string[]; rows?: number; label: string }) {
  return (
    <div role="status" aria-busy="true">
      <span className="sr-only">{label}</span>
      <table className={tableClass.table} aria-hidden="true">
        <thead className={tableClass.thead}>
          <tr>
            {columns.map((column, index) => (
              <th key={index} className={tableClass.th}>
                {column}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {Array.from({ length: rows }, (_, row) => (
            <tr key={row}>
              {columns.map((_, column) => (
                <td key={column} className={cx(tableClass.td, 'py-2.5')}>
                  <Skeleton className={cx(WIDTHS[(row + column * 3) % WIDTHS.length], 'max-w-full')} />
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

/** Lines of placeholder text for a list or a panel that is loading. */
export function ListSkeleton({ rows = 4, label, className }: { rows?: number; label: string; className?: string }) {
  return (
    <div role="status" aria-busy="true" className={cx('space-y-3', className)}>
      <span className="sr-only">{label}</span>
      {Array.from({ length: rows }, (_, row) => (
        <div key={row} className="space-y-1.5" aria-hidden="true">
          <Skeleton className={row % 2 ? 'w-2/3' : 'w-1/2'} />
          <Skeleton className={cx('h-2.5', row % 2 ? 'w-1/3' : 'w-2/5')} />
        </div>
      ))}
    </div>
  );
}

/** Loading failed: what went wrong and a button to try again. */
export function ErrorState({
  title,
  message,
  onRetry,
  compact,
}: {
  title: string;
  message: string;
  onRetry?: () => void;
  compact?: boolean;
}) {
  return (
    <EmptyState
      icon={TriangleAlert}
      title={title}
      compact={compact}
      action={
        onRetry && (
          <button type="button" onClick={onRetry} className={buttonClass.secondary}>
            <RotateCw className="size-3.5" aria-hidden="true" />
            Opnieuw proberen
          </button>
        )
      }
    >
      <span role="alert">{message}</span>
    </EmptyState>
  );
}

type Tone = 'good' | 'bad' | 'warn' | 'neutral';

/** Words in result tables that are a status: shown as a label with an icon instead of plain text. */
const STATUS_WORDS: Record<string, Tone> = {
  gelukt: 'good',
  geslaagd: 'good',
  gereed: 'good',
  uitgevoerd: 'good',
  success: 'good',
  succeeded: 'good',
  ok: 'good',
  mislukt: 'bad',
  fout: 'bad',
  failed: 'bad',
  error: 'bad',
  waarschuwing: 'warn',
  warning: 'warn',
  overgeslagen: 'neutral',
  skipped: 'neutral',
  'niet uitgevoerd': 'neutral',
  gestopt: 'neutral',
};

const STATUS_COLUMN = /status|resultaat|result|uitkomst|state/i;

const TONES: Record<Tone, { icon: LucideIcon; className: string }> = {
  good: { icon: CircleCheck, className: toneClass.good },
  bad: { icon: CircleX, className: toneClass.bad },
  warn: { icon: TriangleAlert, className: toneClass.warn },
  neutral: { icon: CircleMinus, className: toneClass.neutral },
};

/** The tone of a cell when its column is a status column and its text a known status word. */
export function statusTone(column: string, text: string): Tone | null {
  if (!STATUS_COLUMN.test(column)) return null;
  return STATUS_WORDS[text.trim().toLowerCase()] ?? null;
}

export function StatusPill({ tone, children }: { tone: Tone; children: ReactNode }) {
  const { icon: Icon, className } = TONES[tone];
  return (
    <span className={cx(badgeClass, className)}>
      <Icon className="size-3" aria-hidden="true" />
      {children}
    </span>
  );
}
