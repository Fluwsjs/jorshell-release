import { LoaderCircle, LogIn } from 'lucide-react';
import type { Tenant } from '../types';
import { connectionState } from '../lib/connection';
import type { SignInControl } from '../lib/useSignIn';
import { Banner, PageContainer, buttonClass } from './ui';

/**
 * On the Start screen, when you are signed in to the tenant but Exchange is not connected. Not being
 * signed in at all shows in the sidebar, with the button to do so.
 */
export function SignInBanner({ tenant, signIn }: { tenant: Tenant; signIn: SignInControl }) {
  if (connectionState(tenant, signIn) !== 'partial' || !tenant.session?.services.includes('graph')) return null;

  const busy = signIn.signingInId === tenant.id;
  return (
    <PageContainer className="pt-4">
      <Banner
        action={
          <button
            type="button"
            onClick={() => signIn.signIn(tenant.id)}
            disabled={signIn.signingInId !== null}
            className={buttonClass.secondary}
          >
            {busy ? (
              <LoaderCircle className="size-3.5 motion-safe:animate-spin" aria-hidden="true" />
            ) : (
              <LogIn className="size-3.5" aria-hidden="true" />
            )}
            {busy ? 'Bezig met aanmelden…' : 'Exchange verbinden'}
          </button>
        }
        className="py-2"
      >
        Exchange Online is niet verbonden voor {tenant.displayName}. Acties voor mailboxen werken niet.
      </Banner>
    </PageContainer>
  );
}
