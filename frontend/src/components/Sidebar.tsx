import { useState, type KeyboardEvent, type ReactNode, type SyntheticEvent } from 'react';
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
  ScrollText,
  Star,
  UserCog,
  UserSearch,
  Workflow,
  Wrench,
  type LucideIcon,
} from 'lucide-react';
import type { View } from '../types';
import { useFeature } from '../lib/features';
import { PRODUCTS } from '../lib/products';
import { useLocalStorage } from '../lib/useLocalStorage';
import { useMediaQuery } from '../lib/useMediaQuery';
import { cx } from '../lib/util';
import { buttonClass } from './ui';

interface Props {
  view: View;
  onChange: (view: View) => void;
  /** Actions per product: products without actions are left out. */
  counts: Record<string, number>;
  isHybrid: boolean;
  tenantCount: number;
  version: string;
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

type Tip = { label: string; top: number; left: number };

export function Sidebar({ view, onChange, counts, isHybrid, tenantCount, version }: Props) {
  const [savedCollapsed, setSavedCollapsed] = useLocalStorage('jorshell.sidebarCollapsed', false, isBoolean);
  // On narrow windows the sidebar starts collapsed to give the work area room; expanding there is not remembered.
  const narrow = useMediaQuery('(max-width: 1100px)');
  const [expandedWhileNarrow, setExpandedWhileNarrow] = useState(false);
  const collapsed = narrow ? !expandedWhileNarrow : savedCollapsed;
  const toggleCollapsed = () => {
    setTip(null);
    if (narrow) setExpandedWhileNarrow((value) => !value);
    else setSavedCollapsed((value) => !value);
  };

  // Collapsed, every icon gets a tooltip on hover and on keyboard focus. It is fixed to the
  // window because the scrolling list would clip anything that sticks out of the sidebar.
  const [tip, setTip] = useState<Tip | null>(null);
  const tipProps = (label: string) => {
    const show = (event: SyntheticEvent<HTMLElement>) => {
      if (!collapsed) return;
      const rect = event.currentTarget.getBoundingClientRect();
      setTip({ label, top: rect.top + rect.height / 2, left: rect.right + 8 });
    };
    const hide = () => setTip(null);
    return {
      onMouseEnter: show,
      onFocus: show,
      onMouseLeave: hide,
      onBlur: hide,
      onKeyDown: (event: KeyboardEvent) => event.key === 'Escape' && hide(),
    };
  };

  const item = (target: View, label: string, Icon: LucideIcon) => {
    const active = sameView(view, target);
    return (
      <li key={label}>
        <button
          type="button"
          aria-current={active ? 'page' : undefined}
          aria-label={collapsed ? label : undefined}
          onClick={() => onChange(target)}
          {...tipProps(label)}
          className={cx(
            'group relative flex h-8.5 w-full items-center gap-2.5 rounded-lg text-body transition-colors duration-150',
            collapsed ? 'justify-center px-0' : 'px-2.5',
            // The marker sits on the edge of the sidebar (the list has 12 px, collapsed 8 px, padding).
            active
              ? cx(
                  'nav-active bg-accent/12 font-medium text-fg ring-1 ring-accent/20 ring-inset before:absolute before:inset-y-1.5 before:w-[3px] before:rounded-r-full before:bg-accent',
                  collapsed ? 'before:-left-2' : 'before:-left-3',
                )
              : 'text-fg-3 hover:bg-raised hover:text-fg',
          )}
        >
          <Icon
            className={cx('size-4 shrink-0 transition-colors duration-150', active ? 'text-accent' : 'text-muted group-hover:text-fg-3')}
            strokeWidth={1.75}
            aria-hidden="true"
          />
          {!collapsed && <span className="flex-1 truncate text-left">{label}</span>}
        </button>
      </li>
    );
  };

  const section = (label: string, children: ReactNode) => (
    <div className="mt-5 first:mt-0">
      {collapsed ? (
        <div className="mx-2 mb-2 border-t border-line-subtle" aria-hidden="true" />
      ) : (
        <div className="eyebrow px-2.5 pb-2">{label}</div>
      )}
      <ul className="space-y-0.5" aria-label={label}>
        {children}
      </ul>
    </div>
  );

  // Products without actions are left out; on-prem AD only shows on hybrid tenants.
  const products = PRODUCTS.filter(
    (product) => !OWN_PLACE.has(product.name) && (counts[product.name] ?? 0) > 0 && (product.hybridOnly !== true || isHybrid),
  );
  const toggleLabel = collapsed ? 'Zijbalk uitklappen' : 'Zijbalk inklappen';
  // Workspaces behind feature flags: with both off the navigation is exactly as before.
  const toolbox = useFeature('toolbox');
  const cases = useFeature('cases');

  return (
    <nav
      aria-label="Navigatie"
      className={cx(
        'flex shrink-0 flex-col border-r border-line bg-panel transition-[width] duration-150 motion-reduce:transition-none',
        collapsed ? 'w-14' : 'w-56',
      )}
    >
      <div
        className={cx('scroll-fade flex-1 overflow-x-hidden overflow-y-auto py-4', collapsed ? 'px-2' : 'px-3')}
        onScroll={() => setTip(null)}
      >
        {section(
          'Overzicht',
          <>
            {item({ kind: 'home' }, 'Start', House)}
            {tenantCount > 1 && item({ kind: 'portfolio' }, 'Alle tenants', LayoutDashboard)}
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
            products.map((product) => item({ kind: 'product', product: product.name }, product.name, product.icon)),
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

      <div className={cx('flex items-center border-t border-line py-2', collapsed ? 'justify-center px-2' : 'justify-between pr-3 pl-5')}>
        {!collapsed && <span className="truncate font-mono text-meta text-subtle">v{version}</span>}
        <button
          type="button"
          onClick={toggleCollapsed}
          aria-label={toggleLabel}
          {...tipProps(toggleLabel)}
          title={collapsed ? undefined : toggleLabel}
          className={buttonClass.icon}
        >
          {collapsed ? <PanelLeftOpen className="size-4" aria-hidden="true" /> : <PanelLeftClose className="size-4" aria-hidden="true" />}
        </button>
      </div>

      {collapsed && tip && (
        <span
          role="tooltip"
          className="reveal pointer-events-none fixed z-50 -translate-y-1/2 rounded-md border border-line bg-raised-2 px-2 py-1 text-xs whitespace-nowrap text-fg shadow-(--shadow-pop)"
          style={{ top: tip.top, left: tip.left }}
        >
          {tip.label}
        </span>
      )}
    </nav>
  );
}
