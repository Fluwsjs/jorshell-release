import type {
  ActionLoadError,
  ActionManifest,
  Assessment,
  AssessmentException,
  AssessmentExceptionInput,
  AssessmentReportFormat,
  AssessmentSummary,
  ExpiringList,
  AuditPage,
  AuditQuery,
  CertificateInfo,
  ConnectionTestResult,
  ConnectionTestRun,
  DirectoryItem,
  DirectoryKind,
  Dossier,
  FieldProblem,
  ExportFormat,
  FoundTenant,
  ParameterValue,
  RunEvent,
  RunRecord,
  RoleTemplate,
  RoleTemplateDefaults,
  RoleTemplateList,
  RunResult,
  RunSecret,
  RunStartOptions,
  SessionInfo,
  SignInService,
  Tenant,
  TenantProfile,
  InstallerInfo,
  PackageList,
  UserOverview,
  UpdateChannel,
  UpdateStatus,
} from './types';

export class ApiError extends Error {
  readonly status: number;
  readonly problems: FieldProblem[];
  /** Machine-readable reason, for example 'change-access', 'preview-required' or 'confirmation'. */
  readonly code: string | null;
  /** With 'change-access': the Graph permissions the sign-in still lacks. */
  readonly scopes: string[];

  constructor(status: number, message: string, problems: FieldProblem[] = [], code: string | null = null, scopes: string[] = []) {
    super(message);
    this.status = status;
    this.problems = problems;
    this.code = code;
    this.scopes = scopes;
  }
}

function isProblem(value: unknown): value is FieldProblem {
  return (
    typeof value === 'object' &&
    value !== null &&
    'field' in value &&
    'message' in value &&
    typeof value.field === 'string' &&
    typeof value.message === 'string'
  );
}

async function errorFromResponse(response: Response): Promise<ApiError> {
  let message = `${response.status} ${response.statusText}`;
  let problems: FieldProblem[] = [];
  let code: string | null = null;
  let scopes: string[] = [];
  try {
    const data: unknown = await response.json();
    if (data && typeof data === 'object') {
      if ('error' in data && typeof data.error === 'string') {
        message = data.error;
      }
      if ('problems' in data && Array.isArray(data.problems)) {
        problems = data.problems.filter(isProblem);
      }
      if ('code' in data && typeof data.code === 'string') {
        code = data.code;
      }
      if ('scopes' in data && Array.isArray(data.scopes)) {
        scopes = data.scopes.filter((s): s is string => typeof s === 'string');
      }
    }
  } catch {
    // Not JSON: keep the status text.
  }
  return new ApiError(response.status, message, problems, code, scopes);
}

async function request<T>(method: string, path: string, body?: unknown): Promise<T> {
  const headers: Record<string, string> = { Accept: 'application/json' };
  if (method !== 'GET') {
    // Required by the server for every state-changing request (CSRF protection).
    headers['X-Requested-With'] = 'JorShell';
  }
  if (body !== undefined) {
    headers['Content-Type'] = 'application/json';
  }

  let response: Response;
  try {
    response = await fetch(path, {
      method,
      credentials: 'same-origin',
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
    });
  } catch {
    throw new ApiError(0, 'De JorShell-server is niet bereikbaar.');
  }

  if (!response.ok) {
    throw await errorFromResponse(response);
  }
  if (response.status === 204) return undefined as T;
  return (await response.json()) as T;
}

/** Downloads an export of a run result through the browser's own save dialog. */
async function download(path: string, fallbackName: string): Promise<void> {
  let response: Response;
  try {
    response = await fetch(path, { credentials: 'same-origin' });
  } catch {
    throw new ApiError(0, 'De JorShell-server is niet bereikbaar.');
  }
  if (!response.ok) {
    throw await errorFromResponse(response);
  }
  const disposition = response.headers.get('Content-Disposition') ?? '';
  const match = /filename="([^"]+)"/.exec(disposition);
  const blob = await response.blob();
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = match ? match[1] : fallbackName;
  document.body.appendChild(link);
  link.click();
  link.remove();
  window.setTimeout(() => URL.revokeObjectURL(url), 10_000);
}

export interface ActionCatalog {
  actions: ActionManifest[];
  errors: ActionLoadError[];
}

/** The pseudo tenant of tool runs on this computer: its runs live under /api/tools/runs. */
export const LOCAL_TENANT = '_local';

const runPath = (tenantId: string, runId?: string) =>
  `${tenantId === LOCAL_TENANT ? '/api/tools' : `/api/tenants/${encodeURIComponent(tenantId)}`}/runs${runId ? `/${encodeURIComponent(runId)}` : ''}`;

export interface TenantList {
  tenants: Tenant[];
  warnings: string[];
}

export const api = {
  session: () => request<SessionInfo>('GET', '/api/session'),
  tenants: () => request<TenantList>('GET', '/api/tenants'),
  /** Everything about one user, with sign-ins and a diagnosis; audited as jorshell.users.view. */
  userOverview: (tenantId: string, user: string, days = 14) =>
    request<UserOverview>('GET', `/api/tenants/${encodeURIComponent(tenantId)}/users/${encodeURIComponent(user)}/overview?days=${days}`),
  /** App secrets, certificates and subscriptions that run out within 30 days; read with the tenant's sign-in. */
  expiring: (tenantId: string) => request<ExpiringList>('GET', `/api/tenants/${encodeURIComponent(tenantId)}/expiring`),
  /** Is a newer signed release available on GitHub (force asks GitHub now). */
  updateStatus: (force = false) => request<UpdateStatus>('GET', `/api/update${force ? '?force=1' : ''}`),
  /** Chooses the release channel; the next update check follows it. */
  setUpdateChannel: (channel: UpdateChannel) =>
    request<{ channel: UpdateChannel; previousChannel: UpdateChannel }>('PUT', '/api/update/channel', { channel }),
  /** Installs the newest release next to the current one; active after a restart. */
  installUpdate: () => request<{ version: string; previousVersion: string }>('POST', '/api/update'),
  /** Stops the server so the launcher starts the installed new version. */
  restart: () => request<{ version: string }>('POST', '/api/restart'),
  /** Version of the running server. */
  health: () => request<{ status: string; version: string; startedAt: string }>('GET', '/api/health'),
  /** The package library, shared by all tenants. */
  packages: () => request<PackageList>('GET', '/api/packages'),
  /** Opens the Windows 'Open' dialog on this computer; path null when nothing was chosen. */
  pickInstaller: () => request<{ path: string | null; info: InstallerInfo | null }>('POST', '/api/packages/pick'),
  inspectInstaller: (path: string) => request<InstallerInfo>('POST', '/api/packages/inspect', { path }),
  /** Removes a package from the library; audited under the given tenant. */
  removePackage: (tenantId: string, id: string) =>
    request<{ removed: string }>('DELETE', `/api/tenants/${encodeURIComponent(tenantId)}/packages/${encodeURIComponent(id)}`),
  createTenant: async (profile: TenantProfile) => (await request<{ tenant: Tenant }>('POST', '/api/tenants', profile)).tenant,
  updateTenant: async (id: string, profile: TenantProfile) =>
    (await request<{ tenant: Tenant }>('PUT', `/api/tenants/${encodeURIComponent(id)}`, profile)).tenant,
  removeTenant: (id: string, confirm: string) =>
    request<{ removed: string }>('DELETE', `/api/tenants/${encodeURIComponent(id)}`, { confirm }),
  /** Role only applies to app-registration tenants; own-account tenants test with the signed-in account. */
  testTenant: (id: string, options: { role?: 'both' | 'reader' | 'operator' } = {}) =>
    request<ConnectionTestRun>('POST', `/api/tenants/${encodeURIComponent(id)}/test`, options),
  /**
   * Waits until the browser sign-in is done, cancelled or timed out (up to 5 minutes).
   * Change access is asked for one action: only its Graph permissions are added.
   */
  signIn: async (id: string, options: { services: SignInService[]; access: 'read' | 'change'; action?: string }) =>
    (await request<{ tenant: Tenant }>('POST', `/api/tenants/${encodeURIComponent(id)}/session`, options)).tenant,
  /** Signs out, or cancels a sign-in that is still waiting in the browser. */
  signOut: async (id: string) => (await request<{ tenant: Tenant }>('DELETE', `/api/tenants/${encodeURIComponent(id)}/session`)).tenant,
  /** Signs in for a tenant that is not in JorShell yet and returns its details. Waits for the browser (up to 5 minutes). */
  discoverTenant: (options: { domain?: string; services: SignInService[] }) =>
    request<{ found: FoundTenant; tenant: Tenant | null }>('POST', '/api/tenant-discovery', options),
  /** Cancels that sign-in, or forgets a found tenant that was not added. */
  cancelDiscovery: () => request<{ cancelled: boolean }>('DELETE', '/api/tenant-discovery'),
  connection: async (id: string) =>
    (await request<{ result: ConnectionTestResult | null }>('GET', `/api/tenants/${encodeURIComponent(id)}/connection`)).result,
  certificates: async () => (await request<{ certificates: CertificateInfo[] }>('GET', '/api/certificates')).certificates,
  actions: () => request<ActionCatalog>('GET', '/api/actions'),
  /** The tools of the Toolbox (feature flag toolbox); run them with tenant LOCAL_TENANT. */
  tools: () => request<{ tools: ActionManifest[]; errors: ActionLoadError[] }>('GET', '/api/tools'),
  /**
   * Registers a run and starts it in the background; follow it with runEventsUrl. Actions that
   * change start as a WhatIf preview ({ preview: true }) and run with { previewRunId, confirmation }.
   */
  startRun: async (tenantId: string, action: string, parameters: Record<string, ParameterValue>, options: RunStartOptions = {}) =>
    (await request<{ run: RunRecord }>('POST', runPath(tenantId), { action, parameters, ...options })).run,
  runs: async (tenantId: string) => (await request<{ runs: RunRecord[] }>('GET', runPath(tenantId))).runs,
  /** Runs that are busy now, over all tenants. */
  runningRuns: async () => (await request<{ runs: RunRecord[] }>('GET', '/api/runs/running')).runs,
  run: (tenantId: string, runId: string) => request<{ run: RunRecord; events: RunEvent[] }>('GET', runPath(tenantId, runId)),
  runResult: (tenantId: string, runId: string) => request<RunResult>('GET', `${runPath(tenantId, runId)}/result`),
  cancelRun: (tenantId: string, runId: string) => request<{ cancelling: boolean }>('POST', `${runPath(tenantId, runId)}/cancel`),
  /** Server-Sent Events: 'log' per log line (id = seq), then 'end'. */
  runEventsUrl: (tenantId: string, runId: string) => `${runPath(tenantId, runId)}/events`,
  exportRun: (tenantId: string, runId: string, format: ExportFormat) =>
    download(`${runPath(tenantId, runId)}/export?format=${format}`, `${tenantId}_${runId}.${format}`),
  /** A file the run published, such as the offboarding report. */
  downloadRunFile: (tenantId: string, runId: string, name: string) =>
    download(`${runPath(tenantId, runId)}/files/${encodeURIComponent(name)}`, name),
  /**
   * Shows an HTML file of a run (a report) in a new window. The window opens before the fetch,
   * while the click still counts, so no popup blocker stops it; the page keeps the CSP of the
   * app (no scripts), and gets no handle back to the app.
   */
  openRunFile: async (tenantId: string, runId: string, name: string) => {
    const win = window.open('about:blank', '_blank');
    if (!win) throw new ApiError(0, 'Het venster werd geblokkeerd. Download het bestand en open het zelf.');
    win.opener = null;
    try {
      const response = await fetch(`${runPath(tenantId, runId)}/files/${encodeURIComponent(name)}`, { credentials: 'same-origin' });
      if (!response.ok) throw await errorFromResponse(response);
      const url = URL.createObjectURL(new Blob([await response.arrayBuffer()], { type: 'text/html' }));
      win.location.replace(url);
      window.setTimeout(() => URL.revokeObjectURL(url), 60_000);
    } catch (e) {
      win.close();
      throw e instanceof ApiError ? e : new ApiError(0, 'De JorShell-server is niet bereikbaar.');
    }
  },
  /** Values the run shows once (a temporary password). The server forgets them after this call. */
  runSecrets: async (tenantId: string, runId: string) =>
    (await request<{ secrets: RunSecret[] }>('POST', `${runPath(tenantId, runId)}/secrets`)).secrets,
  /** Job profiles of the tenant (config/roletemplates.json), for onboarding. */
  /** Saves the defaults and job profiles of a tenant; problems come back as ApiError.problems. */
  saveRoleTemplates: (tenantId: string, body: { defaults: RoleTemplateDefaults; profiles: RoleTemplate[] }) =>
    request<RoleTemplateList>('PUT', `/api/tenants/${encodeURIComponent(tenantId)}/roletemplates`, body),
  roleTemplates: (tenantId: string) => request<RoleTemplateList>('GET', `/api/tenants/${encodeURIComponent(tenantId)}/roletemplates`),
  /** On- and offboarding dossiers of the tenant (local data, nothing changes in the tenant). */
  dossiers: async (tenantId: string) =>
    (await request<{ dossiers: Dossier[] }>('GET', `/api/tenants/${encodeURIComponent(tenantId)}/dossiers`)).dossiers,
  planDossier: async (tenantId: string, kind: Dossier['kind'], values: Record<string, unknown>) =>
    (await request<{ dossier: Dossier }>('POST', `/api/tenants/${encodeURIComponent(tenantId)}/dossiers`, { kind, values })).dossier,
  updateDossier: async (tenantId: string, id: string, change: { taskId: string; done: boolean } | { text: string; due: string }) =>
    (
      await request<{ dossier: Dossier }>(
        'PATCH',
        `/api/tenants/${encodeURIComponent(tenantId)}/dossiers/${encodeURIComponent(id)}`,
        change,
      )
    ).dossier,
  removeDossier: (tenantId: string, id: string) =>
    request<{ removed: string }>('DELETE', `/api/tenants/${encodeURIComponent(tenantId)}/dossiers/${encodeURIComponent(id)}`),
  /** Users or groups of a tenant whose name, e-mail address or UPN starts with q (at least 2 characters). */
  searchDirectory: async (tenantId: string, kind: DirectoryKind, q: string) =>
    (
      await request<{ items: DirectoryItem[] }>(
        'GET',
        `/api/tenants/${encodeURIComponent(tenantId)}/directory?${new URLSearchParams({ kind, q }).toString()}`,
      )
    ).items,
  /** Stored assessments of a tenant, newest first. */
  assessments: async (tenantId: string) =>
    (await request<{ assessments: AssessmentSummary[] }>('GET', `/api/tenants/${encodeURIComponent(tenantId)}/assessments`)).assessments,
  assessment: (tenantId: string, id: string) =>
    request<Assessment>('GET', `/api/tenants/${encodeURIComponent(tenantId)}/assessments/${encodeURIComponent(id)}`),
  /** Removes an assessment with its reports and snapshot; 409 for the newest complete one. */
  removeAssessment: (tenantId: string, id: string) =>
    request<void>('DELETE', `/api/tenants/${encodeURIComponent(tenantId)}/assessments/${encodeURIComponent(id)}`),
  /** The assessment exceptions of a tenant; they apply from the next assessment on. */
  assessmentExceptions: async (tenantId: string) =>
    (await request<{ exceptions: AssessmentException[] }>('GET', `/api/tenants/${encodeURIComponent(tenantId)}/assessment-exceptions`))
      .exceptions,
  /** Replaces the whole exception of a check. */
  saveAssessmentException: (tenantId: string, checkId: string, input: AssessmentExceptionInput) =>
    request<AssessmentException>(
      'PUT',
      `/api/tenants/${encodeURIComponent(tenantId)}/assessment-exceptions/${encodeURIComponent(checkId)}`,
      input,
    ),
  removeAssessmentException: (tenantId: string, checkId: string) =>
    request<void>('DELETE', `/api/tenants/${encodeURIComponent(tenantId)}/assessment-exceptions/${encodeURIComponent(checkId)}`),
  downloadAssessment: (tenantId: string, id: string, format: AssessmentReportFormat) =>
    download(
      `/api/tenants/${encodeURIComponent(tenantId)}/assessments/${encodeURIComponent(id)}/report?format=${format}`,
      `${tenantId}-assessment-${id}.${format}`,
    ),
  /** The audit log, newest first. */
  audit: (query: AuditQuery) => {
    const search = new URLSearchParams();
    if (query.tenant) search.set('tenant', query.tenant);
    if (query.kind?.length) search.set('kind', query.kind.join(',').toLowerCase());
    if (query.result?.length) search.set('result', query.result.join(',').toLowerCase());
    if (query.search) search.set('search', query.search);
    if (query.from) search.set('from', query.from);
    if (query.to) search.set('to', query.to);
    if (query.limit) search.set('limit', String(query.limit));
    const text = search.toString();
    return request<AuditPage>('GET', `/api/audit${text ? `?${text}` : ''}`);
  },
};
