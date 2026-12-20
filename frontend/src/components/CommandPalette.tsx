import { useEffect, useId, useMemo, useRef, useState, type KeyboardEvent } from 'react';
import {
  Building2,
  ClipboardCheck,
  CornerDownLeft,
  LoaderCircle,
  History,
  House,
  LayoutGrid,
  ScrollText,
  Search,
  SearchX,
  Star,
  UserCog,
  Workflow,
  UserRound,
  UserSearch,
  Users,
  LayoutDashboard,
  Package,
  type LucideIcon,
} from 'lucide-react';
import { api } from '../api';
import type { ActionManifest, DirectoryItem, Risk, Tenant, View } from '../types';
import { PRODUCTS } from '../lib/products';
import { cx, safeColor } from '../lib/util';
import { RiskBadge } from './Badges';
import { kbdClass } from './ui';

interface Props {
  open: boolean;
  onClose: () => void;
  actions: ActionManifest[];
  tenants: Tenant[];
  activeTenant: Tenant;
  /** Users and groups are searched in the active tenant, which needs a sign-in (or an app registration). */
  canSearchDirectory: boolean;
  onSelectAction: (action: ActionManifest) => void;
  onSelectTenant: (id: string) => void;
  onSelectView: (view: View) => void;
  onSelectUser: (upn: string) => void;
  onSelectGroup: (groupId: string) => void;
}

type Group = 'Gebruikers' | 'Groepen' | 'Acties' | 'Tenants' | 'Ga naar';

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

const GROUPS: Group[] = ['Gebruikers', 'Groepen', 'Acties', 'Tenants', 'Ga naar'];
/** Users and groups found in the tenant, each. */
const DIRECTORY_LIMIT = 5;
const LIMIT = 40;

/** Ctrl+K: one search box for actions, users and groups of the active tenant, tenants and screens. */
export function CommandPalette({
  open,
  onClose,
  actions,
  tenants,
  activeTenant,
  canSearchDirectory,
  onSelectAction,
  onSelectTenant,
  onSelectView,
  onSelectUser,
  onSelectGroup,
}: Props) {
  const activeTenantId = activeTenant.id;
  const [query, setQuery] = useState('');
  const [directory, setDirectory] = useState<{ query: string; items: DirectoryItem[]; error: string | null } | null>(null);
  const [active, setActive] = useState(0);
  const inputRef = useRef<HTMLInputElement>(null);
  const listRef = useRef<HTMLUListElement>(null);
  const listId = useId();
  // Where focus was before the palette opened: it goes back there when the palette is dismissed.
  const returnFocus = useRef<HTMLElement | null>(null);

  useEffect(() => {
    if (open) {
      returnFocus.current = document.activeElement instanceof HTMLElement ? document.activeElement : null;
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
      icon: PRODUCTS.find((product) => product.name === action.product)?.icon ?? LayoutGrid,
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
      { view: { kind: 'dossiers' }, label: 'On- en offboarding', icon: Workflow },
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

  const needle = query.trim();
  const directoryWanted = canSearchDirectory && needle.length >= 2;
  useEffect(() => {
    if (!open || !directoryWanted) return;
    let cancelled = false;
    const timer = window.setTimeout(() => {
      Promise.all([api.searchDirectory(activeTenantId, 'user', needle), api.searchDirectory(activeTenantId, 'group', needle)])
        .then(([users, groups]) => {
          if (!cancelled)
            setDirectory({ query: needle, items: [...users.slice(0, DIRECTORY_LIMIT), ...groups.slice(0, DIRECTORY_LIMIT)], error: null });
        })
        .catch((error: unknown) => {
          if (!cancelled) setDirectory({ query: needle, items: [], error: error instanceof Error ? error.message : 'Zoeken is mislukt.' });
        });
    }, 250);
    return () => {
      cancelled = true;
      window.clearTimeout(timer);
    };
  }, [open, directoryWanted, needle, activeTenantId]);
  const found = directoryWanted && directory?.query === needle ? directory : null;
  const searching = directoryWanted && !found;

  const items = useMemo(() => {
    const words = query.trim().toLowerCase().split(/\s+/).filter(Boolean);
    const matches = words.length === 0 ? all : all.filter((item) => words.every((w) => item.search.toLowerCase().includes(w)));
    // The tenant already searched these: they are not filtered again.
    const people: Item[] = (found?.items ?? []).map((entry) => ({
      key: `${entry.kind}:${entry.id}`,
      group: entry.kind === 'user' ? 'Gebruikers' : 'Groepen',
      label: entry.displayName,
      hint: entry.secondary ?? (entry.kind === 'user' ? entry.value : 'Groep'),
      search: '',
      icon: entry.kind === 'user' ? UserRound : Users,
      run: () => (entry.kind === 'user' ? onSelectUser(entry.value) : onSelectGroup(entry.value)),
    }));
    // Keep the group order, and at most LIMIT items in total.
    return GROUPS.flatMap((group) => [...people, ...matches].filter((item) => item.group === group)).slice(0, LIMIT);
  }, [all, query, found, onSelectUser, onSelectGroup]);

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

  // Closed without a choice: back to where you were. After a choice the new screen decides focus.
  const dismiss = () => {
    onClose();
    returnFocus.current?.focus();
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
        dismiss();
        break;
    }
  };

  let index = -1;
  return (
    // oxlint-disable-next-line jsx-a11y/no-static-element-interactions -- klik op de achtergrond sluit; Escape doet hetzelfde
    <div
      className="reveal fixed inset-0 z-50 flex items-start justify-center bg-well/70 px-4 pt-[12vh] backdrop-blur-[2px]"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) dismiss();
      }}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label="Opdrachtpalet"
        className="pop-in flex max-h-[76vh] w-full max-w-[640px] flex-col overflow-hidden rounded-3xl border border-line bg-card shadow-(--shadow-pop)"
      >
        <div className="flex shrink-0 items-center gap-3 border-b border-line px-4">
          {searching ? (
            <LoaderCircle className="size-4 shrink-0 animate-spin text-accent" aria-hidden="true" />
          ) : (
            <Search className="size-4 shrink-0 text-subtle" aria-hidden="true" />
          )}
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
            placeholder="Zoek een actie, gebruiker, groep of scherm…"
            className="h-13 min-w-0 flex-1 bg-transparent text-sm text-fg placeholder:text-subtle focus:outline-none"
          />
        </div>

        <ul ref={listRef} id={listId} role="listbox" aria-label="Resultaten" className="min-h-0 flex-1 overflow-y-auto py-1.5">
          {items.length === 0 && !searching && (
            <li className="flex flex-col items-center px-4 py-8 text-center">
              <SearchX className="size-5 text-subtle" aria-hidden="true" />
              <p className="mt-2 text-dense font-medium text-fg-2">Geen resultaten voor “{needle}”</p>
              <p className="mt-0.5 text-xs text-muted">Zoek op de naam of omschrijving van een actie, een scherm of een tenant.</p>
            </li>
          )}
          {GROUPS.map((group) => {
            const inGroup = items.filter((item) => item.group === group);
            if (inGroup.length === 0) return null;
            return (
              <li key={group} role="presentation">
                <div className="eyebrow px-4 pt-2.5 pb-1">{group}</div>
                <ul role="presentation">
                  {inGroup.map((item) => {
                    index++;
                    const current = index;
                    const Icon = item.icon;
                    return (
                      // oxlint-disable-next-line jsx-a11y/click-events-have-key-events -- het zoekveld bedient de lijst met de pijltjes en Enter (aria-activedescendant)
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
                          current === active && 'bg-raised',
                        )}
                      >
                        {item.color ? (
                          <span className="size-2.5 shrink-0 rounded-full" style={{ backgroundColor: item.color }} aria-hidden="true" />
                        ) : Icon ? (
                          <Icon className={cx('size-4 shrink-0', current === active ? 'text-accent' : 'text-muted')} aria-hidden="true" />
                        ) : null}
                        <span className="min-w-0 flex-1">
                          <span className="block truncate text-dense text-fg">{item.label}</span>
                          <span className="block truncate text-meta text-subtle">{item.hint}</span>
                        </span>
                        {item.badge && <span className="text-meta text-muted">{item.badge}</span>}
                        {item.risk && <RiskBadge risk={item.risk} />}
                        {current === active && <CornerDownLeft className="size-3.5 shrink-0 text-subtle" aria-hidden="true" />}
                      </li>
                    );
                  })}
                </ul>
              </li>
            );
          })}
          {searching && (
            <li className="flex items-center gap-2 px-4 py-2 text-xs text-muted">
              <LoaderCircle className="size-3.5 animate-spin" aria-hidden="true" />
              Gebruikers en groepen zoeken in {activeTenant.displayName}…
            </li>
          )}
          {found?.error && <li className="px-4 py-2 text-xs text-risk-destructive">Gebruikers en groepen: {found.error}</li>}
          {!canSearchDirectory && needle.length >= 2 && (
            <li className="px-4 py-2 text-xs text-muted">
              Meld je aan bij {activeTenant.displayName} om ook gebruikers en groepen te zoeken.
            </li>
          )}
        </ul>

        <div className="flex shrink-0 items-center gap-4 border-t border-line px-4 py-2 text-meta text-subtle">
          <span className="min-w-0 flex-1 truncate">Gebruikers en groepen in {activeTenant.displayName}</span>
          <span className="flex items-center gap-1.5">
            <kbd className={kbdClass}>↑</kbd>
            <kbd className={kbdClass}>↓</kbd>
            kiezen
          </span>
          <span className="flex items-center gap-1.5">
            <kbd className={kbdClass}>↵</kbd>
            openen
          </span>
          <span className="flex items-center gap-1.5">
            <kbd className={kbdClass}>Esc</kbd>
            sluiten
          </span>
        </div>
      </div>
    </div>
  );
}
