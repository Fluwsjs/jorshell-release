import { useCallback, useEffect, useRef, useState } from 'react';
import { api } from '../api';
import type { SignInService, Tenant } from '../types';

export type { SignInService };

export interface SignInControl {
  /** Tenant whose sign-in this page started and is waiting for. */
  signingInId: string | null;
  error: { id: string; message: string } | null;
  /** With changeFor (an action id): signs in again with the write permissions of that action. */
  signIn: (id: string, services?: SignInService[], changeFor?: string) => void;
  /** Signs out, or cancels a sign-in that is still waiting in the browser. */
  signOut: (id: string) => void;
}

export function isSigningIn(tenant: Tenant, control: SignInControl): boolean {
  return control.signingInId === tenant.id || tenant.session?.state === 'signing-in';
}

export function isSignedIn(tenant: Tenant, control: SignInControl): boolean {
  return !isSigningIn(tenant, control) && tenant.session?.state === 'signed-in';
}

/**
 * Sign-in with your own admin account. The server opens the system browser and the request
 * waits until the sign-in is done, so only one runs at a time: each one opens a browser window.
 */
export function useSignIn(tenants: Tenant[], refresh: () => Promise<void>): SignInControl {
  const [signingInId, setSigningInId] = useState<string | null>(null);
  const [error, setError] = useState<SignInControl['error']>(null);
  const current = useRef<string | null>(null);
  const cancelled = useRef<string | null>(null);

  const reload = useCallback(() => {
    refresh().catch(() => undefined);
  }, [refresh]);

  const signIn = useCallback(
    (id: string, services: SignInService[] = ['graph', 'exchange'], changeFor?: string) => {
      if (current.current !== null) return;
      current.current = id;
      cancelled.current = null;
      setSigningInId(id);
      setError(null);
      api
        .signIn(id, changeFor ? { services, access: 'change', action: changeFor } : { services, access: 'read' })
        .catch((err: unknown) => {
          if (cancelled.current !== id) {
            setError({ id, message: err instanceof Error ? err.message : 'Aanmelden is mislukt.' });
          }
        })
        .finally(() => {
          current.current = null;
          setSigningInId(null);
          reload();
        });
    },
    [reload],
  );

  const signOut = useCallback(
    (id: string) => {
      if (current.current === id) cancelled.current = id;
      setError(null);
      api
        .signOut(id)
        .then(reload)
        .catch((err: unknown) => {
          setError({ id, message: err instanceof Error ? err.message : 'Afmelden is mislukt.' });
        });
    },
    [reload],
  );

  // A sign-in this page did not start (for example before a reload): follow it until it ends.
  const followOther = signingInId === null && tenants.some((t) => t.session?.state === 'signing-in');
  useEffect(() => {
    if (!followOther) return;
    const timer = window.setInterval(reload, 2000);
    return () => window.clearInterval(timer);
  }, [followOther, reload]);

  return { signingInId, error, signIn, signOut };
}
