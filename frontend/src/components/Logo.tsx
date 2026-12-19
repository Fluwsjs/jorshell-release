import { cx } from '../lib/util';

/** The JorShell mark, the same image in both themes; square, so a size-* class keeps its proportions. */
export function Logo({ className }: { className?: string }) {
  return <img src="/jorshell-icon.png" alt="" draggable={false} className={cx('shrink-0 object-contain', className)} />;
}

export function Wordmark() {
  return <span className="text-[17px] font-bold tracking-tight text-fg">JorShell</span>;
}
