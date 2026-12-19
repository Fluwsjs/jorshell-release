export type Risk = 'read' | 'change' | 'destructive';

/** user-list: like multiline (one UPN per line), with a user search above the list. */
/** date: yyyy-MM-dd. role-template: the id of a job profile of the tenant (config/roletemplates.json). */
export type ParameterType =
  | 'string'
  | 'int'
  | 'bool'
  | 'choice'
  | 'user-picker'
  | 'group-picker'
  | 'multiline'
  | 'user-list'
  | 'date'
  | 'role-template'
  | 'package'
  | 'installer'
  // Targets of tools, checked like ConvertTo-JorTargetValue on the server (lib/targets.ts).
  | 'host'
  | 'ip'
  | 'cidr'
  | 'url'
  | 'port';

export type ParameterValue = string | number | boolean;

export interface ParameterChoice {
  value: string;
  label: string;
}

/** A parameter of action.json, normalized by the server (choices always as value + label). */
export interface ActionParameter {
  name: string;
  type: ParameterType;
  label: string;
  required: boolean;
  default?: ParameterValue;
  choices?: ParameterChoice[];
  help?: string;
  placeholder?: string;
  min?: number;
  max?: number;
  /** group-picker only: members-editable greys out groups whose members JorShell cannot change. */
  filter?: 'members-editable';
  /** Folded under 'Meer opties' in the form. */
  advanced?: boolean;
}

export type DirectoryKind = 'user' | 'group';

/** A user or group found by GET /api/tenants/:id/directory (Find-JorDirectoryObject). */
export interface DirectoryItem {
  id: string;
  kind: DirectoryKind;
  displayName: string;
  /** What goes in the field: the UPN of a user, the object ID of a group. */
  value: string;
  /** UPN of a user, e-mail address of a group. */
  secondary: string | null;
  tags: string[];
  /** Groups only: whether JorShell can change the members, and if not, why. */
  membersEditable: boolean | null;
  reason: string | null;
}

export type Row = Record<string, unknown>;

/** Mirrors action.json (see MASTER_PROMPT §4.3), as loaded and checked by Get-JorAction. */
export interface ActionManifest {
  id: string;
  name: string;
  description: string;
  product: string;
  category: string;
  risk: Risk;
  supportsWhatIf: boolean;
  services: string[];
  /** Services used when available (Exchange Online in the assessment). */
  optionalServices?: string[];
  /** Workflows: on a hybrid tenant the action also needs on-premises AD. */
  hybrid?: boolean;
  graphScopes?: string[];
  parameters: ActionParameter[];
  output?: { type: string; defaultColumns?: string[] };
  assessment?: boolean;
  timeoutMinutes?: number;
  /** Lucide icon name for the start screen; null falls back to the product icon. */
  icon?: string | null;
  /** Non-blocking remarks of the loader, for example a Graph scope outside the Reader role. */
  warnings?: string[];
  /** Tools: the official sources behind the explanation. */
  references?: { title: string; url: string }[];
}

/** An action folder that could not be loaded. */
export interface ActionLoadError {
  id: string;
  problems: string[];
}

/** Result of the last connection test per service (see Get-JorTenantConnectionStatus). */
export type CheckStatus = 'untested' | 'skipped' | 'ok' | 'warning' | 'error';
export type ServiceKey = 'graph' | 'exchange' | 'teams' | 'ad';

export interface ServiceCheck {
  status: CheckStatus;
  message: string;
  testedAt: string | null;
}

/** How JorShell connects to a tenant: your own admin account (default) or app registrations. */
export type AuthMode = 'delegated' | 'app';

export interface ConnectionSummary {
  tenant: string;
  testedAt: string | null;
  overall: CheckStatus;
  /** Mode of the last test; null when never tested. */
  authMode: AuthMode | null;
  account: string | null;
  services: Record<ServiceKey, ServiceCheck>;
}

export type SignInService = 'graph' | 'exchange';

/** Sign-in with your own account, kept in server memory only (see Get-JorTenantSession). Never holds tokens. */
export interface TenantSession {
  tenant: string;
  state: 'signing-in' | 'signed-in';
  account: string | null;
  access: 'read' | 'change';
  services: SignInService[];
  signedInAt: string | null;
  startedAt: string | null;
  expiresOn: string | null;
  /** Graph permissions the sign-in really carries (names only), to see whether an action may change. */
  scopes?: string[];
}

export interface AppRef {
  appId: string;
  certThumbprint: string;
}

/** Mirrors config/tenants.json. Holds ids and thumbprints only, never secrets. */
export interface TenantProfile {
  id: string;
  displayName: string;
  tenantId: string;
  primaryDomain: string;
  initialDomain: string | null;
  accentColor: string;
  authMode: AuthMode;
  /** Expected admin account (UPN), used as sign-in hint. */
  signInAccount: string | null;
  isHybrid: boolean;
  apps: { reader: AppRef | null; operator: AppRef | null };
  adServer: string | null;
  adCredentialSecretName: string | null;
  exchangeHybrid: boolean;
  exchangeServer: string | null;
  notes: string | null;
  /** Months to keep assessments; null = the default of config/jorshell.json (from 0.36). */
  retentionMonths?: number | null;
}

/** Details of a tenant read after signing in, before it has a profile (see Find-JorTenant). */
export interface FoundTenant {
  tenantId: string;
  displayName: string;
  primaryDomain: string | null;
  initialDomain: string | null;
  onPremisesSyncEnabled: boolean;
  account: string;
  services: SignInService[];
  /** Profile id when this tenant is already in JorShell. */
  existingTenant: string | null;
  existingAuthMode: AuthMode | null;
}

export interface Tenant extends TenantProfile {
  connection: ConnectionSummary;
  session: TenantSession | null;
}

export interface FieldProblem {
  field: string;
  message: string;
}

export interface CertificateInfo {
  thumbprint: string;
  subject: string;
  friendlyName: string;
  notBefore: string;
  notAfter: string;
  daysRemaining: number;
  hasPrivateKey: boolean;
  isValid: boolean;
  isJorShell: boolean;
}

export interface Check {
  status: CheckStatus;
  message: string;
  detail?: Record<string, unknown> | null;
}

export interface RoleTestResult {
  /** 'Account' when tested with your own account. */
  role: 'Reader' | 'Operator' | 'Account';
  appId: string | null;
  account: string | null;
  certificate: Check | null;
  services: Partial<Record<'graph' | 'exchange' | 'teams', Check>>;
}

/** Stored in data/<tenant>/connection.json by Test-JorTenantConnection. */
export interface ConnectionTestResult {
  tenant: string;
  testedAt: string;
  authMode: AuthMode;
  account: string | null;
  overall: CheckStatus;
  durationMs: number;
  roles: RoleTestResult[];
  ad: Check | null;
}

export interface ConnectionTestRun {
  ok: boolean;
  error: string | null;
  durationMs: number;
  result: ConnectionTestResult | null;
  logs: LogEntry[];
  connection: ConnectionSummary;
}

export interface SessionInfo {
  user: string;
  computer: string;
  version: string;
  phase: number;
  /** Feature flags (docs/adr/0003-feature-flags.md): name -> on or off; fixed until a restart. */
  features: Record<string, boolean>;
  /** Release channel of the updater; null for a repository checkout, which gets no updates. */
  updateChannel: UpdateChannel | null;
}

/** stable: only released versions; beta: also prereleases (docs/adr/0001-releasekanalen.md). */
export type UpdateChannel = 'stable' | 'beta';

export type LogLevel = 'Info' | 'Warn' | 'Error';

export interface LogEntry {
  timestamp: string;
  level: LogLevel;
  message: string;
}

/** 'interrupted': JorShell stopped while the run was busy. */
export type RunStatus = 'running' | 'success' | 'failed' | 'cancelled' | 'interrupted';

/** data/<tenant>/runs/<runId>/run.json (see Initialize-JorRunRecord). Parameters are masked. */
export interface RunRecord {
  runId: string;
  tenant: string;
  tenantName: string;
  tenantDomain: string;
  tenantGuid: string;
  action: string;
  actionName: string;
  product: string;
  category: string;
  risk: Risk;
  parameters: Record<string, unknown>;
  whatIf: boolean;
  source: 'web' | 'console';
  authMode: 'delegated' | 'app' | 'none';
  account: string | null;
  user: string;
  computer: string;
  status: RunStatus;
  startedAt: string;
  finishedAt: string | null;
  durationMs: number | null;
  rowCount: number | null;
  truncated: boolean;
  columns: string[];
  defaultColumns: string[];
  error: string | null;
  /** For an execution: the WhatIf preview it was approved with. */
  previewRunId: string | null;
  /** Actions that change: how many changes were planned, done, skipped, ... (null for read actions). */
  changes: ChangeSummary | null;
  /** True while this server is executing the run. */
  active: boolean;
  /** Files the run published (Publish-JorRunFile), such as the offboarding report. */
  files?: RunFile[];
  /** How many values the run shows once (Write-JorSecret) are still waiting to be fetched. */
  secrets?: number;
}

export interface RunFile {
  name: string;
  size: number;
}

/** A value a run shows once, such as a temporary password. The server forgets it after handing it out. */
export interface RunSecret {
  target: string;
  name: string;
  value: string;
}

/** A job profile of config/roletemplates.json (GET /api/tenants/:id/roletemplates). */
export interface RoleTemplate {
  id: string;
  name: string;
  description: string | null;
  department: string | null;
  jobTitle: string | null;
  groups: string[];
  /** Licences assigned directly (SKU part number or skuId), for tenants without licences via groups. */
  licenses: string[];
  adGroups: string[];
  distributionLists: string[];
  sharedMailboxes: SharedMailboxGrant[];
  teams: string[];
  /** Extra tasks in the onboarding dossier, after the checklist of the tenant. */
  checklist: string[];
}

export interface SharedMailboxGrant {
  mailbox: string;
  /** Also "Verzenden als" on top of full access. */
  sendAs: boolean;
}

/** Defaults of a tenant in roletemplates.json, with the built-in values filled in. */
export interface RoleTemplateDefaults {
  usageLocation: string;
  upnFormat: string;
  companyName: string | null;
  mailboxWaitMinutes: number;
  passwordLength: number;
  /** How long a Temporary Access Pass works from the start date. */
  tapLifetimeHours: number;
  /** Tasks every on- or offboarding dossier of the tenant gets. */
  onboardingChecklist: string[];
  offboardingChecklist: string[];
  /** Hybrid tenants only. */
  onPrem: { ou: string | null; syncServer: string | null; remoteRoutingDomain: string | null };
}

export interface RoleTemplateList {
  defaults: RoleTemplateDefaults | null;
  profiles: RoleTemplate[];
  /** Mistakes in roletemplates.json; broken profiles are left out. */
  problems: string[];
}

/**
 * What happened to one change (Invoke-JorChange): planned in a preview, done, skipped (it was
 * not in the preview), failed, or declined at the console prompt.
 */
export type ChangeStatus = 'planned' | 'done' | 'skipped' | 'failed' | 'declined';

export interface RunChange {
  target: string;
  operation: string;
  status: ChangeStatus;
  error: string | null;
}

export type ChangeSummary = Record<ChangeStatus, number>;

/** A step of a workflow (Invoke-JorWorkflowStep); 'Running' is logged when it starts. */
export type StepStatus = 'Running' | 'Done' | 'Skipped' | 'Planned' | 'Failed' | 'NotRun';

export interface RunStep {
  number: number;
  name: string;
  status: StepStatus;
  detail: string | null;
}

/** One line of a run's live log; seq is its line number in events.jsonl. */
export interface RunEvent extends LogEntry {
  seq: number;
  /** Set on the log lines of Invoke-JorChange. */
  change?: RunChange | null;
  /** Set on the log lines of a workflow step. */
  step?: RunStep | null;
}

/** How a run starts: a read run, a WhatIf preview, or the execution of an approved preview. */
export interface RunStartOptions {
  preview?: boolean;
  previewRunId?: string;
  /** Destructive actions: the tenant name as typed by the user. */
  confirmation?: string;
}

export type AuditKind = 'Read' | 'Preview' | 'Change' | 'Admin';
export type AuditResult = 'Success' | 'Failed' | 'Cancelled' | 'Blocked';

/** One record of data/audit/audit-<yyyy-MM>.jsonl (see Write-JorAudit). Parameters are masked. */
export interface AuditEntry {
  timestamp: string;
  runId: string | null;
  user: string;
  computer: string;
  tenant: string | null;
  action: string;
  parameters: Record<string, unknown> | null;
  whatIf: boolean;
  result: AuditResult;
  durationMs: number | null;
  detail: string | null;
  risk?: Risk;
  changes?: ChangeSummary | null;
  previewRunId?: string | null;
  kind: AuditKind;
}

export interface AuditQuery {
  tenant?: string;
  kind?: AuditKind[];
  result?: AuditResult[];
  search?: string;
  from?: string;
  to?: string;
  limit?: number;
}

export interface AuditPage {
  entries: AuditEntry[];
  /** Matching records before the limit. */
  total: number;
  truncated: boolean;
}

export interface RunResult {
  columns: string[];
  rows: Row[];
  /** Tools and checks (output.type 'checks'): the results themselves, as New-JorCheckResult made them. */
  checks?: CheckResult[];
}

export type CheckResultStatus = 'Pass' | 'Warning' | 'Fail' | 'Error' | 'Info';

/** One result of a tool: what was checked, the verdict in plain language and the raw data. */
export interface CheckResult {
  check: string;
  target: string;
  status: CheckResultStatus;
  summary: string;
  evidence: unknown;
  durationMs: number;
}

/** Payload of the 'end' event of the live log. */
export interface RunEnd {
  runId: string;
  status: RunStatus;
  rowCount: number | null;
  durationMs: number | null;
  error: string | null;
  whatIf?: boolean;
  changes?: ChangeSummary | null;
}

export type ExportFormat = 'csv' | 'xlsx' | 'json';

export type View =
  | { kind: 'home' }
  | { kind: 'portfolio' }
  | { kind: 'packages' }
  | { kind: 'user'; user?: string }
  | { kind: 'all' }
  | { kind: 'favorites' }
  | { kind: 'product'; product: string }
  | { kind: 'history' }
  | { kind: 'audit'; auditKind?: AuditKind }
  | { kind: 'assessments'; status?: FindingStatus[]; category?: string; finding?: string }
  | { kind: 'roletemplates' }
  | { kind: 'dossiers' }
  | { kind: 'tenants' }
  // Workspaces behind feature flags (docs/adr/0003-feature-flags.md).
  | { kind: 'toolbox' }
  | { kind: 'cases' };

export type FindingSeverity = 'Critical' | 'High' | 'Medium' | 'Low' | 'Info';
/** Statuses of a finding (docs/adr/0009-statusmodel.md); assessments before 0.36 only have Pass, Fail, Warning, NotApplicable and Error. */
export type FindingStatus =
  'Pass' | 'Fail' | 'Warning' | 'Partial' | 'NotApplicable' | 'NotLicensed' | 'PermissionDenied' | 'Skipped' | 'Unsupported' | 'Error';

/** Statuses for which a check could not judge the tenant. */
export type NotAssessedStatus = 'NotLicensed' | 'PermissionDenied' | 'Skipped' | 'Unsupported' | 'Error';

/** One check of the tenant assessment. */
export interface Finding {
  id: string;
  category: string;
  title: string;
  severity: FindingSeverity;
  status: FindingStatus;
  detail: string | null;
  recommendation: string | null;
  affectedObjects: string[];
  /** All affected objects; affectedObjects holds the first 500. */
  affectedCount: number;
  reference: string | null;
  /** Framework labels such as SCuBA:MS.AAD.3.2v2 (from 0.31; older assessments have none). */
  tags?: string[];
  effort?: FindingEffort | null;
  /** Why it matters, in plain language. */
  impact?: string | null;
  /** The severity before a tenant exception changed it. */
  defaultSeverity?: FindingSeverity | null;
  /** An accepted risk, as it was when the assessment ran. */
  exception?: FindingException | null;
  /** What was measured and what was expected (from 0.36, for some checks). */
  evidence?: { observed: string; expected: string } | null;
}

export type FindingEffort = 'QuickWin' | 'ShortTerm' | 'Project';

export interface FindingException {
  reason: string;
  until: string;
  expired: boolean;
}

/** An exception of a tenant (GET /api/tenants/:id/assessment-exceptions). */
export interface AssessmentException {
  checkId: string;
  severity: FindingSeverity | null;
  accepted: boolean;
  until: string | null;
  reason: string;
  updatedAt: string;
  updatedBy: string;
}

export interface AssessmentExceptionInput {
  severity?: FindingSeverity;
  accepted?: boolean;
  until?: string;
  reason: string;
}

export interface FrameworkScore {
  key: 'CIS' | 'SCuBA';
  label: string;
  passed: number;
  total: number;
}

export interface TrendPoint {
  id: string;
  startedAt: string;
  score: number | null;
}

/** Counts per status; assessments before 0.36 lack the new statuses. */
export type FindingCounts = Partial<Record<FindingStatus, number>> &
  Record<'Pass' | 'Fail' | 'Warning' | 'NotApplicable' | 'Error', number>;

export interface CoverageCount {
  total: number;
  assessed: number;
  /** assessed / total, rounded down; null without checks. */
  percent: number | null;
  notAssessed: Record<NotAssessedStatus, number>;
}

/** Which part of the checks judged the tenant (from 0.36). */
export interface AssessmentCoverage extends CoverageCount {
  categories: (CoverageCount & { key: string; name: string })[];
}

export interface CategoryScore {
  key: string;
  name: string;
  /** 0-100, or null when no check of the category counts. */
  score: number | null;
  counts: FindingCounts;
}

export interface AssessmentScore {
  score: number | null;
  counts: FindingCounts;
  categories: CategoryScore[];
  /** Accepted risks that have not expired (from 0.32). */
  accepted?: number;
  acceptedByStatus?: { Fail: number; Warning: number };
}

export interface ComparisonItem {
  id: string;
  title: string;
  category: string;
  severity: FindingSeverity;
  before: FindingStatus | null;
  after: FindingStatus;
  affectedDelta: number;
  accepted?: boolean;
}

export interface AssessmentComparison {
  previousId: string;
  previousAt: string;
  previousScore: number | null;
  new: ComparisonItem[];
  resolved: ComparisonItem[];
  unchanged: ComparisonItem[];
}

/** An assessment in the list: no findings, comparison as counts. */
/** Something in a tenant that runs out soon (GET /api/tenants/:id/expiring). */
export interface ExpiringItem {
  kind: 'secret' | 'certificate' | 'subscription';
  /** App registration or licence name. */
  name: string;
  detail: string;
  expiresAt: string;
  daysLeft: number;
}

export interface ExpiringList {
  days: number;
  readAt: string;
  items: ExpiringItem[];
  /** Parts Graph refused; the rest of the list is still right. */
  problems: string[];
}

export interface AssessmentSummary {
  id: string;
  tenant: string;
  startedAt: string;
  finishedAt: string;
  durationMs: number;
  user: string;
  account: string | null;
  partial: boolean;
  summary: AssessmentScore;
  comparison: {
    previousId: string;
    previousAt: string;
    previousScore: number | null;
    new: number;
    resolved: number;
    unchanged: number;
  } | null;
}

export interface Assessment {
  id: string;
  version: string;
  tenant: { id: string; displayName: string; tenantId: string; primaryDomain: string };
  startedAt: string;
  finishedAt: string;
  durationMs: number;
  user: string;
  computer: string;
  account: string | null;
  partial: boolean;
  categories: string[];
  exchange: boolean;
  summary: AssessmentScore;
  comparison: AssessmentComparison | null;
  findings: Finding[];
  frameworks?: FrameworkScore[];
  trend?: TrendPoint[];
  /** From 0.36; null or absent for older assessments. */
  coverage?: AssessmentCoverage | null;
  /** The snapshot of this assessment (data/<tenant>/snapshots/<id>), from 0.36. */
  snapshotId?: string;
}

export type AssessmentReportFormat = 'pdf' | 'html' | 'xlsx' | 'json';

/** A package of the package library (data/packages), shared by all tenants. */
export interface IntunePackage {
  id: string;
  displayName: string;
  version: string;
  publisher: string;
  description: string | null;
  setupFile: string;
  installCommand: string;
  uninstallCommand: string;
  detection:
    | { type: 'msi'; productCode: string }
    | { type: 'app'; name: string; version: string | null }
    | { type: 'file' | 'registry'; path: string; name: string | null };
  architecture: 'x64' | 'x86' | 'both';
  runAs: 'system' | 'user';
  sourceFolder: string;
  fileSize: number;
  createdAt: string;
  createdBy: string;
}

export interface PackageList {
  packages: IntunePackage[];
  problems: string[];
}

/** What JorShell reads from an installer before it builds a package. */
export interface InstallerInfo {
  path: string;
  sourceFolder: string;
  setupFile: string;
  kind: 'msi' | 'exe' | 'script' | 'other';
  size: number;
  /** The kind of EXE installer JorShell recognised (Inno Setup, NSIS, ...), or null. */
  installer: string | null;
  /** A setup for one user only (VS Code's UserSetup): it belongs in the user's context. */
  perUser: boolean;
  /** The folder the installer is in; counting stops at 10,000 files (capped). Broad: Downloads, Desktop and the like. */
  folder: { files: number; bytes: number; capped: boolean; broad: boolean };
  displayName: string | null;
  version: string | null;
  publisher: string | null;
  installCommand: string | null;
  uninstallCommand: string | null;
  detection: 'msi' | 'app' | null;
  /** What still has to be filled in by hand, in Dutch. */
  missing: string[];
}

export type FindingSeverity360 = 'error' | 'warning' | 'info' | 'ok';

/** One finding of the sign-in diagnosis, with the action that usually helps. */
export interface UserFinding {
  severity: FindingSeverity360;
  title: string;
  detail: string;
  advice: string;
  action: { id: string; values: Record<string, unknown> } | null;
}

export interface UserSignIn {
  time: string;
  app: string | null;
  client: string | null;
  legacy: boolean;
  ipAddress: string | null;
  city: string | null;
  country: string | null;
  device: string;
  status: 'success' | 'interrupt' | 'failure';
  errorCode: number;
  title: string;
  failureReason: string | null;
  mfa: string | null;
  conditionalAccess: string | null;
  blockedBy: string[];
}

/** GET /api/tenants/:id/users/:user/overview (Get-JorUserOverview). */
export interface UserOverview {
  tenant: string;
  readAt: string;
  days: number;
  user: {
    id: string;
    displayName: string;
    userPrincipalName: string;
    mail: string | null;
    accountEnabled: boolean;
    userType: string | null;
    createdDateTime: string | null;
    jobTitle: string | null;
    department: string | null;
    officeLocation: string | null;
    companyName: string | null;
    employeeId: string | null;
    mobilePhone: string | null;
    businessPhones: string[];
    usageLocation: string | null;
    synced: boolean;
    onPremisesLastSync: string | null;
    samAccountName: string | null;
    lastPasswordChange: string | null;
    passwordNeverExpires: boolean;
    aliases: string[];
    manager: { displayName: string; userPrincipalName: string } | null;
    lastSignIn: string | null;
    lastNonInteractiveSignIn: string | null;
    lastSuccessfulSignIn: string | null;
  };
  roles: { name: string; scope: string }[];
  groups: { id: string; displayName: string; kind: string; dynamic: boolean; synced: boolean }[];
  authMethods: { type: string; label: string; detail: string | null; created: string | null }[];
  licenses: { sku: string; name: string }[];
  devices: {
    id: string;
    deviceName: string;
    operatingSystem: string;
    model: string | null;
    compliance: string | null;
    lastSync: string | null;
    ownership: string | null;
    encrypted: boolean | null;
  }[];
  risk: { riskLevel: string; riskState: string; riskDetail: string; lastUpdated: string } | null;
  signIns: UserSignIn[];
  sections: Record<string, { available: boolean; message: string | null }>;
  diagnosis: UserFinding[];
}

/** GET /api/update (Get-JorUpdateStatus). */
export interface UpdateStatus {
  installed: boolean;
  currentVersion: string;
  channel: UpdateChannel;
  repository: string | null;
  latestVersion: string | null;
  available: boolean;
  notes: string | null;
  publishedAt: string | null;
  checkedAt: string | null;
  message: string | null;
}

/** A task of a dossier: a checklist item, or a follow-up with a date and an action to open. */
export interface DossierTask {
  id: string;
  text: string;
  /** yyyy-MM-dd */
  due: string | null;
  action: string | null;
  values: Record<string, unknown> | null;
  done: boolean;
  doneAt: string | null;
  doneBy: string | null;
}

/** One on- or offboarding: planned ahead or started by a workflow run (data/<tenant>/dossiers). */
export interface Dossier {
  id: string;
  kind: 'onboarding' | 'offboarding';
  name: string;
  user: string | null;
  /** Start date or last working day, yyyy-MM-dd. */
  date: string | null;
  roleTemplate: string | null;
  ticket: string | null;
  requestedBy: string | null;
  /** The form values of a planned dossier, to open the workflow with. */
  values: Record<string, unknown> | null;
  status: 'planned' | 'active' | 'done';
  runs: { runId: string; action: string; at: string }[];
  tasks: DossierTask[];
  createdAt: string;
  createdBy: string | null;
  updatedAt: string;
}
