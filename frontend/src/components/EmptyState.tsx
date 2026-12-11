import type { ReactNode } from 'react';
import type { LucideIcon } from 'lucide-react';
import { cx } from '../lib/util';

interface Props {
  /** Kept for callers; the empty state shows text only, with the icon small beside the title. */
  icon: LucideIcon;
  title: string;
  children?: ReactNode;
  className?: string;
}

/** A quiet message where there is nothing to show yet: what is missing and what to do. */
export function EmptyState({ icon: Icon, title, children, className }: Props) {
  return (
    <div className={cx('px-6 py-8', className)}>
      <p className="flex items-center gap-2 text-[13px] font-medium text-fg-2">
        <Icon className="size-4 shrink-0 text-subtle" aria-hidden="true" />
        {title}
      </p>
      {children && <div className="mt-1 max-w-md pl-6 text-xs leading-relaxed text-muted">{children}</div>}
    </div>
  );
}
