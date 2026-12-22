import { useState, type ReactNode } from 'react';
import {
  Building2,
  ClipboardCheck,
  FolderOpen,
  History,
  House,
  LayoutDashboard,
  LayoutGrid,
  Package,
  PanelLeftClose,
  PanelLeftOpen,
  Search,
  ScrollText,
  Star,
  UserCog,
  UserSearch,
  Workflow,
  Wrench,
  type LucideIcon,
} from 'lucide-react';
import type { ConnectionTestRun, RunRecord, SessionInfo, Tenant, View } from '../types';
import { useFeature } from '../lib/features';
import { PRODUCTS } from '../lib/products';
import { useLocalStorage } from '../lib/useLocalStorage';
import { useMediaQuery } from '../lib/useMediaQuery';
import type { SignInControl } from '../lib/useSignIn';
import { cx } from '../lib/util';
import { ConnectionPill } from './ConnectionPill';
import { Logo, Wordmark } from './Logo';
import { RunsIndicator } from './RunsIndicator';
import { TenantSwitcher } from './TenantSwitcher';
import { buttonClass, kbdClass } from './ui';
import { UpdateNotice } from './UpdateNotice';
import { UserMenu } from './UserMenu';

interface Props {
  view: View;
  onChange: (view: View) => void;
  onHome: () => void;
  /** Actions per product: products without actions are left out. */
  counts: Record<string, number>;
  session: SessionInfo;
  tenants: Tenant[];
  tenant: Tenant;
  signIn: SignInControl;
  testing: boolean;
  onSelectTenant: (id: string) => void;
  onTest: () => Promise<ConnectionTestRun>;
  onOpenSearch: () => void;
  /** Changes when this page starts or finishes a run. */
  runsKey: string;
  onOpenRun: (run: RunRecord) => void;
}

/** Products that have a screen of their own elsewhere in the navigation. */
const OWN_PLACE = new Set(['Assessment', 'Workflows']);

function sameView(a: View, b: View): boolean {
  if (a.kind !== b.kind) {
    return false;
  }
  return a.kind !== 'product' || (b.kind === 'product' && a.product === b.product);
}

const isBoolean = (value: unknown): value is boolean => typeof value === 'boolean';

/**
 * The frame of the app: everything that holds for every screen. From top to bottom: the brand and the
 * account, the tenant you work in with its connection, search, the screens, and what is running now.
 */
export function Sidebar({
  view,
  onChange,
  onHome,
  counts,
  session,
  tenants,
  tenant,
  signIn,
  testing,
  onSelectTenant,
  onTest,
  onOpenSearch,
  runsKey,
  onOpenRun,
}: Props) {
  const [savedCollapsed, setSavedCollapsed] = useLocalStorage('jorshell.sidebarCollapsed', false, isBoolean);
  // On narrow windows the sidebar starts collapsed to give the work area room; expanding there is not remembered.
  const narrow = useMediaQuery('(max-width: 1100px)');
  const [expandedWhileNarrow, setExpandedWhileNarrow] = useState(false);
  const collapsed = narrow ? !expandedWhileNarrow : savedCollapsed;
  const toggleCollapsed = () => {
    if (narrow) setExpandedWhileNarrow((value) => !value);
    else setSavedCollapsed((value) => !value);
  };

  const item = (target: View, label: string, Icon: LucideIcon, count?: number) => {
    const active = sameView(view, target);
    return (
      <li key={label}>
        <button
          type="button"
          aria-current={active ? 'page' : undefined}
          aria-label={collapsed ? label : undefined}
          onClick={() => onChange(target)}
          // Collapsed, the label is a tooltip on the right (components/Tooltip.tsx).
          data-tip={collapsed ? label : undefined}
          data-tip-side="right"
          className={cx(
            'group flex h-7.5 w-full items-center rounded-md text-dense transition-colors duration-(--duration-fast)',
            collapsed ? 'justify-center' : 'gap-2.5 px-2.5',
            active ? 'bg-raised-2 font-medium text-fg' : 'text-fg-3 hover:bg-raised hover:text-fg',
          )}
        >
          <Icon
            className={cx('size-4 shrink-0', active ? 'text-accent' : 'text-subtle group-hover:text-fg-3')}
            strokeWidth={1.75}
            aria-hidden="true"
          />
          {!collapsed && <span className="flex-1 truncate text-left">{label}</span>}
          {!collapsed && count !== undefined && (
            // Hidden from screen readers: the name of the item stays the same as before.
            <span aria-hidden="true" className="text-meta text-subtle tabular-nums">
              {count}
            </span>
          )}
        </button>
      </li>
    );
  };

  const section = (label: string, children: ReactNode) => (
    <div className="mt-3 first:mt-0">
      {collapsed ? (
        <div className="mx-2 mb-3 border-t border-line" aria-hidden="true" />
      ) : (
        <div className="px-2.5 pb-1 text-meta text-subtle">{label}</div>
      )}
      <ul className="space-y-px" aria-label={label}>
        {children}
      </ul>
    </div>
  );

  // Products without actions are left out; on-prem AD only shows on hybrid tenants.
  const products = PRODUCTS.filter(
    (product) => !OWN_PLACE.has(product.name) && (counts[product.name] ?? 0) > 0 && (product.hybridOnly !== true || tenant.isHybrid),
  );
  const toggleLabel = collapsed ? 'Zijbalk uitklappen' : 'Zijbalk inklappen';
  // Workspaces behind feature flags: with both off the navigation is exactly as before.
  const toolbox = useFeature('toolbox');
  const cases = useFeature('cases');

  return (
    // z-30: the menus of the sidebar open over the sheet beside it.
    <aside
      className={cx(
        'relative z-30 flex shrink-0 flex-col transition-[width] duration-(--duration-base) motion-reduce:transition-none',
        collapsed ? 'w-14' : 'w-60',
      )}
    >
      <div className={cx('flex shrink-0 items-center px-2 pt-2', collapsed ? 'flex-col gap-1' : 'h-12 justify-between')}>
        <button
          type="button"
          onClick={onHome}
          aria-label="JorShell, naar Start"
          data-tip={`JorShell ${session.version}`}
          data-tip-side={collapsed ? 'right' : 'bottom'}
          className="flex h-9 min-w-0 items-center gap-2.5 rounded-md px-2 transition-colors hover:bg-raised"
        >
          {/* data-intro-logo: where the logo of the opening lands (components/Intro.tsx). */}
          <Logo className="size-6" data-intro-logo />
          {!collapsed && <Wordmark />}
        </button>
        <UserMenu
          session={session}
          place={collapsed ? 'top-0 left-full ml-3 origin-top-left' : 'top-full right-0 mt-1.5 origin-top-right'}
        />
      </div>

      <div className="shrink-0 space-y-2 px-2 pt-2 pb-3">
        {/* The tenant and its connection belong together: everything on the sheet is about this one. */}
        <div className="rounded-xl border border-line bg-card p-0.5">
          <TenantSwitcher
            tenants={tenants}
            active={tenant}
            signIn={signIn}
            collapsed={collapsed}
            onSelect={onSelectTenant}
            onManage={() => onChange({ kind: 'tenants' })}
          />
          <div className="mx-2 my-0.5 border-t border-line-subtle" aria-hidden="true" />
          <ConnectionPill
            tenant={tenant}
            signIn={signIn}
            testing={testing}
            collapsed={collapsed}
            onTest={onTest}
            onManage={() => onChange({ kind: 'tenants' })}
          />
        </div>
        <button
          type="button"
          onClick={onOpenSearch}
          aria-label="Zoek acties, gebruikers en groepen (Ctrl+K)"
          aria-keyshortcuts="Control+K"
          data-tip="Zoek acties, gebruikers, groepen en schermen (Ctrl+K)"
          data-tip-side="right"
          className={cx(
            'flex h-8 w-full items-center rounded-md border border-line text-dense text-muted transition-colors hover:border-line-strong hover:bg-raised hover:text-fg-2',
            collapsed ? 'justify-center' : 'gap-2.5 pr-1.5 pl-2.5',
          )}
        >
          <Search className="size-4 shrink-0" strokeWidth={1.75} aria-hidden="true" />
          {!collapsed && (
            <>
              <span className="flex-1 text-left">Zoeken</span>
              <kbd className={kbdClass}>Ctrl K</kbd>
            </>
          )}
        </button>
      </div>

      <nav aria-label="Navigatie" className="relative flex min-h-0 flex-1 flex-col">
        <div className="scroll-fade flex-1 overflow-x-hidden overflow-y-auto px-2 pb-4">
          {section(
            'Overzicht',
            <>
              {item({ kind: 'home' }, 'Start', House)}
              {tenants.length > 1 && item({ kind: 'portfolio' }, 'Alle tenants', LayoutDashboard)}
            </>,
          )}
          {(toolbox || cases) &&
            section(
              'Werkruimtes',
              <>
                {toolbox && item({ kind: 'toolbox' }, 'Toolbox', Wrench)}
                {cases && item({ kind: 'cases' }, 'Dossiers', FolderOpen)}
              </>,
            )}
          {section(
            'Werken',
            <>
              {item({ kind: 'user' }, 'Gebruiker 360°', UserSearch)}
              {(counts.Workflows ?? 0) > 0 && item({ kind: 'dossiers' }, 'On- en offboarding', Workflow)}
              {item({ kind: 'all' }, 'Alle acties', LayoutGrid)}
              {item({ kind: 'favorites' }, 'Favorieten', Star)}
            </>,
          )}
          {products.length > 0 &&
            section(
              'Onderdelen',
              products.map((product) => item({ kind: 'product', product: product.name }, product.name, product.icon, counts[product.name])),
            )}
          {section(
            'Bibliotheek',
            <>
              {item({ kind: 'assessments' }, 'Assessments', ClipboardCheck)}
              {item({ kind: 'packages' }, 'Pakketten', Package)}
              {item({ kind: 'roletemplates' }, 'Functieprofielen', UserCog)}
              {item({ kind: 'tenants' }, 'Tenantbeheer', Building2)}
            </>,
          )}
          {section(
            'Logboek',
            <>
              {item({ kind: 'history' }, 'Run-historie', History)}
              {item({ kind: 'audit' }, 'Auditlog', ScrollText)}
            </>,
          )}
        </div>

        <div className={cx('flex h-11 shrink-0 items-center', collapsed ? 'justify-center px-2' : 'justify-between pr-2 pl-4.5')}>
          {!collapsed && <span className="truncate text-meta text-subtle tabular-nums">v{session.version}</span>}
          <button
            type="button"
            onClick={toggleCollapsed}
            aria-label={toggleLabel}
            data-tip={toggleLabel}
            data-tip-side={collapsed ? 'right' : 'top'}
            className={buttonClass.icon}
          >
            {collapsed ? <PanelLeftOpen className="size-4" aria-hidden="true" /> : <PanelLeftClose className="size-4" aria-hidden="true" />}
          </button>
        </div>
      </nav>

      {/* At the bottom, so a run that starts or ends does not move the menu under the pointer. */}
      <div className="shrink-0 space-y-px px-2 pb-2 empty:hidden">
        <RunsIndicator refreshKey={runsKey} collapsed={collapsed} onOpen={onOpenRun} />
        <UpdateNotice place="bottom-0 left-full ml-3 origin-bottom-left" collapsed={collapsed} />
      </div>
    </aside>
  );
}
