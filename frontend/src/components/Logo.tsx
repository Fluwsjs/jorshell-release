import { cx } from '../lib/util';

/** Placeholder mark in the JorShell colors; replace with the official logo file when available. */
export function Logo({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 32 32" className={cx('shrink-0', className)} aria-hidden="true">
      <rect width="32" height="32" rx="7" fill="#0E1E38" />
      <rect x="0.75" y="0.75" width="30.5" height="30.5" rx="6.25" fill="none" stroke="#F0A830" strokeOpacity="0.35" strokeWidth="1.5" />
      <path d="M9 10.5 14.5 16 9 21.5" fill="none" stroke="#F0A830" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round" />
      <path d="M17 21.5h6.5" stroke="#F0A830" strokeWidth="2.6" strokeLinecap="round" />
    </svg>
  );
}

export function Wordmark() {
  return (
    <span className="text-[15px] font-semibold tracking-tight text-fg">
      Jor<span className="font-normal text-fg-3">Shell</span>
    </span>
  );
}
