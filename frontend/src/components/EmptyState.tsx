import type { ReactNode } from 'react';
import type { LucideIcon } from 'lucide-react';
import { cx } from '../lib/util';

interface Props {
  icon: LucideIcon;
  title: string;
  children?: ReactNode;
  /** A button or link that solves the emptiness, e.g. "Nieuw assessment". */
  action?: ReactNode;
  /** Inside a card or a narrow panel: one quiet line instead of a centered block. */
  compact?: boolean;
  className?: string;
}

/** Where there is nothing to show yet: what is missing and what to do. */
export function EmptyState({ icon: Icon, title, children, action, compact = false, className }: Props) {
  if (compact) {
    return (
      <div className={cx('flex flex-wrap items-center gap-x-4 gap-y-2 py-1', className)}>
        <div className="min-w-0 flex-1 basis-48">
          <p className="text-dense text-fg-3">{title}</p>
          {children && <div className="mt-0.5 max-w-[70ch] text-xs text-muted">{children}</div>}
        </div>
        {action}
      </div>
    );
  }
  return (
    <div className={cx('flex flex-col items-center px-6 py-20 text-center', className)}>
      <Icon className="size-6 text-subtle" strokeWidth={1.5} aria-hidden="true" />
      <p className="mt-4 text-body font-semibold text-fg">{title}</p>
      {children && <div className="mt-1 max-w-md text-dense text-pretty text-muted">{children}</div>}
      {action && <div className="mt-5">{action}</div>}
    </div>
  );
}
