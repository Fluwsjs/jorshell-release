import { useEffect, useId, useMemo, useRef, useState, type KeyboardEvent } from 'react';
import {
  Building2,
  ClipboardCheck,
  CornerDownLeft,
  History,
  House,
  LayoutGrid,
  ScrollText,
  Search,
  Star,
  UserCog,
  UserSearch,
  LayoutDashboard,
  Package,
  type LucideIcon,
} from 'lucide-react';
import type { ActionManifest, Risk, Tenant, View } from '../types';
import { PRODUCTS } from '../lib/products';
import { cx, safeColor } from '../lib/util';
import { RiskBadge } from './Badges';

interface Props {
  open: boolean;
  onClose: () => void;
  actions: ActionManifest[];
  tenants: Tenant[];
  activeTenantId: string;
  onSelectAction: (action: ActionManifest) => void;
  onSelectTenant: (id: string) => void;
  onSelectView: (view: View) => void;
}

type Group = 'Acties' | 'Tenants' | 'Ga naar';

interface Item {
  key: string;
  group: Group;
  label: string;
  hint: string;
  search: string;
  icon?: LucideIcon;
  color?: string;
  risk?: Risk;
  badge?: string;
  run: () => void;
}

const GROUPS: Group[] = ['Acties', 'Tenants', 'Ga naar'];
const LIMIT = 40;

/** Ctrl+K: one search box for actions, tenants and screens. */
export function CommandPalette({ open, onClose, actions, tenants, activeTenantId, onSelectAction, onSelectTenant, onSelectView }: Props) {
  const [query, setQuery] = useState('');
  const [active, setActive] = useState(0);
  const inputRef = useRef<HTMLInputElement>(null);
  const listRef = useRef<HTMLUListElement>(null);
  const listId = useId();

  useEffect(() => {
    if (open) {
      setQuery('');
      setActive(0);
      window.setTimeout(() => inputRef.current?.focus(), 0);
    }
  }, [open]);

  const all = useMemo<Item[]>(() => {
    const items: Item[] = actions.map((action) => ({
      key: `action:${action.id}`,
      group: 'Acties',
      label: action.name,
      hint: `${action.product} · ${action.category}`,
      search: `${action.name} ${action.description} ${action.id} ${action.product} ${action.category}`,
      risk: action.risk,
      run: () => onSelectAction(action),
    }));
    for (const tenant of tenants) {
      items.push({
        key: `tenant:${tenant.id}`,
        group: 'Tenants',
        label: tenant.displayName,
        hint: tenant.primaryDomain,
        search: `tenant wissel ${tenant.displayName} ${tenant.primaryDomain} ${tenant.id}`,
        color: safeColor(tenant.accentColor),
        badge: tenant.id === activeTenantId ? 'actief' : undefined,
        run: () => onSelectTenant(tenant.id),
      });
    }
    const views: { view: View; label: string; icon: LucideIcon }[] = [
      { view: { kind: 'home' }, label: 'Start', icon: House },
      { view: { kind: 'portfolio' }, label: 'Alle tenants', icon: LayoutDashboard },
      { view: { kind: 'user' }, label: 'Gebruiker 360°', icon: UserSearch },
      { view: { kind: 'all' }, label: 'Alle acties', icon: LayoutGrid },
      { view: { kind: 'favorites' }, label: 'Favorieten', icon: Star },
      ...PRODUCTS.map((p) => ({ view: { kind: 'product', product: p.name } as View, label: p.name, icon: p.icon })),
      { view: { kind: 'assessments' }, label: 'Assessments', icon: ClipboardCheck },
      { view: { kind: 'roletemplates' }, label: 'Functieprofielen', icon: UserCog },
      { view: { kind: 'packages' }, label: 'Pakketten', icon: Package },
      { view: { kind: 'history' }, label: 'Run-historie', icon: History },
      { view: { kind: 'audit' }, label: 'Auditlog', icon: ScrollText },
      { view: { kind: 'tenants' }, label: 'Tenants beheren', icon: Building2 },
    ];
    for (const { view, label, icon } of views) {
      items.push({
        key: `view:${label}`,
        group: 'Ga naar',
        label,
        hint: 'Scherm',
        search: `ga naar ${label}`,
        icon,
        run: () => onSelectView(view),
      });
    }
    return items;
  }, [actions, tenants, activeTenantId, onSelectAction, onSelectTenant, onSelectView]);

  const items = useMemo(() => {
    const words = query.trim().toLowerCase().split(/\s+/).filter(Boolean);
    const matches = words.length === 0 ? all : all.filter((item) => words.every((w) => item.search.toLowerCase().includes(w)));
    // Keep the group order, and at most LIMIT items in total.
    return GROUPS.flatMap((group) => matches.filter((item) => item.group === group)).slice(0, LIMIT);
  }, [all, query]);

  useEffect(() => setActive(0), [query]);

  useEffect(() => {
    listRef.current?.querySelector<HTMLElement>(`[data-index="${active}"]`)?.scrollIntoView({ block: 'nearest' });
  }, [active]);

  if (!open) {
    return null;
  }

  const choose = (item: Item | undefined) => {
    if (!item) return;
    onClose();
    item.run();
  };

  const onKeyDown = (event: KeyboardEvent<HTMLInputElement>) => {
    switch (event.key) {
      case 'ArrowDown':
        event.preventDefault();
        setActive((i) => (items.length === 0 ? 0 : (i + 1) % items.length));
        break;
      case 'ArrowUp':
        event.preventDefault();
        setActive((i) => (items.length === 0 ? 0 : (i - 1 + items.length) % items.length));
        break;
      case 'Home':
        event.preventDefault();
        setActive(0);
        break;
      case 'End':
        event.preventDefault();
        setActive(Math.max(0, items.length - 1));
        break;
      case 'Enter':
        event.preventDefault();
        choose(items[active]);
        break;
      case 'Escape':
        event.preventDefault();
        onClose();
        break;
    }
  };

  let index = -1;
  return (
    <div
      className="fixed inset-0 z-50 flex items-start justify-center bg-well/70 px-4 pt-[14vh] backdrop-blur-[2px]"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) onClose();
      }}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label="Opdrachtpalet"
        className="w-full max-w-xl overflow-hidden rounded-xl border border-line bg-canvas shadow-2xl shadow-black/50"
      >
        <div className="flex items-center gap-2.5 border-b border-line/70 px-4">
          <Search className="size-4 shrink-0 text-subtle" aria-hidden="true" />
          <input
            ref={inputRef}
            type="text"
            role="combobox"
            aria-expanded="true"
            aria-controls={listId}
            aria-activedescendant={items[active] ? `${listId}-${active}` : undefined}
            aria-autocomplete="list"
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            onKeyDown={onKeyDown}
            placeholder="Zoek een actie, tenant of scherm…"
            className="h-12 min-w-0 flex-1 bg-transparent text-sm text-fg placeholder:text-subtle focus:outline-none"
          />
          <kbd className="rounded border border-line bg-raised px-1.5 text-[11px] text-muted">Esc</kbd>
        </div>

        <ul ref={listRef} id={listId} role="listbox" aria-label="Resultaten" className="max-h-[52vh] overflow-y-auto py-1.5">
          {items.length === 0 && <li className="px-4 py-6 text-center text-sm text-muted">Niets gevonden.</li>}
          {GROUPS.map((group) => {
            const inGroup = items.filter((item) => item.group === group);
            if (inGroup.length === 0) return null;
            return (
              <li key={group} role="presentation">
                <div className="px-4 pt-2 pb-1 text-[11px] font-semibold tracking-wider text-subtle uppercase">{group}</div>
                <ul role="presentation">
                  {inGroup.map((item) => {
                    index++;
                    const current = index;
                    const Icon = item.icon;
                    return (
                      <li
                        key={item.key}
                        id={`${listId}-${current}`}
                        data-index={current}
                        role="option"
                        aria-selected={current === active}
                        onMouseMove={() => setActive(current)}
                        onClick={() => choose(item)}
                        className={cx(
                          'mx-1.5 flex cursor-pointer items-center gap-3 rounded-md px-2.5 py-1.5',
                          current === active ? 'bg-raised-2' : '',
                        )}
                      >
                        {item.color ? (
                          <span className="size-2.5 shrink-0 rounded-full" style={{ backgroundColor: item.color }} aria-hidden="true" />
                        ) : Icon ? (
                          <Icon className="size-4 shrink-0 text-muted" aria-hidden="true" />
                        ) : null}
                        <span className="min-w-0 flex-1">
                          <span className="block truncate text-[13px] text-fg">{item.label}</span>
                          <span className="block truncate text-[11px] text-subtle">{item.hint}</span>
                        </span>
                        {item.badge && <span className="text-[11px] text-muted">{item.badge}</span>}
                        {item.risk && <RiskBadge risk={item.risk} />}
                        {current === active && <CornerDownLeft className="size-3.5 shrink-0 text-subtle" aria-hidden="true" />}
                      </li>
                    );
                  })}
                </ul>
              </li>
            );
          })}
        </ul>
      </div>
    </div>
  );
}
