import {
  Building2,
  ClipboardCheck,
  History,
  House,
  LayoutGrid,
  Package,
  ScrollText,
  Star,
  UserCog,
  UserSearch,
  type LucideIcon,
} from 'lucide-react';
import type { View } from '../types';
import { PRODUCTS } from '../lib/products';
import { cx } from '../lib/util';

interface Props {
  view: View;
  onChange: (view: View) => void;
  counts: Record<string, number>;
  totalCount: number;
  favoriteCount: number;
  isHybrid: boolean;
}

function sameView(a: View, b: View): boolean {
  if (a.kind !== b.kind) {
    return false;
  }
  return a.kind !== 'product' || (b.kind === 'product' && a.product === b.product);
}

export function Sidebar({ view, onChange, counts, totalCount, favoriteCount, isHybrid }: Props) {
  const item = (target: View, label: string, Icon: LucideIcon, count?: number) => {
    const active = sameView(view, target);
    return (
      <li key={label}>
        <button
          type="button"
          aria-current={active ? 'page' : undefined}
          onClick={() => onChange(target)}
          className={cx(
            'flex h-7.5 w-full items-center gap-2.5 rounded-md px-2 text-[13px] transition',
            active ? 'bg-raised-2 font-medium text-fg' : 'text-fg-3 hover:bg-raised hover:text-fg',
          )}
        >
          <Icon className={cx('size-4 shrink-0', active ? 'text-fg' : 'text-muted')} aria-hidden="true" />
          <span className="flex-1 truncate text-left">{label}</span>
          {count !== undefined && count > 0 && <span className="font-mono text-[11px] text-subtle tabular-nums">{count}</span>}
        </button>
      </li>
    );
  };

  const sectionLabel = (text: string) => <div className="px-2 pt-5 pb-1 text-[11px] font-medium text-subtle">{text}</div>;

  // Products without actions are left out; on-prem AD only shows on hybrid tenants.
  const products = PRODUCTS.filter((product) => (counts[product.name] ?? 0) > 0 && (product.hybridOnly !== true || isHybrid));

  return (
    <nav aria-label="Navigatie" className="flex w-52 shrink-0 flex-col overflow-y-auto border-r border-line bg-panel px-2.5 py-3">
      <ul className="space-y-px">
        {item({ kind: 'home' }, 'Start', House)}
        {item({ kind: 'user' }, 'Gebruiker 360°', UserSearch)}
        {item({ kind: 'all' }, 'Alle acties', LayoutGrid, totalCount)}
        {item({ kind: 'favorites' }, 'Favorieten', Star, favoriteCount)}
      </ul>

      {sectionLabel('Acties per onderdeel')}
      <ul className="space-y-px">
        {products.map((product) => item({ kind: 'product', product: product.name }, product.name, product.icon, counts[product.name]))}
      </ul>

      {sectionLabel('Beheer')}
      <ul className="space-y-px">
        {item({ kind: 'assessments' }, 'Assessments', ClipboardCheck)}
        {item({ kind: 'roletemplates' }, 'Functieprofielen', UserCog)}
        {item({ kind: 'packages' }, 'Pakketten', Package)}
        {item({ kind: 'history' }, 'Run-historie', History)}
        {item({ kind: 'audit' }, 'Auditlog', ScrollText)}
        {item({ kind: 'tenants' }, 'Tenants', Building2)}
      </ul>
    </nav>
  );
}
