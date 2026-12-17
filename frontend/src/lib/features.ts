import { createContext, useContext } from 'react';

/** Feature flags from /api/session (docs/adr/0003-feature-flags.md); they change only with a restart. */
export const FeaturesContext = createContext<Record<string, boolean>>({});

/** Whether a feature flag is on; an unknown flag is off. */
export function useFeature(name: string): boolean {
  return useContext(FeaturesContext)[name] === true;
}
