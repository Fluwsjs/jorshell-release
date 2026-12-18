import { forwardRef, useState, type KeyboardEvent } from 'react';
import { Search, SearchX, Star, X } from 'lucide-react';
import { Banner, IconTile, PageContainer, PageHeader, buttonClass, segmentClass, segmentedClass } from './ui';
import { actionIcon, productInfo } from '../lib/products';
import type { ActionManifest, Risk } from '../types';
import { cx } from '../lib/util';
import { RiskBadge } from './Badges';
import { EmptyState } from './EmptyState';

export type RiskFilter = Risk | 'all';

interface Props {
  title: string;
  actions: ActionManifest[];
  /** Actions in this view before the search and the risk filter. */
  total: number;
  /** Per risk filter: how many actions match the search, so each option says what it leaves. */
  riskCounts: Record<RiskFilter, number>;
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

const RISK_FILTERS: { value: RiskFilter; label: string; dot?: string }[] = [
  { value: 'all', label: 'Alles' },
  { value: 'read', label: 'Lezen' },
  { value: 'change', label: 'Wijzigen', dot: 'bg-risk-change' },
  { value: 'destructive', label: 'Destructief', dot: 'bg-risk-destructive' },
];

export const ActionList = forwardRef<HTMLInputElement, Props>(function ActionList(props, searchRef) {
  const {
    title,
    actions,
    total,
    riskCounts,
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
  const filtering = search.trim() !== '' || riskFilter !== 'all';

  const onSearchKey = (event: KeyboardEvent<HTMLInputElement>) => {
    if (event.key === 'Escape') {
      onSearchChange('');
    }
    if (event.key === 'Enter' && actions.length > 0 && !disabledReason) {
      onSelect(actions[0].id);
    }
  };

  return (
    <section aria-label="Acties" className="@container flex min-h-0 min-w-0 flex-1 flex-col">
      <PageHeader
        title={title}
        description={
          <span aria-live="polite">
            {actions.length === total ? total : `${actions.length} van ${total}`} {total === 1 ? 'actie' : 'acties'}
          </span>
        }
        actions={
          <>
            <div role="radiogroup" aria-label="Filter op risico" className={cx(segmentedClass, 'h-9')}>
              {RISK_FILTERS.map((filter) => {
                const active = riskFilter === filter.value;
                return (
                  <button
                    key={filter.value}
                    type="button"
                    role="radio"
                    aria-checked={active}
                    onClick={() => onRiskFilterChange(filter.value)}
                    className={segmentClass(active)}
                  >
                    {filter.dot && <span className={cx('size-1.5 rounded-full', filter.dot)} aria-hidden="true" />}
                    {filter.label}
                    <span className={cx('text-micro tabular-nums', active ? 'text-fg-3' : 'text-subtle')}>{riskCounts[filter.value]}</span>
                  </button>
                );
              })}
            </div>

            <div className="relative w-72 max-w-full">
              <Search className="pointer-events-none absolute top-1/2 left-3 size-4 -translate-y-1/2 text-subtle" aria-hidden="true" />
              <input
                ref={searchRef}
                type="search"
                value={search}
                onChange={(event) => onSearchChange(event.target.value)}
                onKeyDown={onSearchKey}
                placeholder="Zoek acties…"
                aria-label="Zoek acties"
                className="h-9 w-full rounded-lg border border-line-input bg-panel pr-8 pl-9 text-body text-fg placeholder:text-subtle focus:border-accent/70 focus:ring-2 focus:ring-accent/20 focus:outline-none [&::-webkit-search-cancel-button]:hidden"
              />
              {search && (
                <button
                  type="button"
                  onClick={() => onSearchChange('')}
                  aria-label="Zoekterm wissen"
                  className="absolute top-1/2 right-1.5 -translate-y-1/2 rounded-sm p-1 text-subtle hover:text-fg-2"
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
          <EmptyState
            icon={SearchX}
            title="Geen acties gevonden"
            action={
              filtering && (
                <button
                  type="button"
                  className={buttonClass.secondary}
                  onClick={() => {
                    onSearchChange('');
                    onRiskFilterChange('all');
                  }}
                >
                  Filters wissen
                </button>
              )
            }
          >
            {emptyHint}
          </EmptyState>
        ) : (
          [...groups.entries()].map(([group, items]) => {
            const GroupIcon = groupBy === 'product' ? productInfo(group)?.icon : undefined;
            return (
              <div key={group}>
                <div className="sticky top-0 z-10 flex items-center gap-2 bg-canvas/95 px-2.5 pt-5 pb-2 backdrop-blur">
                  {GroupIcon && <IconTile icon={GroupIcon} size="sm" />}
                  <span className="text-xs font-semibold text-fg-2">{group}</span>
                  <span className="rounded-md bg-raised px-1.5 text-micro font-medium text-subtle tabular-nums">{items.length}</span>
                </div>
                <ul className="space-y-px">
                  {items.map((action) => (
                    <ActionRow
                      key={action.id}
                      action={action}
                      selected={action.id === selectedId}
                      compact={selectedId !== null}
                      showCategory={groupBy === 'product'}
                      favorite={favorites.includes(action.id)}
                      disabled={Boolean(disabledReason)}
                      onSelect={() => onSelect(action.id)}
                      onToggleFavorite={() => onToggleFavorite(action.id)}
                    />
                  ))}
                </ul>
              </div>
            );
          })
        )}
      </div>
    </section>
  );
});

/** Reading is blue, changing amber, destructive red: the same colors as the risk badge. */
const RISK_TILE = { read: 'accent', change: 'warn', destructive: 'bad' } as const;

interface RowProps {
  action: ActionManifest;
  selected: boolean;
  favorite: boolean;
  disabled: boolean;
  onSelect: () => void;
  onToggleFavorite: () => void;
  /** An action is open: its description stands in the detail panel, so the list keeps one line per action. */
  compact: boolean;
  /** Grouped by product: the category is not in the group header, so the row shows it. */
  showCategory: boolean;
}

function ActionRow({ action, selected, compact, showCategory, favorite, disabled, onSelect, onToggleFavorite }: RowProps) {
  // Counts clicks on the star, so only a click (not opening the list) makes it bounce.
  const [starClicks, setStarClicks] = useState(0);
  return (
    <li
      className={cx(
        'group relative flex items-center gap-1 rounded-lg pr-3 pl-1.5 transition duration-150',
        compact ? 'py-1.5' : 'py-2',
        selected ? 'bg-linear-to-r from-accent/14 to-accent/3 ring-1 ring-accent/25 ring-inset' : 'hover:bg-white/[0.03]',
        disabled && 'opacity-50',
      )}
    >
      {selected && (
        <span
          className="absolute inset-y-2 left-0 w-[3px] rounded-r bg-accent shadow-[0_0_10px_1px_var(--color-accent)]"
          aria-hidden="true"
        />
      )}
      <button
        type="button"
        onClick={() => {
          setStarClicks((count) => count + 1);
          onToggleFavorite();
        }}
        aria-pressed={favorite}
        aria-label={favorite ? `${action.name} uit favorieten halen` : `${action.name} aan favorieten toevoegen`}
        className={cx(
          'rounded-md p-1.5 transition',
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
        <IconTile icon={actionIcon(action)} tone={RISK_TILE[action.risk]} size={compact ? 'sm' : 'md'} />
        <span className="min-w-0 flex-1">
          <span className="block truncate text-body font-medium text-fg">{action.name}</span>
          {!compact && <span className="mt-0.5 block truncate text-xs text-muted">{action.description}</span>}
        </span>
        {showCategory && !compact && (
          <span className="hidden w-36 shrink-0 truncate text-xs text-subtle @3xl:block">{action.category}</span>
        )}
        <span className="flex w-24 shrink-0 justify-end">
          <RiskBadge risk={action.risk} />
        </span>
      </button>
    </li>
  );
}
