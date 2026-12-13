import type { CheckStatus, ServiceKey, Tenant } from '../types';
import { isSignedIn, isSigningIn, type SignInControl } from './useSignIn';

export const STATUS_LABEL: Record<CheckStatus, string> = {
  untested: 'Nog niet getest',
  skipped: 'Overgeslagen',
  ok: 'In orde',
  warning: 'Waarschuwing',
  error: 'Fout',
};

export const SERVICE_LABEL: Record<ServiceKey, string> = {
  graph: 'Graph',
  exchange: 'Exchange',
  teams: 'Teams',
  ad: 'AD',
};

/**
 * Services shown for a tenant: Teams only with app registrations (Teams PowerShell with your own
 * account is not available), AD only for hybrid tenants.
 */
export function servicesFor(tenant: Tenant): ServiceKey[] {
  const services: ServiceKey[] = ['graph', 'exchange'];
  if (tenant.authMode !== 'delegated') services.push('teams');
  if (tenant.isHybrid) services.push('ad');
  return services;
}

/**
 * A service as shown: with your own account Graph and Exchange only work once you are signed in
 * to them, so until then they read "Niet aangemeld" instead of the result of the last test.
 */
export function serviceStatus(tenant: Tenant, service: ServiceKey): { status: CheckStatus; label: string } {
  const check = tenant.connection.services[service];
  const signedIn = tenant.session?.state === 'signed-in' && tenant.session.services.some((s) => s === service);
  if (tenant.authMode === 'delegated' && (service === 'graph' || service === 'exchange') && !signedIn) {
    return { status: 'untested', label: 'Niet aangemeld' };
  }
  return { status: check.status, label: STATUS_LABEL[check.status] };
}

export function formatDateTime(iso: string | null | undefined): string {
  if (!iso) {
    return '';
  }
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) {
    return '';
  }
  return date.toLocaleString('nl-NL', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
}

export function formatDate(iso: string | null | undefined): string {
  if (!iso) {
    return '';
  }
  const date = new Date(iso);
  return Number.isNaN(date.getTime()) ? '' : date.toLocaleDateString('nl-NL', { day: 'numeric', month: 'short', year: 'numeric' });
}

/** How far a tenant is connected: the top bar pill, the tenant list and the sign-in banner. */
export type ConnectionState = 'app' | 'signing-in' | 'connected' | 'partial' | 'signed-out';

export function connectionState(tenant: Tenant, signIn: SignInControl): ConnectionState {
  if (tenant.authMode !== 'delegated') return 'app';
  if (isSigningIn(tenant, signIn)) return 'signing-in';
  if (!isSignedIn(tenant, signIn) || !tenant.session) return 'signed-out';
  const services = tenant.session.services;
  return services.includes('graph') && services.includes('exchange') ? 'connected' : 'partial';
}

/**
 * A connection as a status dot (shape and color, see StatusDot), the same in the top bar pill and the
 * tenant switcher: connected ok, partly connected a warning, not signed in an open ring, a failed
 * sign-in an error, busy while signing in; with app registrations the result of the last test.
 * An expired sign-in is removed by the server, so it shows as not signed in.
 */
export function connectionDot(tenant: Tenant, signIn: SignInControl): { status: CheckStatus; busy: boolean } {
  const state = connectionState(tenant, signIn);
  if (state === 'signing-in') return { status: 'untested', busy: true };
  if (state === 'app') return { status: tenant.connection.overall, busy: false };
  if (state === 'signed-out') return { status: signIn.error?.id === tenant.id ? 'error' : 'untested', busy: false };
  return { status: state === 'connected' ? 'ok' : 'warning', busy: false };
}

export const CONNECTION_LABEL: Record<ConnectionState, string> = {
  app: 'App-registratie',
  'signing-in': 'Bezig met aanmelden',
  connected: 'Verbonden',
  partial: 'Gedeeltelijk verbonden',
  'signed-out': 'Niet aangemeld',
};
