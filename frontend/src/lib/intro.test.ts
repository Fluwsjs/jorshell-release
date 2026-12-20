import { describe, expect, it } from 'vitest';
import { INTRO_PLAYED_KEY, shouldPlayIntro } from './intro';

const storage = (values: Record<string, string>) => ({ getItem: (key: string) => values[key] ?? null });

describe('shouldPlayIntro', () => {
  it('plays once per window and never with less motion', () => {
    expect(shouldPlayIntro(storage({}), false)).toBe(true);
    expect(shouldPlayIntro(storage({ [INTRO_PLAYED_KEY]: '1' }), false)).toBe(false);
    expect(shouldPlayIntro(storage({}), true)).toBe(false);
  });

  it('does not play when the storage is blocked', () => {
    const blocked = {
      getItem: () => {
        throw new Error('blocked');
      },
    };
    expect(shouldPlayIntro(blocked, false)).toBe(false);
  });
});

