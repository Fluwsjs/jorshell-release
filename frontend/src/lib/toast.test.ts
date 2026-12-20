import { afterEach, describe, expect, it, vi } from 'vitest';
import { MAX_TOASTS, copyText, dismissToast, getToasts, subscribeToasts, toast } from './toast';

afterEach(() => {
  getToasts().forEach((item) => dismissToast(item.id));
  vi.unstubAllGlobals();
});

describe('toast', () => {
  it('adds a notice, tells subscribers and removes it again', () => {
    const listener = vi.fn<() => void>();
    const stop = subscribeToasts(listener);
    const id = toast('Tenant toegevoegd');
    expect(getToasts()).toEqual([{ id, message: 'Tenant toegevoegd', tone: 'success', action: undefined }]);
    dismissToast(id);
    expect(getToasts()).toEqual([]);
    expect(listener).toHaveBeenCalledTimes(2);
    stop();
  });

  it(`keeps the newest ${MAX_TOASTS}`, () => {
    for (let i = 1; i <= MAX_TOASTS + 2; i++) toast(`melding ${i}`);
    expect(getToasts().map((item) => item.message)).toEqual(['melding 3', 'melding 4', 'melding 5']);
  });

  it('copyText says so when the clipboard works, and how to copy by hand when it refuses', async () => {
    vi.stubGlobal('navigator', { clipboard: { writeText: vi.fn<(text: string) => Promise<void>>().mockResolvedValue(undefined) } });
    expect(await copyText('abc')).toBe(true);
    expect(getToasts().at(-1)).toMatchObject({ tone: 'success', message: 'Gekopieerd naar het klembord' });

    vi.stubGlobal('navigator', {
      clipboard: { writeText: vi.fn<(text: string) => Promise<void>>().mockRejectedValue(new Error('denied')) },
    });
    expect(await copyText('abc')).toBe(false);
    expect(getToasts().at(-1)).toMatchObject({ tone: 'error' });
  });
});
