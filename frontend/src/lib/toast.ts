/**
 * Short notices in the corner of the window (components/Toaster.tsx): what just happened, also when
 * the screen that did it is already gone. A tiny store outside React, so any code can raise one.
 */
export type ToastTone = 'success' | 'error' | 'info';

export interface Toast {
  id: number;
  message: string;
  tone: ToastTone;
  action?: { label: string; onClick: () => void };
}

/** More at once is noise: the oldest goes. */
export const MAX_TOASTS = 3;

let toasts: readonly Toast[] = [];
let nextId = 1;
const listeners = new Set<() => void>();

const emit = () => listeners.forEach((listener) => listener());

export function toast(message: string, tone: ToastTone = 'success', action?: Toast['action']): number {
  const item: Toast = { id: nextId++, message, tone, action };
  toasts = [...toasts, item].slice(-MAX_TOASTS);
  emit();
  return item.id;
}

export function dismissToast(id: number): void {
  if (!toasts.some((item) => item.id === id)) return;
  toasts = toasts.filter((item) => item.id !== id);
  emit();
}

/** For useSyncExternalStore: the same array until something changes. */
export function getToasts(): readonly Toast[] {
  return toasts;
}

export function subscribeToasts(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

/**
 * Copies text to the clipboard and says so. The clipboard can refuse (no focus, a policy); then the
 * notice says how to copy by hand instead of nothing happening.
 */
export async function copyText(text: string, message = 'Gekopieerd naar het klembord'): Promise<boolean> {
  try {
    await navigator.clipboard.writeText(text);
    toast(message);
    return true;
  } catch {
    toast('Kopiëren lukte niet. Selecteer de tekst en kopieer met Ctrl+C.', 'error');
    return false;
  }
}
