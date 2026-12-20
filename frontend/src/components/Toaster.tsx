import { useEffect, useState, useSyncExternalStore } from 'react';
import { CircleCheck, CircleX, Info, X } from 'lucide-react';
import { dismissToast, getToasts, subscribeToasts, type Toast } from '../lib/toast';
import { cx } from '../lib/util';

const TONE = {
  success: { icon: CircleCheck, className: 'text-risk-read' },
  error: { icon: CircleX, className: 'text-risk-destructive' },
  info: { icon: Info, className: 'text-info' },
};

/** Errors stay longer: they usually ask for something. */
const DURATION = { success: 5000, info: 5000, error: 9000 };

/**
 * The notices of lib/toast.ts, bottom right. The list is a live region that is always there, so a
 * screen reader reads each new notice; an error is an alert. A notice waits while the pointer or the
 * focus is on it, and Escape closes it.
 */
export function Toaster() {
  const toasts = useSyncExternalStore(subscribeToasts, getToasts);
  return (
    <div
      role="status"
      aria-live="polite"
      aria-label="Meldingen"
      className="pointer-events-none fixed right-4 bottom-4 z-[60] flex w-[22rem] max-w-[calc(100vw-2rem)] flex-col gap-2"
    >
      {toasts.map((item) => (
        <ToastItem key={item.id} toast={item} />
      ))}
    </div>
  );
}

function ToastItem({ toast }: { toast: Toast }) {
  const [held, setHeld] = useState(false);
  useEffect(() => {
    if (held) return;
    const timer = window.setTimeout(() => dismissToast(toast.id), DURATION[toast.tone]);
    return () => window.clearTimeout(timer);
  }, [held, toast.id, toast.tone]);
  const tone = TONE[toast.tone];
  return (
    // oxlint-disable-next-line jsx-a11y/no-static-element-interactions -- hover en focus pauzeren alleen de timer; de knoppen erin zijn de bediening
    <div
      // An error interrupts (alert); other notices are read by the live region around them.
      role={toast.tone === 'error' ? 'alert' : undefined}
      onMouseEnter={() => setHeld(true)}
      onMouseLeave={() => setHeld(false)}
      onFocus={() => setHeld(true)}
      onBlur={() => setHeld(false)}
      onKeyDown={(event) => event.key === 'Escape' && dismissToast(toast.id)}
      className="pop-in pointer-events-auto flex items-start gap-2.5 rounded-xl border border-line-strong/70 bg-raised py-2.5 pr-2 pl-3 text-body text-fg shadow-(--shadow-pop)"
    >
      <tone.icon className={cx('mt-0.5 size-4 shrink-0', tone.className)} aria-hidden="true" />
      <p className="min-w-0 flex-1 leading-snug">{toast.message}</p>
      {toast.action && (
        <button
          type="button"
          onClick={() => {
            toast.action?.onClick();
            dismissToast(toast.id);
          }}
          className="shrink-0 rounded-md px-1.5 py-0.5 text-xs font-medium text-accent transition hover:bg-raised-2"
        >
          {toast.action.label}
        </button>
      )}
      <button
        type="button"
        onClick={() => dismissToast(toast.id)}
        aria-label="Melding sluiten"
        className="grid size-6 shrink-0 place-items-center rounded-md text-muted transition hover:bg-raised-2 hover:text-fg"
      >
        <X className="size-3.5" aria-hidden="true" />
      </button>
    </div>
  );
}
