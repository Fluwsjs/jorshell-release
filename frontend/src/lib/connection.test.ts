import { describe, expect, it } from 'vitest';
import { connectionDot, connectionState, serviceStatus, servicesFor } from './connection';
import type { SignInControl } from './useSignIn';
import type { ServiceCheck, Tenant, TenantSession } from '../types';

const check = (status: ServiceCheck['status']): ServiceCheck => ({ status, message: '', testedAt: null });

function tenant(change: Partial<Tenant> = {}): Tenant {
  return {
    id: 'contoso-test',
    displayName: 'Contoso (test)',
    tenantId: '11111111-2222-3333-4444-555555555555',
    primaryDomain: 'contoso.example',
    initialDomain: null,
    accentColor: '#3B82F6',
    authMode: 'delegated',
    signInAccount: null,
    isHybrid: false,
    apps: { reader: null, operator: null },
    adServer: null,
    adCredentialSecretName: null,
    exchangeHybrid: false,
    exchangeServer: null,
    notes: null,
    connection: {
      tenant: 'contoso-test',
      testedAt: null,
      overall: 'ok',
      authMode: null,
      account: null,
      services: { graph: check('ok'), exchange: check('ok'), teams: check('untested'), ad: check('untested') },
    },
    session: null,
    ...change,
  };
}

function session(services: TenantSession['services'], state: TenantSession['state'] = 'signed-in'): TenantSession {
  return {
    tenant: 'contoso-test',
    state,
    account: 'anna@contoso.example',
    access: 'read',
    services,
    signedInAt: null,
    startedAt: null,
    expiresOn: null,
  };
}

const idle: SignInControl = { signingInId: null, error: null, signIn: () => {}, signOut: () => {} };

describe('servicesFor', () => {
  it('shows Teams only with app registrations and AD only for hybrid tenants', () => {
    expect(servicesFor(tenant())).toEqual(['graph', 'exchange']);
    expect(servicesFor(tenant({ authMode: 'app', isHybrid: true }))).toEqual(['graph', 'exchange', 'teams', 'ad']);
  });
});

describe('serviceStatus', () => {
  it('reads "Niet aangemeld" for Graph until you are signed in with your own account', () => {
    expect(serviceStatus(tenant(), 'graph')).toEqual({ status: 'untested', label: 'Niet aangemeld' });
    expect(serviceStatus(tenant({ session: session(['graph']) }), 'graph')).toEqual({ status: 'ok', label: 'In orde' });
    expect(serviceStatus(tenant({ authMode: 'app' }), 'graph')).toEqual({ status: 'ok', label: 'In orde' });
  });
});

describe('connectionState and connectionDot', () => {
  it('follows the sign-in from signed out to connected', () => {
    expect(connectionState(tenant({ authMode: 'app' }), idle)).toBe('app');
    expect(connectionState(tenant(), idle)).toBe('signed-out');
    expect(connectionState(tenant(), { ...idle, signingInId: 'contoso-test' })).toBe('signing-in');
    expect(connectionState(tenant({ session: session(['graph'], 'signing-in') }), idle)).toBe('signing-in');
    expect(connectionState(tenant({ session: session(['graph']) }), idle)).toBe('partial');
    expect(connectionState(tenant({ session: session(['graph', 'exchange']) }), idle)).toBe('connected');
  });

  it('shows a failed sign-in as an error and busy while signing in', () => {
    expect(connectionDot(tenant(), { ...idle, error: { id: 'contoso-test', message: 'Geannuleerd' } })).toEqual({
      status: 'error',
      busy: false,
    });
    expect(connectionDot(tenant(), { ...idle, signingInId: 'contoso-test' })).toEqual({ status: 'untested', busy: true });
    expect(connectionDot(tenant({ session: session(['graph']) }), idle)).toEqual({ status: 'warning', busy: false });
  });
});
