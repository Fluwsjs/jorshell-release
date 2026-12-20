/** The opening of JorShell (components/Intro.tsx): plays once per window, never for less motion. */
export const INTRO_PLAYED_KEY = 'jorshell.intro.played';

/** Whether the opening plays: not after a reload of the same window, and not when the system asks for less motion. */
export function shouldPlayIntro(storage: Pick<Storage, 'getItem'> = sessionStorage, reducedMotion = prefersReducedMotion()): boolean {
  try {
    return !reducedMotion && storage.getItem(INTRO_PLAYED_KEY) === null;
  } catch {
    // Storage can be blocked; then no opening rather than one on every reload.
    return false;
  }
}

function prefersReducedMotion(): boolean {
  return typeof window.matchMedia === 'function' && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
}

