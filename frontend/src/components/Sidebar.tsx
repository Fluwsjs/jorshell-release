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
import { Logo } from './Logo';
import { buttonClass } from './ui';

interface Props {
  view: View;
  onChange: (view: View) => void;
  onHome: () => void;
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

export function Sidebar({ view, onChange, onHome, counts, isHybrid, tenantCount, version }: Props) {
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
            'group relative flex h-9 w-full items-center gap-2.5 rounded-lg text-dense transition-colors duration-150',
            collapsed ? 'justify-center px-0' : 'pr-2 pl-1.5',
            // The marker sits on the edge of the sidebar (the list has 12 px padding).
            active
              ? cx(
                  'nav-active bg-accent/10 font-medium text-fg before:absolute before:inset-y-2 before:w-[3px] before:rounded-r-full before:bg-accent',
                  'before:-left-3',
                )
              : 'text-fg-3 hover:bg-raised hover:text-fg',
          )}
        >
          <span
            className={cx(
              'grid size-6.5 shrink-0 place-items-center rounded-md transition-colors duration-150',
              active ? 'text-accent' : 'text-subtle group-hover:text-fg-2',
            )}
          >
            <Icon className="size-4" strokeWidth={active ? 2 : 1.75} aria-hidden="true" />
          </span>
          {!collapsed && <span className="flex-1 truncate text-left">{label}</span>}
          {!collapsed && count !== undefined && (
            // Hidden from screen readers: the name of the item stays the same as before.
            <span
              aria-hidden="true"
              className={cx(
                'rounded-md px-1.5 text-micro font-medium tabular-nums',
                active ? 'bg-accent/20 text-accent' : 'bg-raised text-subtle',
              )}
            >
              {count}
            </span>
          )}
        </button>
      </li>
    );
  };

  const section = (label: string, children: ReactNode) => (
    <div className="mt-4 first:mt-0">
      {collapsed ? (
        <div className="mx-3 mb-3 border-t border-line" aria-hidden="true" />
      ) : (
        <div className="px-2 pb-1.5 text-micro font-medium tracking-[0.04em] text-subtle">{label}</div>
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
    <aside
      className={cx(
        'relative flex shrink-0 flex-col border-r border-line bg-panel transition-[width] duration-150 motion-reduce:transition-none',
        collapsed ? 'w-17' : 'w-60',
      )}
    >
      <div className={cx('relative flex h-14 shrink-0 items-center', collapsed ? 'justify-center px-2' : 'px-3')}>
        <button
          type="button"
          onClick={onHome}
          aria-label="JorShell, naar Start"
          data-tip={`JorShell ${version}`}
          className="flex h-10 min-w-0 items-center gap-3 rounded-xl px-1.5 transition hover:bg-raised"
        >
          {/* data-intro-logo: where the logo of the opening lands (components/Intro.tsx). */}
          <Logo className="size-8" data-intro-logo />
          {!collapsed && (
            <span className="min-w-0 text-left leading-tight">
              <span className="block text-[15px] font-semibold tracking-[-0.02em] text-fg">JorShell</span>
              <span className="block truncate text-micro text-subtle">Microsoft 365-beheer</span>
            </span>
          )}
        </button>
      </div>
      <nav aria-label="Navigatie" className="relative flex min-h-0 flex-1 flex-col">
        <div className="scroll-fade flex-1 overflow-x-hidden overflow-y-auto px-3 pt-3 pb-4">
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

        <div className={cx('flex items-center border-t border-line py-2.5', collapsed ? 'justify-center px-2' : 'justify-between px-3')}>
          {!collapsed && (
            <span className="flex min-w-0 items-center gap-2 rounded-md border border-line bg-raised/50 px-2 py-0.5 font-mono text-meta text-subtle">
              <span className="size-1.5 shrink-0 rounded-full bg-risk-read" aria-hidden="true" />
              <span className="truncate">v{version}</span>
            </span>
          )}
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
    </aside>
  );
}
