import { cx } from '../lib/util';

/** The JorShell mark: >_ on the brand color block, the same in both themes. */
export function Logo({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 32 32" className={cx('shrink-0', className)} aria-hidden="true">
      <rect width="32" height="32" rx="8" fill="var(--color-brand)" />
      <path
        d="M9 10.5 14.5 16 9 21.5"
        fill="none"
        stroke="var(--color-on-brand)"
        strokeWidth="2.6"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
      <path d="M17 21.5h6.5" stroke="var(--color-on-brand)" strokeWidth="2.6" strokeLinecap="round" />
    </svg>
  );
}

export function Wordmark() {
  return <span className="text-[17px] font-bold tracking-tight text-fg">JorShell</span>;
}
