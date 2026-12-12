import { forwardRef, useState, type KeyboardEvent } from 'react';
import { Search, SearchX, Star, X, LayoutGrid } from 'lucide-react';
import { Banner, PageContainer, PageHeader } from './ui';
import { productInfo } from '../lib/products';
import type { ActionManifest, Risk } from '../types';
import { cx } from '../lib/util';
import { RiskBadge } from './Badges';
import { EmptyState } from './EmptyState';

export type RiskFilter = Risk | 'all';

interface Props {
  title: string;
  actions: ActionManifest[];
  groupBy: 'category' | 'product';
  selectedId: string | null;
  onSelect: (id: string) => void;
  favorites: string[];
  onToggleFavorite: (id: string) => void;
  search: string;
  onSearchChange: (value: string) => void;
  riskFilter: RiskFilter;
  onRiskFilterChange: (value: RiskFilter) => void;
  disabledReason?: string;
  emptyHint: string;
}

const RISK_FILTERS: { value: RiskFilter; label: string }[] = [
  { value: 'all', label: 'Alles' },
  { value: 'read', label: 'Lezen' },
  { value: 'change', label: 'Wijzigen' },
  { value: 'destructive', label: 'Destructief' },
];

export const ActionList = forwardRef<HTMLInputElement, Props>(function ActionList(props, searchRef) {
  const {
    title,
    actions,
    groupBy,
    selectedId,
    onSelect,
    favorites,
    onToggleFavorite,
    search,
    onSearchChange,
    riskFilter,
    onRiskFilterChange,
    disabledReason,
    emptyHint,
  } = props;

  const groups = new Map<string, ActionManifest[]>();
  for (const action of actions) {
    const key = groupBy === 'category' ? action.category : action.product;
    groups.set(key, [...(groups.get(key) ?? []), action]);
  }

  const onSearchKey = (event: KeyboardEvent<HTMLInputElement>) => {
    if (event.key === 'Escape') {
      onSearchChange('');
    }
    if (event.key === 'Enter' && actions.length > 0 && !disabledReason) {
      onSelect(actions[0].id);
    }
  };

  return (
    <section aria-label="Acties" className="flex min-h-0 min-w-0 flex-1 flex-col">
      <PageHeader
        icon={productInfo(title)?.icon ?? LayoutGrid}
        title={title}
        description={
          <>
            {actions.length} {actions.length === 1 ? 'actie' : 'acties'}
          </>
        }
        actions={
          <>
            <div role="radiogroup" aria-label="Filter op risico" className="flex rounded-md border border-line bg-panel p-0.5">
              {RISK_FILTERS.map((filter) => (
                <button
                  key={filter.value}
                  type="button"
                  role="radio"
                  aria-checked={riskFilter === filter.value}
                  onClick={() => onRiskFilterChange(filter.value)}
                  className={cx(
                    'h-7 rounded px-2.5 text-xs transition',
                    riskFilter === filter.value ? 'bg-raised-2 font-medium text-fg' : 'text-muted hover:text-fg-2',
                  )}
                >
                  {filter.label}
                </button>
              ))}
            </div>

            <div className="relative w-64">
              <Search className="pointer-events-none absolute top-1/2 left-2.5 size-4 -translate-y-1/2 text-subtle" aria-hidden="true" />
              <input
                ref={searchRef}
                type="search"
                value={search}
                onChange={(event) => onSearchChange(event.target.value)}
                onKeyDown={onSearchKey}
                placeholder="Zoek op naam, omschrijving of id"
                aria-label="Zoek acties"
                className="h-8 w-full rounded-md border border-line-input bg-panel pr-8 pl-8 text-sm text-fg placeholder:text-subtle focus:border-accent/70 focus:ring-2 focus:ring-accent/20 focus:outline-none [&::-webkit-search-cancel-button]:hidden"
              />
              {search && (
                <button
                  type="button"
                  onClick={() => onSearchChange('')}
                  aria-label="Zoekterm wissen"
                  className="absolute top-1/2 right-1.5 -translate-y-1/2 rounded p-1 text-subtle hover:text-fg-2"
                >
                  <X className="size-3.5" aria-hidden="true" />
                </button>
              )}
            </div>
          </>
        }
      />

      {disabledReason && (
        <PageContainer className="pt-4">
          <Banner tone="info">{disabledReason}</Banner>
        </PageContainer>
      )}

      <div className="min-h-0 flex-1 overflow-y-auto px-3 pb-4">
        {actions.length === 0 ? (
          <EmptyState icon={SearchX} title="Geen acties gevonden">
            {emptyHint}
          </EmptyState>
        ) : (
          [...groups.entries()].map(([group, items]) => (
            <div key={group}>
              <div className="sticky top-0 z-10 bg-canvas/95 px-2 pt-4 pb-1.5 text-[11px] font-semibold tracking-wider text-subtle uppercase backdrop-blur">
                {group}
              </div>
              <ul className="space-y-px">
                {items.map((action) => (
                  <ActionRow
                    key={action.id}
                    action={action}
                    selected={action.id === selectedId}
                    compact={selectedId !== null}
                    favorite={favorites.includes(action.id)}
                    disabled={Boolean(disabledReason)}
                    onSelect={() => onSelect(action.id)}
                    onToggleFavorite={() => onToggleFavorite(action.id)}
                  />
                ))}
              </ul>
            </div>
          ))
        )}
      </div>
    </section>
  );
});

interface RowProps {
  action: ActionManifest;
  selected: boolean;
  favorite: boolean;
  disabled: boolean;
  onSelect: () => void;
  onToggleFavorite: () => void;
  /** An action is open: its description stands in the detail panel, so the list keeps one line per action. */
  compact: boolean;
}

function ActionRow({ action, selected, compact, favorite, disabled, onSelect, onToggleFavorite }: RowProps) {
  // Counts clicks on the star, so only a click (not opening the list) makes it bounce.
  const [starClicks, setStarClicks] = useState(0);
  return (
    <li
      className={cx(
        'group relative flex items-center gap-2 rounded-md py-1.5 pr-3 pl-1.5 transition',
        selected ? 'bg-raised ring-1 ring-line-strong ring-inset' : 'hover:bg-raised/55',
        disabled && 'opacity-50',
      )}
    >
      {selected && <span className="absolute top-2 bottom-2 left-0 w-[3px] rounded-r bg-accent" aria-hidden="true" />}
      <button
        type="button"
        onClick={() => {
          setStarClicks((count) => count + 1);
          onToggleFavorite();
        }}
        aria-pressed={favorite}
        aria-label={favorite ? `${action.name} uit favorieten halen` : `${action.name} aan favorieten toevoegen`}
        className={cx(
          'rounded p-1.5 transition',
          favorite ? 'text-accent' : 'text-subtle opacity-0 group-hover:opacity-100 focus-visible:opacity-100 hover:text-accent',
        )}
      >
        <Star key={starClicks} className={cx('size-4', favorite && 'fill-accent', starClicks > 0 && 'pop')} aria-hidden="true" />
      </button>
      <button
        type="button"
        onClick={onSelect}
        disabled={disabled}
        aria-current={selected ? 'true' : undefined}
        title={compact ? action.description : undefined}
        className="flex min-w-0 flex-1 items-center gap-3 text-left disabled:cursor-not-allowed"
      >
        <span className="min-w-0 flex-1">
          <span className="block truncate text-[13px] font-medium text-fg">{action.name}</span>
          {!compact && <span className="block truncate text-xs text-muted">{action.description}</span>}
        </span>
        <RiskBadge risk={action.risk} />
      </button>
    </li>
  );
}
