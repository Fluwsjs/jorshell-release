import type { ReactNode } from 'react';
import type { LucideIcon } from 'lucide-react';
import { cx } from '../lib/util';

interface Props {
  icon: LucideIcon;
  title: string;
  children?: ReactNode;
  /** A button or link that solves the emptiness, e.g. "Nieuw assessment". */
  action?: ReactNode;
  /** Compact: inside a card or a narrow panel. */
  compact?: boolean;
  className?: string;
}

/** Where there is nothing to show yet: what is missing and what to do, centered. */
export function EmptyState({ icon: Icon, title, children, action, compact = false, className }: Props) {
  return (
    <div className={cx('flex flex-col items-center text-center', compact ? 'px-4 py-6' : 'px-6 py-16', className)}>
      <span
        className={cx('pop grid place-items-center rounded-xl border border-line bg-raised text-muted', compact ? 'size-9' : 'size-11')}
      >
        <Icon className={compact ? 'size-4' : 'size-5'} aria-hidden="true" />
      </span>
      <p className={cx('mt-3 font-semibold text-fg-2', compact ? 'text-body' : 'text-sm')}>{title}</p>
      {children && <div className="mt-1 max-w-md text-xs leading-relaxed text-muted">{children}</div>}
      {action && <div className="mt-4">{action}</div>}
    </div>
  );
}
