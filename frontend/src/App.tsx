import { useCallback, useEffect, useMemo, useRef, useState, type CSSProperties } from 'react';
import { TriangleAlert } from 'lucide-react';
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
import { useRun } from './lib/useRun';
import { useSignIn, type SignInControl } from './lib/useSignIn';
import { productInfo } from './lib/products';
import { clamp, safeColor } from './lib/util';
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
import { RunHistory } from './components/RunHistory';
import { Sidebar } from './components/Sidebar';
import { Splitter } from './components/Splitter';
import { StatusScreen } from './components/StatusScreen';
import { TenantManager } from './components/TenantManager';
import { TopBar } from './components/TopBar';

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

  if (boot.kind === 'loading') {
    return <StatusScreen kind="loading" />;
  }
  if (boot.kind === 'error') {
    return <StatusScreen kind={boot.status === 401 ? 'auth' : 'error'} message={boot.message} />;
  }
  return (
    <Shell
      session={boot.session}
      initialTenants={boot.tenants}
      initialWarnings={boot.warnings}
      actions={boot.actions}
      actionErrors={boot.actionErrors}
    />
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
        <TopBar
          session={session}
          tenants={[]}
          tenant={null}
          testing={false}
          signIn={signIn}
          onSelectTenant={() => {}}
          onManageTenants={() => {}}
        />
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

const isView = (value: unknown): value is View =>
  typeof value === 'object' && value !== null && 'kind' in value && typeof value.kind === 'string';
const isStringArray = (value: unknown): value is string[] => Array.isArray(value) && value.every((item) => typeof item === 'string');
const isNumber = (value: unknown): value is number => typeof value === 'number' && Number.isFinite(value);
const isBoolean = (value: unknown): value is boolean => typeof value === 'boolean';
const isString = (value: unknown): value is string => typeof value === 'string';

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

  const [view, setView] = useLocalStorage<View>('jorshell.view', { kind: 'home' }, isView);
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
  const selectTenant = useCallback(
    (id: string) => {
      clearRun();
      setPrefill(null);
      setTenantId(id);
    },
    [clearRun, setTenantId],
  );

  // The active tenant can also change without a click (its profile was removed): clear results then too.
  const shownTenant = useRef(tenant.id);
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

  const filtered = useMemo(() => {
    const needle = search.trim().toLowerCase();
    return inView.filter(
      (a) =>
        (riskFilter === 'all' || a.risk === riskFilter) &&
        (!needle || `${a.name} ${a.description} ${a.id} ${a.category}`.toLowerCase().includes(needle)),
    );
  }, [inView, search, riskFilter]);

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
    setResultTab('log');
    setResultCollapsed(false);
    return record;
  };

  const openRun = (record: RunRecord) => {
    runs.open(record);
    setResultTab(record.status === 'running' ? 'log' : record.risk !== 'read' ? 'changes' : 'result');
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

  const rerun = (record: RunRecord) => {
    const action = actions.find((a) => a.id === record.action);
    if (!action) return;
    showAction(action);
    setPrefill({ actionId: action.id, values: record.parameters, nonce: Date.now() });
  };

  // When a run finishes, switch from the live log to its changes (actions that change) or
  // to the result table (read actions). A failed run keeps the log in view.
  const status: RunStatus | null = run?.record.status ?? null;
  const changesRun = run !== null && run.record.risk !== 'read';
  const previousStatus = useRef<RunStatus | null>(null);
  useEffect(() => {
    if (previousStatus.current === 'running' && status === 'success') {
      setResultTab(changesRun ? 'changes' : 'result');
    }
    previousStatus.current = status;
  }, [status, changesRun]);

  const running = run?.record.status === 'running' && run.record.tenant === tenant.id;
  const assessmentAction = actions.find((a) => a.assessment === true && a.risk === 'read') ?? null;

  const title =
    view.kind === 'all' ? 'Alle acties' : view.kind === 'favorites' ? 'Favorieten' : view.kind === 'product' ? view.product : '';

  // Results only show where they belong: next to the actions and in the run history, once there is a run.
  const actionView = view.kind === 'all' || view.kind === 'favorites' || view.kind === 'product';
  const showResult = run !== null && (actionView || view.kind === 'history');

  const rootStyle = { '--tenant': safeColor(tenant.accentColor) } as CSSProperties;

  return (
    <div className="flex h-full flex-col" style={rootStyle}>
      <div className="h-[3px] shrink-0 bg-(--tenant)" aria-hidden="true" />
      <TopBar
        session={session}
        tenants={tenants}
        tenant={tenant}
        testing={testingId === tenant.id}
        signIn={signIn}
        onSelectTenant={selectTenant}
        onManageTenants={() => setView({ kind: 'tenants' })}
        onSignIn={() => {
          // Sign-in progress and errors are shown in tenant management.
          setView({ kind: 'tenants' });
          signIn.signIn(tenant.id);
        }}
        onOpenSearch={() => setPaletteOpen(true)}
      />
      <CommandPalette
        open={paletteOpen}
        onClose={() => setPaletteOpen(false)}
        actions={actions}
        tenants={tenants}
        activeTenantId={tenant.id}
        onSelectAction={showAction}
        onSelectTenant={selectTenant}
        onSelectView={setView}
      />

      <div className="flex min-h-0 flex-1">
        <Sidebar
          view={view}
          onChange={setView}
          counts={counts}
          totalCount={actions.length}
          favoriteCount={favorites.filter((id) => actions.some((a) => a.id === id)).length}
          isHybrid={tenant.isHybrid}
          tenantCount={tenants.length}
        />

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
              onManage={() => setView({ kind: 'tenants' })}
            />
          </main>
        ) : view.kind === 'home' ? (
          <main className="enter-children flex min-w-0 flex-1">
            <Home
              tenant={tenant}
              actions={actions}
              favorites={favorites}
              refreshKey={runs.finishedCount}
              signIn={signIn}
              onSignIn={() => {
                setView({ kind: 'tenants' });
                signIn.signIn(tenant.id);
              }}
              onView={setView}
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
              onOpenAction={(actionId, values) => {
                const action = actions.find((a) => a.id === actionId);
                if (!action) return;
                showAction(action);
                setPrefill({ actionId: action.id, values, nonce: Date.now() });
              }}
              onSignIn={() => {
                setView({ kind: 'tenants' });
                signIn.signIn(tenant.id);
              }}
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
                />
              ) : view.kind === 'audit' ? (
                <AuditLog tenants={tenants} activeTenant={tenant} actions={actions} refreshKey={runs.finishedCount} />
              ) : view.kind === 'assessments' ? (
                <AssessmentView
                  tenant={tenant}
                  refreshKey={runs.finishedCount}
                  onNewAssessment={assessmentAction ? () => showAction(assessmentAction) : null}
                />
              ) : (
                <div className="flex min-w-0 flex-1 flex-col">
                  {actionErrors.length > 0 && view.kind === 'all' && (
                    <div
                      role="status"
                      className="mx-5 mt-3 flex items-start gap-2 rounded-md border border-risk-change/40 bg-risk-change/8 px-3 py-2 text-xs text-fg-2"
                    >
                      <TriangleAlert className="mt-px size-4 shrink-0 text-risk-change" aria-hidden="true" />
                      <span>
                        {actionErrors.length === 1 ? '1 actie is' : `${actionErrors.length} acties zijn`} overgeslagen:{' '}
                        {actionErrors.map((e) => `${e.id} (${e.problems.join(' ')})`).join('; ')}
                      </span>
                    </div>
                  )}
                  <ActionList
                    ref={searchRef}
                    title={title}
                    actions={filtered}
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
              )}

              {/* The details of an action only sit next to the action list. */}
              {actionView && (
                <>
                  <Splitter
                    orientation="vertical"
                    label="Breedte van het detailpaneel aanpassen"
                    onDragStart={() => {
                      dragStart.current.width = detailWidth;
                    }}
                    onDrag={(dx) => setDetailWidth(clamp(dragStart.current.width - dx, 320, 720))}
                  />
                  <ActionDetail
                    action={selected}
                    tenant={tenant}
                    width={detailWidth}
                    running={running}
                    blockedReason={selectedBlocked ? notHybridReason : undefined}
                    signIn={signIn}
                    prefill={prefill}
                    currentRun={run?.record ?? null}
                    onRun={runAction}
                  />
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
                onDrag={(_dx, dy) => setResultHeight(clamp(dragStart.current.height - dy, 140, Math.round(window.innerHeight * 0.75)))}
                onDoubleClick={() => setResultCollapsed(true)}
              />
            )}
            {showResult && (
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
              />
            )}
          </main>
        )}
      </div>
    </div>
  );
}
