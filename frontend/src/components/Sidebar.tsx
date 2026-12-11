import { useState } from 'react';
import {
  Building2,
  ClipboardCheck,
  History,
  House,
  LayoutDashboard,
  LayoutGrid,
  Package,
  PanelLeftClose,
  PanelLeftOpen,
  ScrollText,
  Settings2,
  Star,
  UserCog,
  UserSearch,
  Workflow,
  type LucideIcon,
} from 'lucide-react';
import type { View } from '../types';
import { PRODUCTS } from '../lib/products';
import { useLocalStorage } from '../lib/useLocalStorage';
import { useMediaQuery } from '../lib/useMediaQuery';
import { cx } from '../lib/util';

interface Props {
  view: View;
  onChange: (view: View) => void;
  counts: Record<string, number>;
  totalCount: number;
  favoriteCount: number;
  isHybrid: boolean;
  tenantCount: number;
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

export function Sidebar({ view, onChange, counts, totalCount, favoriteCount, isHybrid, tenantCount }: Props) {
  const [savedCollapsed, setSavedCollapsed] = useLocalStorage('jorshell.sidebarCollapsed', false, isBoolean);
  // On narrow windows the sidebar starts collapsed to give the work area room; expanding there is not remembered.
  const narrow = useMediaQuery('(max-width: 1100px)');
  const [expandedWhileNarrow, setExpandedWhileNarrow] = useState(false);
  const collapsed = narrow ? !expandedWhileNarrow : savedCollapsed;
  const toggleCollapsed = () => (narrow ? setExpandedWhileNarrow((value) => !value) : setSavedCollapsed((value) => !value));

  const item = (target: View, label: string, Icon: LucideIcon, count?: number) => {
    const active = sameView(view, target);
    return (
      <li key={label}>
        <button
          type="button"
          aria-current={active ? 'page' : undefined}
          title={collapsed ? label : undefined}
          onClick={() => onChange(target)}
          className={cx(
            'group flex h-8 w-full items-center gap-2.5 rounded-md text-[13px] transition',
            collapsed ? 'justify-center px-0' : 'px-2.5',
            active ? 'bg-raised-2 font-medium text-fg' : 'text-fg-3 hover:bg-raised hover:text-fg',
          )}
        >
          <Icon className={cx('size-4 shrink-0', active ? 'text-accent' : 'text-muted group-hover:text-fg-3')} aria-hidden="true" />
          {!collapsed && (
            <>
              <span className="flex-1 truncate text-left">{label}</span>
              {count !== undefined && count > 0 && <span className="text-[11px] text-subtle tabular-nums">{count}</span>}
            </>
          )}
          {collapsed && <span className="sr-only">{label}</span>}
        </button>
      </li>
    );
  };

  const section = (label: string, children: React.ReactNode) => (
    <div className="mt-5 first:mt-0">
      {collapsed ? (
        <div className="mx-2 mb-2 border-t border-line" aria-hidden="true" />
      ) : (
        <div className="eyebrow px-2.5 pb-1.5">{label}</div>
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

  return (
    <nav
      aria-label="Navigatie"
      className={cx(
        'flex shrink-0 flex-col border-r border-line bg-panel transition-[width] duration-150 motion-reduce:transition-none',
        collapsed ? 'w-14' : 'w-56',
      )}
    >
      <div className={cx('flex-1 overflow-y-auto py-4', collapsed ? 'px-2' : 'px-3')}>
        {section(
          'Overzicht',
          <>
            {item({ kind: 'home' }, 'Start', House)}
            {tenantCount > 1 && item({ kind: 'portfolio' }, 'Alle tenants', LayoutDashboard, tenantCount)}
          </>,
        )}
        {section(
          'Werken',
          <>
            {item({ kind: 'user' }, 'Gebruiker 360°', UserSearch)}
            {(counts.Workflows ?? 0) > 0 &&
              item({ kind: 'product', product: 'Workflows' }, 'On- en offboarding', Workflow, counts.Workflows)}
            {item({ kind: 'all' }, 'Alle acties', LayoutGrid, totalCount)}
            {item({ kind: 'favorites' }, 'Favorieten', Star, favoriteCount)}
          </>,
        )}
        {section(
          'Acties per onderdeel',
          products.map((product) => item({ kind: 'product', product: product.name }, product.name, product.icon, counts[product.name])),
        )}
        {section(
          'Bibliotheek',
          <>
            {item({ kind: 'assessments' }, 'Assessments', ClipboardCheck)}
            {item({ kind: 'packages' }, 'Pakketten', Package)}
            {item({ kind: 'roletemplates' }, 'Functieprofielen', UserCog)}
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

      <div className={cx('border-t border-line py-2', collapsed ? 'px-2' : 'px-3')}>
        <ul className="space-y-0.5">
          {item({ kind: 'tenants' }, 'Tenantbeheer', collapsed ? Building2 : Settings2)}
          <li>
            <button
              type="button"
              onClick={toggleCollapsed}
              title={collapsed ? 'Zijbalk uitklappen' : undefined}
              className={cx(
                'flex h-8 w-full items-center gap-2.5 rounded-md text-[13px] text-muted transition hover:bg-raised hover:text-fg',
                collapsed ? 'justify-center' : 'px-2.5',
              )}
            >
              {collapsed ? (
                <PanelLeftOpen className="size-4" aria-hidden="true" />
              ) : (
                <PanelLeftClose className="size-4" aria-hidden="true" />
              )}
              {collapsed ? <span className="sr-only">Zijbalk uitklappen</span> : 'Zijbalk inklappen'}
            </button>
          </li>
        </ul>
      </div>
    </nav>
  );
}
