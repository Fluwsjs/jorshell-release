import type { CheckStatus, ServiceKey, Tenant } from '../types';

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
