import { LoaderCircle, LogIn } from 'lucide-react';
import type { Tenant } from '../types';
import { connectionState } from '../lib/connection';
import type { SignInControl } from '../lib/useSignIn';
import { Banner, PageContainer, buttonClass } from './ui';

/**
 * Above the pages where you run actions, while the active tenant is not (fully) signed in with
 * your own admin account. Goes away as soon as the sign-in is done: it reads the live tenant state.
 */
export function SignInBanner({ tenant, signIn }: { tenant: Tenant; signIn: SignInControl }) {
  const state = connectionState(tenant, signIn);
  const exchangeOnly = state === 'partial' && tenant.session?.services.includes('graph') === true;
  if (state === 'app' || state === 'connected' || (state === 'partial' && !exchangeOnly)) return null;

  const busy = state === 'signing-in';
  const button = (
    <button
      type="button"
      onClick={() => signIn.signIn(tenant.id)}
      disabled={busy || signIn.signingInId !== null}
      className={buttonClass.primary}
    >
      {busy ? (
        <LoaderCircle className="size-3.5 motion-safe:animate-spin" aria-hidden="true" />
      ) : (
        <LogIn className="size-3.5" aria-hidden="true" />
      )}
      {busy ? 'Bezig met aanmelden…' : exchangeOnly ? 'Exchange verbinden' : 'Aanmelden bij tenant'}
    </button>
  );

  if (exchangeOnly) {
    return (
      <PageContainer className="pt-4">
        <Banner action={button}>Exchange Online is niet verbonden voor {tenant.displayName}. Acties voor mailboxen werken niet.</Banner>
      </PageContainer>
    );
  }
  return (
    <PageContainer className="pt-4">
      <Banner action={button}>
        Je bent nog niet aangemeld bij de tenant <strong className="font-semibold text-fg">{tenant.displayName}</strong> (
        {tenant.primaryDomain}). Meld je aan met een beheerdersaccount van deze tenant om acties uit te voeren. Het laatste assessment kun
        je wel bekijken.
      </Banner>
    </PageContainer>
  );
}
