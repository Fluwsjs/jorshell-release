import { useCallback, useEffect, useState } from 'react';

export type ThemeChoice = 'system' | 'light' | 'dark';

const STORAGE_KEY = 'jorshell.theme';
const media = () => window.matchMedia('(prefers-color-scheme: light)');

function readChoice(): ThemeChoice {
  try {
    const value = JSON.parse(window.localStorage.getItem(STORAGE_KEY) ?? '"system"');
    return value === 'light' || value === 'dark' ? value : 'system';
  } catch {
    return 'system';
  }
}

/** Sets data-theme on <html>: the CSS variables in index.css follow it. */
export function applyTheme(choice: ThemeChoice = readChoice()): void {
  const resolved = choice === 'system' ? (media().matches ? 'light' : 'dark') : choice;
  const root = document.documentElement;
  if (root.dataset.theme === resolved) return;
  // Without this every element with a color transition fades to the new theme separately, which flashes.
  root.classList.add('theme-switching');
  root.dataset.theme = resolved;
  void root.offsetHeight;
  window.requestAnimationFrame(() => root.classList.remove('theme-switching'));
}

const NEXT: Record<ThemeChoice, ThemeChoice> = { system: 'light', light: 'dark', dark: 'system' };

export const THEME_LABEL: Record<ThemeChoice, string> = {
  system: 'Thema: volgt Windows',
  light: 'Thema: licht',
  dark: 'Thema: donker',
};

/** The chosen theme (light, dark or following Windows), a function that cycles through them, and a setter. */
export function useTheme(): [ThemeChoice, () => void, (choice: ThemeChoice) => void] {
  const [choice, setChoice] = useState<ThemeChoice>(readChoice);

  useEffect(() => {
    applyTheme(choice);
    window.localStorage.setItem(STORAGE_KEY, JSON.stringify(choice));
    if (choice !== 'system') {
      return undefined;
    }
    const query = media();
    const onChange = () => applyTheme('system');
    query.addEventListener('change', onChange);
    return () => query.removeEventListener('change', onChange);
  }, [choice]);

  const cycle = useCallback(() => setChoice((current) => NEXT[current]), []);
  return [choice, cycle, setChoice];
}
