import { useEffect, useState } from 'react';

/** useState that survives a reload. Only for UI preferences: never store tenant data or secrets. */
export function useLocalStorage<T>(key: string, initial: T, isValid?: (value: unknown) => value is T) {
  const [value, setValue] = useState<T>(() => {
    try {
      const raw = window.localStorage.getItem(key);
      if (raw === null) {
        return initial;
      }
      const parsed: unknown = JSON.parse(raw);
      if (isValid && !isValid(parsed)) {
        return initial;
      }
      return parsed as T;
    } catch {
      return initial;
    }
  });

  useEffect(() => {
    try {
      window.localStorage.setItem(key, JSON.stringify(value));
    } catch {
      // Storage unavailable (private mode or quota): preferences just won't persist.
    }
  }, [key, value]);

  return [value, setValue] as const;
}
