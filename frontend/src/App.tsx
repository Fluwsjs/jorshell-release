import { lazy, Suspense, useCallback, useEffect, useMemo, useRef, useState, type CSSProperties } from 'react';
import { api, ApiError } from './api';
import type {
  ActionLoadError,
  ActionManifest,
  ParameterValue,
  RunRecord,
  RunStartOptions,
  RunStatus,
  SessionInfo,
  Tenant,
  View,
} from './types';
import { useLocalStorage } from './lib/useLocalStorage';
import { useMediaQuery } from './lib/useMediaQuery';
import { useRun } from './lib/useRun';
import { useSignIn, type SignInControl } from './lib/useSignIn';
import { productInfo } from './lib/products';
import { shouldPlayIntro } from './lib/intro';
import { clamp, cx, isWorkflow, safeColor } from './lib/util';
import { FeaturesContext, useFeature } from './lib/features';
import { ActionDetail, type Prefill } from './components/ActionDetail';
import { ActionList, type RiskFilter } from './components/ActionList';
import { AssessmentView } from './components/AssessmentView';
import { AuditLog } from './components/AuditLog';
import { CommandPalette } from './components/CommandPalette';
import { Home } from './components/Home';
import { PackageLibrary } from './components/PackageLibrary';
import { Portfolio } from './components/Portfolio';
import { UserOverview } from './components/UserOverview';
import { ResultPanel, type ResultTab } from './components/ResultPanel';
import { RoleTemplateEditor } from './components/RoleTemplateEditor';
import { DossierView } from './components/DossierView';
import { RunHistory } from './components/RunHistory';
import { SignInBanner } from './components/SignInBanner';
import { Sidebar } from './components/Sidebar';
import { Splitter } from './components/Splitter';
import { Intro } from './components/Intro';
import { StatusScreen } from './components/StatusScreen';
import { TenantManager } from './components/TenantManager';
import { Toaster } from './components/Toaster';
import { TooltipLayer } from './components/Tooltip';
import { TopBar } from './components/TopBar';
import { Banner, ErrorBoundary, PageContainer } from './components/ui';

type Boot =
  | { kind: 'loading' }
  | { kind: 'error'; status: number; message: string }
  | {
      kind: 'ready';
      session: SessionInfo;
      tenants: Tenant[];
      warnings: string[];
      actions: ActionManifest[];
      actionErrors: ActionLoadError[];
    };

export default function App() {
  const [boot, setBoot] = useState<Boot>({ kind: 'loading' });
  // The opening (components/Intro.tsx): playing, and holding the entrance animations of the app until it lets go.
  const [intro, setIntro] = useState(() => shouldPlayIntro());
  const [hold, setHold] = useState(intro);

  useEffect(() => {
    let cancelled = false;
    Promise.all([api.session(), api.tenants(), api.actions()])
      .then(([session, list, catalog]) => {
        if (!cancelled) {
          setBoot({
            kind: 'ready',
            session,
            tenants: list.tenants,
            warnings: list.warnings,
            actions: catalog.actions,
            actionErrors: catalog.errors,
          });
        }
      })
      .catch((error: unknown) => {
        if (!cancelled) {
          const status = error instanceof ApiError ? error.status : 0;
          const message = error instanceof Error ? error.message : 'Onbekende fout.';
          setBoot({ kind: 'error', status, message });
        }
      });
    return () => {
      cancelled = true;
    };
  }, []);

  if (boot.kind === 'error') {
    return <StatusScreen kind={boot.status === 401 ? 'auth' : 'error'} message={boot.message} />;
  }
  if (boot.kind === 'loading' && !intro) {
    return <StatusScreen kind="loading" />;
  }
  return (
    <>
      {boot.kind === 'ready' && (
        // Always this wrapper, so the end of the opening does not mount the app anew.
        <div className={cx('contents', intro && 'intro-shell', hold && 'intro-hold')}>
          <FeaturesContext.Provider value={boot.session.features}>
            <Shell
              session={boot.session}
              initialTenants={boot.tenants}
              initialWarnings={boot.warnings}
              actions={boot.actions}
              actionErrors={boot.actionErrors}
            />
          </FeaturesContext.Provider>
        </div>
      )}
      {intro && (
        <Intro
          ready={boot.kind === 'ready'}
          user={boot.kind === 'ready' ? boot.session.user : null}
          setHold={setHold}
          setPlaying={setIntro}
        />
      )}
    </>
  );
}

/** Holds the tenant list. Without tenants only tenant management is shown (first run). */
function Shell({
  session,
  initialTenants,
  initialWarnings,
  actions,
  actionErrors,
}: {
  session: SessionInfo;
  initialTenants: Tenant[];
  initialWarnings: string[];
  actions: ActionManifest[];
  actionErrors: ActionLoadError[];
}) {
  const [tenants, setTenants] = useState(initialTenants);
  const [warnings, setWarnings] = useState(initialWarnings);
  const [testingId, setTestingId] = useState<string | null>(null);

  const refresh = useCallback(async () => {
    const list = await api.tenants();
    setTenants(list.tenants);
    setWarnings(list.warnings);
  }, []);
  const signIn = useSignIn(tenants, refresh);

  const onTenantsChanged = useCallback(
    (list: Tenant[], nextWarnings: string[], focusId?: string) => {
      if (focusId && tenants.length === 0) {
        // First tenant added: open the workspace on tenant management so the connection can be tested.
        window.localStorage.setItem('jorshell.tenant', JSON.stringify(focusId));
        window.localStorage.setItem('jorshell.view', JSON.stringify({ kind: 'tenants' }));
      }
      setTenants(list);
      setWarnings(nextWarnings);
    },
    [tenants.length],
  );

  if (tenants.length === 0) {
    return (
      <div className="flex h-full flex-col">
        <TopBar session={session} />
        <div className="app-sheet mx-2 mb-2 flex min-h-0 flex-1 overflow-hidden rounded-3xl border border-line bg-canvas">
          <TenantManager
            tenants={[]}
            warnings={warnings}
            activeId={null}
            testingId={testingId}
            onTestingChange={setTestingId}
            signIn={signIn}
            onChanged={onTenantsChanged}
          />
        </div>
      </div>
    );
  }
  return (
    <Workspace
      session={session}
      tenants={tenants}
      warnings={warnings}
      actions={actions}
      actionErrors={actionErrors}
      testingId={testingId}
      onTestingChange={setTestingId}
      signIn={signIn}
      onTenantsChanged={onTenantsChanged}
    />
  );
}

// Pages where you run actions: they show the sign-in banner while the tenant is not signed in.
const isView = (value: unknown): value is View =>
  typeof value === 'object' && value !== null && 'kind' in value && typeof value.kind === 'string';
const isStringArray = (value: unknown): value is string[] => Array.isArray(value) && value.every((item) => typeof item === 'string');
const isNumber = (value: unknown): value is number => typeof value === 'number' && Number.isFinite(value);
const isBoolean = (value: unknown): value is boolean => typeof value === 'boolean';
/** Pixels for the details of a workflow: two columns of fields. */
const WORKFLOW_WIDTH = 620;
const isString = (value: unknown): value is string => typeof value === 'string';

// Workspaces behind feature flags load on first use, so the main bundle does not grow.
const ToolboxView = lazy(() => import('./workspaces/ToolboxView'));
const CasesView = lazy(() => import('./workspaces/CasesView'));

interface WorkspaceProps {
  session: SessionInfo;
  tenants: Tenant[];
  warnings: string[];
  actions: ActionManifest[];
  actionErrors: ActionLoadError[];
  testingId: string | null;
  onTestingChange: (id: string | null) => void;
  signIn: SignInControl;
  onTenantsChanged: (tenants: Tenant[], warnings: string[], focusId?: string) => void;
}

function Workspace({
  session,
  tenants,
  warnings,
  actions,
  actionErrors,
  testingId,
  onTestingChange,
  signIn,
  onTenantsChanged,
}: WorkspaceProps) {
  const [tenantId, setTenantId] = useLocalStorage('jorshell.tenant', tenants[0].id, isString);
  const tenant = tenants.find((t) => t.id === tenantId) ?? tenants[0];

  const toolboxOn = useFeature('toolbox');
  const casesOn = useFeature('cases');
  // A stored view of a workspace that is switched off falls back to Start.
  const [view, storeView] = useLocalStorage<View>(
    'jorshell.view',
    { kind: 'home' },
    (value): value is View => isView(value) && (value.kind !== 'toolbox' || toolboxOn) && (value.kind !== 'cases' || casesOn),
  );
  // Every screen is a step in the history of the window, so Back (Alt+Left, the mouse button) returns to
  // the previous screen instead of leaving the app.
  const setView = useCallback(
    (next: View) => {
      const same = JSON.stringify(window.history.state?.view) === JSON.stringify(next);
      window.history[same ? 'replaceState' : 'pushState']({ view: next }, '');
      storeView(next);
    },
    [storeView],
  );
  const firstView = useRef(view);
  useEffect(() => {
    window.history.replaceState({ view: firstView.current }, '');
    const onPop = (event: PopStateEvent) => {
      if (isView(event.state?.view)) storeView(event.state.view);
    };
    window.addEventListener('popstate', onPop);
    return () => window.removeEventListener('popstate', onPop);
  }, [storeView]);
  const [favorites, setFavorites] = useLocalStorage<string[]>('jorshell.favorites', [], isStringArray);
  const [detailWidth, setDetailWidth] = useLocalStorage('jorshell.detailWidth', 420, isNumber);
  const [resultHeight, setResultHeight] = useLocalStorage('jorshell.resultHeight', 300, isNumber);
  const [resultCollapsed, setResultCollapsed] = useLocalStorage('jorshell.resultCollapsed', false, isBoolean);

  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [search, setSearch] = useState('');
  const [riskFilter, setRiskFilter] = useState<RiskFilter>('all');
  const [resultTab, setResultTab] = useState<ResultTab>('result');
  const [paletteOpen, setPaletteOpen] = useState(false);
  const [prefill, setPrefill] = useState<Prefill | null>(null);
  const runs = useRun();
  const run = runs.view;
  const clearRun = runs.clear;

  const searchRef = useRef<HTMLInputElement>(null);
  const dragStart = useRef({ width: 0, height: 0 });

  // Ctrl+K: the command palette (actions, tenants, screens).
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'k') {
        event.preventDefault();
        setPaletteOpen((open) => !open);
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  // Results belong to one tenant: switching tenant clears them, so nothing on screen
  // can be mistaken for data from the newly selected tenant. A busy run keeps running
  // on the server and stays in the run history of its own tenant.
  const shownTenant = useRef(tenant.id);
  const selectTenant = useCallback(
    (id: string) => {
      clearRun();
      setPrefill(null);
      setTenantId(id);
      shownTenant.current = id;
    },
    [clearRun, setTenantId],
  );

  // The active tenant can also change without a click (its profile was removed): clear results then too.
  useEffect(() => {
    if (shownTenant.current !== tenant.id) {
      clearRun();
      setPrefill(null);
      shownTenant.current = tenant.id;
    }
  }, [tenant.id, clearRun]);

  const counts = useMemo(() => {
    const result: Record<string, number> = {};
    for (const action of actions) {
      result[action.product] = (result[action.product] ?? 0) + 1;
    }
    return result;
  }, [actions]);

  const inView = useMemo(() => {
    switch (view.kind) {
      case 'favorites':
        return actions.filter((a) => favorites.includes(a.id));
      case 'product':
        return actions.filter((a) => a.product === view.product);
      default:
        return actions;
    }
  }, [actions, view, favorites]);

  const searched = useMemo(() => {
    const needle = search.trim().toLowerCase();
    return needle
      ? inView.filter((a) => `${a.name} ${a.description} ${a.id} ${a.category} ${a.product}`.toLowerCase().includes(needle))
      : inView;
  }, [inView, search]);
  const filtered = useMemo(() => (riskFilter === 'all' ? searched : searched.filter((a) => a.risk === riskFilter)), [searched, riskFilter]);
  const riskCounts = useMemo(() => {
    const counts: Record<RiskFilter, number> = { all: searched.length, read: 0, change: 0, destructive: 0 };
    for (const a of searched) counts[a.risk] += 1;
    return counts;
  }, [searched]);

  const selected = actions.find((a) => a.id === selectedId) ?? null;
  const notHybridReason = `${tenant.displayName} is geen hybride tenant: on-prem AD-acties zijn hier niet beschikbaar.`;
  const productBlocked = view.kind === 'product' && productInfo(view.product)?.hybridOnly === true && !tenant.isHybrid;
  // Also block an already selected AD action after switching to a cloud-only tenant.
  const selectedBlocked = selected !== null && productInfo(selected.product)?.hybridOnly === true && !tenant.isHybrid;

  const runAction = async (values: Record<string, ParameterValue>, options?: RunStartOptions) => {
    if (!selected || selectedBlocked) {
      return null;
    }
    const record = await runs.start(tenant.id, selected.id, values, options);
    setResultTab(isWorkflow(selected.id, selected.product) ? 'result' : 'log');
    setResultCollapsed(false);
    return record;
  };

  const openRun = (record: RunRecord) => {
    runs.open(record);
    setResultTab(
      isWorkflow(record.action, record.product)
        ? 'result'
        : record.status === 'running'
          ? 'log'
          : record.risk !== 'read'
            ? 'changes'
            : 'result',
    );
    setResultCollapsed(false);
  };

  const showAction = useCallback(
    (action: ActionManifest) => {
      setView({ kind: 'product', product: action.product });
      setSelectedId(action.id);
      setSearch('');
      setRiskFilter('all');
    },
    [setView],
  );

  // A run from the top bar can belong to another tenant: switch to it first, then show it in the run history.
  const openAnyRun = (record: RunRecord) => {
    if (record.tenant !== tenant.id) selectTenant(record.tenant);
    setView({ kind: 'history' });
    openRun(record);
  };

  // From a dossier: the run is fetched first, then shown in the run history like any other.
  const openRunById = (runId: string) => {
    api
      .run(tenant.id, runId)
      .then(({ run: record }) => {
        setView({ kind: 'history' });
        openRun(record);
      })
      .catch(() => setView({ kind: 'history' }));
  };

  const openActionWith = (actionId: string, values: Prefill['values']) => {
    const action = actions.find((a) => a.id === actionId);
    if (!action) return;
    showAction(action);
    setPrefill({ actionId: action.id, values, nonce: Date.now() });
  };

  // From the morning check: first the tenant (that clears the prefill), then the screen, like openAnyRun.
  const openUserIn = (tenantId: string, upn: string) => {
    if (tenantId !== tenant.id) selectTenant(tenantId);
    setView({ kind: 'user', user: upn });
  };
  const openActionIn = (tenantId: string, actionId: string, values: Prefill['values']) => {
    if (tenantId !== tenant.id) selectTenant(tenantId);
    openActionWith(actionId, values);
  };

  const testConnection = async () => {
    onTestingChange(tenant.id);
    try {
      return await api.testTenant(tenant.id);
    } finally {
      onTestingChange(null);
      api
        .tenants()
        .then((list) => onTenantsChanged(list.tenants, list.warnings))
        .catch(() => undefined);
    }
  };

  const rerun = (record: RunRecord) => {
    const action = actions.find((a) => a.id === record.action);
    if (!action) return;
    showAction(action);
    setPrefill({ actionId: action.id, values: record.parameters, nonce: Date.now() });
  };

  // When a run finishes, switch from the live log to its changes (actions that change) or
  // to the result table (read actions). A failed run keeps the log in view; a workflow stays on its steps.
  const status: RunStatus | null = run?.record.status ?? null;
  const changesRun = run !== null && run.record.risk !== 'read';
  const workflowRun = run !== null && isWorkflow(run.record.action, run.record.product);
  const previousStatus = useRef<RunStatus | null>(null);
  useEffect(() => {
    if (previousStatus.current === 'running' && status === 'success' && !workflowRun) {
      setResultTab(changesRun ? 'changes' : 'result');
    }
    previousStatus.current = status;
  }, [status, changesRun, workflowRun]);

  const running = run?.record.status === 'running' && run.record.tenant === tenant.id;
  const assessmentAction = actions.find((a) => a.assessment === true && a.risk === 'read') ?? null;

  const title =
    view.kind === 'all' ? 'Alle acties' : view.kind === 'favorites' ? 'Favorieten' : view.kind === 'product' ? view.product : '';

  // Results only show where they belong: next to the actions and in the run history, once there is a run.
  const actionView = view.kind === 'all' || view.kind === 'favorites' || view.kind === 'product';

  // The result of another action folds to its status bar, so the open action gets the room; on its own action, or with
  // no action open, it opens again.
  const runActionId = run?.record.action;
  useEffect(() => {
    if (actionView && runActionId) setResultCollapsed(selectedId !== null && selectedId !== runActionId);
  }, [actionView, selectedId, runActionId, setResultCollapsed]);

  // Beside each other there is room for the list and the details; in a small window it is one or the other.
  const stacked = useMediaQuery('(max-width: 900px)');
  const showList = !stacked || !actionView || selected === null;
  const showDetail = actionView && (!stacked || selected !== null);
  // A workflow has the longest form of the app: it gets room for two columns.
  const paneWidth = selected && isWorkflow(selected.id, selected.product) ? Math.max(detailWidth, WORKFLOW_WIDTH) : detailWidth;

  const showResult = run !== null && (actionView || view.kind === 'history');

  const rootStyle = { '--tenant': safeColor(tenant.accentColor) } as CSSProperties;

  return (
    <div className="flex h-full flex-col" style={rootStyle}>
      {/* The tenant's own color over the full width: always visible which tenant this is. */}
      <div className="h-0.5 shrink-0 bg-(--tenant)" aria-hidden="true" />
      {/* First stop for Tab: past the sidebar and the top bar. */}
      <a
        href="#inhoud"
        onClick={(event) => {
          event.preventDefault();
          document.getElementById('inhoud')?.focus();
        }}
        className="fixed top-2 left-2 z-50 -translate-y-16 rounded-md bg-accent-solid px-3 py-2 text-dense font-medium text-on-accent focus:translate-y-0"
      >
        Naar inhoud
      </a>
      <Toaster />
      <TooltipLayer />
      <CommandPalette
        open={paletteOpen}
        onClose={() => setPaletteOpen(false)}
        actions={actions}
        tenants={tenants}
        activeTenant={tenant}
        canSearchDirectory={
          tenant.authMode !== 'delegated' || (tenant.session?.state === 'signed-in' && tenant.session.services.includes('graph'))
        }
        onSelectAction={showAction}
        onSelectTenant={selectTenant}
        onSelectView={setView}
        onSelectUser={(user) => setView({ kind: 'user', user })}
        onSelectGroup={(group) => openActionWith('entra.groups.members.list', { Group: group })}
      />

      <div className="flex min-h-0 flex-1">
        <Sidebar
          view={view}
          onChange={setView}
          onHome={() => setView({ kind: 'home' })}
          counts={counts}
          session={session}
          tenants={tenants}
          tenant={tenant}
          signIn={signIn}
          testing={testingId === tenant.id}
          onSelectTenant={selectTenant}
          onTest={testConnection}
          onOpenSearch={() => setPaletteOpen(true)}
          runsKey={`${run?.record.runId ?? ''}:${run?.record.status ?? ''}`}
          onOpenRun={openAnyRun}
        />

        {/* The sheet: the only place where work happens, set on the frame. */}
        <div className="app-sheet my-2 mr-2 flex min-w-0 flex-1 flex-col overflow-hidden rounded-3xl border border-line bg-canvas">
          {/* Start only: elsewhere the sidebar and the action panel ask for the sign-in where it is needed. */}
          {view.kind === 'home' && <SignInBanner tenant={tenant} signIn={signIn} />}
          <div id="inhoud" tabIndex={-1} className="flex min-h-0 flex-1 focus:outline-none">
            <ErrorBoundary label="Dit scherm" resetKey={`${tenant.id}:${view.kind}`} className="flex-1">
              {view.kind === 'tenants' ? (
                <main className="enter-children flex min-w-0 flex-1">
                  <TenantManager
                    tenants={tenants}
                    warnings={warnings}
                    activeId={tenant.id}
                    testingId={testingId}
                    onTestingChange={onTestingChange}
                    signIn={signIn}
                    onChanged={onTenantsChanged}
                    onActivate={selectTenant}
                  />
                </main>
              ) : view.kind === 'portfolio' ? (
                <main className="enter-children flex min-w-0 flex-1">
                  <Portfolio
                    tenants={tenants}
                    activeId={tenant.id}
                    signIn={signIn}
                    onOpen={(id) => {
                      selectTenant(id);
                      setView({ kind: 'home' });
                    }}
                    onOpenView={(id, target) => {
                      selectTenant(id);
                      setView(target);
                    }}
                    onManage={() => setView({ kind: 'tenants' })}
                    onOpenUser={openUserIn}
                    onOpenAction={openActionIn}
                  />
                </main>
              ) : view.kind === 'home' ? (
                <main className="enter-children flex min-w-0 flex-1">
                  <Home
                    tenant={tenant}
                    tenants={tenants}
                    onOpenUser={openUserIn}
                    onOpenAction={openActionIn}
                    user={session.user}
                    signIn={signIn}
                    actions={actions}
                    favorites={favorites}
                    refreshKey={runs.finishedCount}
                    onView={setView}
                    onNewAssessment={assessmentAction ? () => showAction(assessmentAction) : null}
                    onSelectAction={showAction}
                    onOpenRun={(record) => {
                      setView({ kind: 'history' });
                      openRun(record);
                    }}
                  />
                </main>
              ) : view.kind === 'user' ? (
                <main className="enter-children flex min-w-0 flex-1">
                  <UserOverview
                    key={tenant.id}
                    tenant={tenant}
                    actions={actions}
                    user={view.user}
                    onUserChange={(user) => setView({ kind: 'user', user })}
                    onOpenAction={openActionWith}
                    onOpenRun={openRunById}
                    onOpenDossiers={() => setView({ kind: 'dossiers' })}
                    onSignIn={() => signIn.signIn(tenant.id)}
                  />
                </main>
              ) : view.kind === 'packages' ? (
                <main className="enter-children flex min-w-0 flex-1">
                  <PackageLibrary
                    tenant={tenant}
                    onBuild={() => {
                      const action = actions.find((a) => a.id === 'intune.packages.build');
                      if (action) showAction(action);
                    }}
                    onPublish={(packageId) => {
                      const action = actions.find((a) => a.id === 'intune.packages.publish');
                      if (!action) return;
                      showAction(action);
                      setPrefill({ actionId: action.id, values: { Package: packageId }, nonce: Date.now() });
                    }}
                  />
                </main>
              ) : view.kind === 'roletemplates' ? (
                <main className="enter-children flex min-w-0 flex-1">
                  <RoleTemplateEditor key={tenant.id} tenant={tenant} />
                </main>
              ) : view.kind === 'toolbox' || view.kind === 'cases' ? (
                <main className="enter-children flex min-w-0 flex-1">
                  <Suspense fallback={null}>{view.kind === 'toolbox' ? <ToolboxView /> : <CasesView />}</Suspense>
                </main>
              ) : view.kind === 'dossiers' ? (
                <main className="enter-children flex min-w-0 flex-1">
                  <DossierView
                    key={tenant.id}
                    tenant={tenant}
                    actions={actions}
                    refreshKey={runs.finishedCount}
                    onOpenAction={openActionWith}
                    onOpenRun={openRunById}
                  />
                </main>
              ) : (
                <main className="enter-children flex min-w-0 flex-1 flex-col">
                  {/* The work area keeps room for the form; the result panel gives way first on low windows. */}
                  <div className="flex min-h-[min(26rem,55vh)] flex-1">
                    {view.kind === 'history' ? (
                      <RunHistory
                        tenant={tenant}
                        actions={actions}
                        refreshKey={runs.finishedCount}
                        activeRunId={run?.record.runId ?? null}
                        onOpen={openRun}
                        onRerun={rerun}
                        onBrowse={() => setView({ kind: 'all' })}
                      />
                    ) : view.kind === 'audit' ? (
                      <AuditLog
                        key={view.auditKind ?? 'all'}
                        tenants={tenants}
                        activeTenant={tenant}
                        actions={actions}
                        refreshKey={runs.finishedCount}
                        initialKind={view.auditKind}
                      />
                    ) : view.kind === 'assessments' ? (
                      <AssessmentView
                        key={`${view.status?.join() ?? ''}:${view.category ?? ''}:${view.finding ?? ''}`}
                        tenant={tenant}
                        refreshKey={runs.finishedCount}
                        onNewAssessment={assessmentAction ? () => showAction(assessmentAction) : null}
                        initialStatus={view.status}
                        initialCategory={view.category}
                        initialFinding={view.finding}
                      />
                    ) : showList ? (
                      <div className="flex min-w-0 flex-1 flex-col">
                        {actionErrors.length > 0 && view.kind === 'all' && (
                          <PageContainer className="pt-4">
                            <Banner>
                              {actionErrors.length === 1 ? '1 actie is' : `${actionErrors.length} acties zijn`} overgeslagen:{' '}
                              {actionErrors.map((e) => `${e.id} (${e.problems.join(' ')})`).join('; ')}
                            </Banner>
                          </PageContainer>
                        )}
                        <ActionList
                          ref={searchRef}
                          title={title}
                          actions={filtered}
                          total={inView.length}
                          riskCounts={riskCounts}
                          groupBy={view.kind === 'product' ? 'category' : 'product'}
                          selectedId={selectedId}
                          onSelect={setSelectedId}
                          favorites={favorites}
                          onToggleFavorite={(id) =>
                            setFavorites((current) => (current.includes(id) ? current.filter((f) => f !== id) : [...current, id]))
                          }
                          search={search}
                          onSearchChange={setSearch}
                          riskFilter={riskFilter}
                          onRiskFilterChange={setRiskFilter}
                          disabledReason={productBlocked ? notHybridReason : undefined}
                          emptyHint={
                            view.kind === 'favorites' && favorites.length === 0
                              ? 'Klik op de ster naast een actie om hem hier vast te zetten.'
                              : 'Pas de zoekterm of het risicofilter aan.'
                          }
                        />
                      </div>
                    ) : null}

                    {/* The details of an action only sit next to the action list. */}
                    {showDetail && (
                      <>
                        {!stacked && (
                          <Splitter
                            orientation="vertical"
                            label="Breedte van het detailpaneel aanpassen"
                            onDragStart={() => {
                              dragStart.current.width = paneWidth;
                            }}
                            onDrag={(dx) => setDetailWidth(clamp(dragStart.current.width - dx, 320, 720))}
                            value={{ now: paneWidth, min: 320, max: 720 }}
                          />
                        )}
                        <ErrorBoundary label="Het detailpaneel" resetKey={selectedId} className="w-96 shrink-0 border-l border-line">
                          <ActionDetail
                            action={selected}
                            tenant={tenant}
                            width={stacked ? '100%' : paneWidth}
                            running={running}
                            blockedReason={selectedBlocked ? notHybridReason : undefined}
                            signIn={signIn}
                            prefill={prefill}
                            currentRun={run?.record ?? null}
                            onRun={runAction}
                            onClose={() => setSelectedId(null)}
                          />
                        </ErrorBoundary>
                      </>
                    )}
                  </div>

                  {showResult && !resultCollapsed && (
                    <Splitter
                      orientation="horizontal"
                      label="Hoogte van het resultaatpaneel aanpassen"
                      onDragStart={() => {
                        dragStart.current.height = resultHeight;
                      }}
                      onDrag={(_dx, dy) =>
                        setResultHeight(clamp(dragStart.current.height - dy, 140, Math.round(window.innerHeight * 0.75)))
                      }
                      onDoubleClick={() => setResultCollapsed(true)}
                      value={{ now: resultHeight, min: 140, max: window.innerHeight * 0.75 }}
                    />
                  )}
                  {showResult && (
                    <ErrorBoundary label="Het resultaat" resetKey={run?.record.runId ?? null} className="shrink-0 border-t border-line">
                      <ResultPanel
                        run={run}
                        tenant={tenant}
                        tab={resultTab}
                        onTabChange={setResultTab}
                        height={resultHeight}
                        collapsed={resultCollapsed}
                        onToggleCollapsed={() => setResultCollapsed((value) => !value)}
                        onCancel={runs.cancel}
                        onOpenUser={(upn) => setView({ kind: 'user', user: upn })}
                        onOpenAction={openActionWith}
                      />
                    </ErrorBoundary>
                  )}
                </main>
              )}
            </ErrorBoundary>
          </div>
        </div>
      </div>
    </div>
  );
}
