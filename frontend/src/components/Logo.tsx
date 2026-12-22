import type { ComponentProps } from 'react';
import { cx } from '../lib/util';

/** The JorShell mark, the same image in both themes; square, so a size-* class keeps its proportions. */
export function Logo({ className, ...rest }: Omit<ComponentProps<'img'>, 'src' | 'alt'>) {
  return <img {...rest} src="/jorshell-icon.png" alt="" draggable={false} className={cx('shrink-0 object-contain', className)} />;
}

export function Wordmark() {
  return <span className="text-body font-semibold tracking-[-0.01em] text-fg">JorShell</span>;
}
