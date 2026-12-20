import { useEffect, useLayoutEffect, useRef, useState, type KeyboardEvent, type ReactNode, type RefObject } from 'react';
import { createPortal } from 'react-dom';
import { LoaderCircle, Search, User, Users, X } from 'lucide-react';
import { api } from '../api';
import type { DirectoryItem, DirectoryKind } from '../types';
import { cx } from '../lib/util';

const MIN_CHARS = 2;
const DEBOUNCE_MS = 250;
const GUID = /^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$/i;

interface SearchState {
  status: 'idle' | 'loading' | 'done' | 'error';
  items: DirectoryItem[];
  error?: string;
}

/** Searches the tenant while the user types: after a short pause, and only for the latest text. */
function useDirectorySearch(tenantId: string, kind: DirectoryKind, text: string, enabled: boolean): SearchState {
  const [state, setState] = useState<SearchState>({
    status: 'idle',
    items: [],
  });
  const query = text.trim();
  const active = enabled && query.length >= MIN_CHARS;

  useEffect(() => {
    if (!active) {
      setState({ status: 'idle', items: [] });
      return;
    }
    let cancelled = false;
    setState((current) => ({ status: 'loading', items: current.items }));
    const timer = window.setTimeout(() => {
      api.searchDirectory(tenantId, kind, query).then(
        (items) => {
          if (!cancelled) setState({ status: 'done', items });
        },
        (error: unknown) => {
          if (!cancelled)
            setState({
              status: 'error',
              items: [],
              error: error instanceof Error ? error.message : String(error),
            });
        },
      );
    }, DEBOUNCE_MS);
    return () => {
      cancelled = true;
      window.clearTimeout(timer);
    };
  }, [tenantId, kind, query, active]);

  return state;
}

/** Shows the part of the name that matches the start of a word in the query color. */
function highlight(name: string, query: string): ReactNode {
  const q = query.trim().toLowerCase();
  const lower = name.toLowerCase();
  let index = lower.startsWith(q) ? 0 : lower.indexOf(` ${q}`);
  if (index > 0) index += 1;
  if (!q || index < 0) return name;
  return (
    <>
      {name.slice(0, index)}
      <span className="text-accent">{name.slice(index, index + q.length)}</span>
      {name.slice(index + q.length)}
    </>
  );
}

function Tags({ tags }: { tags: string[] }) {
  return (
    <>
      {tags.map((tag) => (
        <span
          key={tag}
          className={cx(
            'shrink-0 rounded-sm border px-1 py-px text-micro leading-tight',
            tag === 'Uitgeschakeld' || tag === 'Dynamisch' || tag === 'On-prem AD'
              ? 'border-risk-change/40 text-risk-change'
              : 'border-line-strong text-muted',
          )}
        >
          {tag}
        </span>
      ))}
    </>
  );
}

interface Placement {
  left: number;
  width: number;
  top?: number;
  bottom?: number;
  maxHeight: number;
}

/** Below the field, or above it when there is clearly more room there. */
function placement(rect: DOMRect): Placement {
  const below = window.innerHeight - rect.bottom - 12;
  const above = rect.top - 12;
  if (below < 220 && above > below) {
    return {
      left: rect.left,
      width: rect.width,
      bottom: window.innerHeight - rect.top + 4,
      maxHeight: Math.min(340, above),
    };
  }
  return {
    left: rect.left,
    width: rect.width,
    top: rect.bottom + 4,
    maxHeight: Math.min(340, below),
  };
}

interface SearchBoxProps {
  id: string;
  tenantId: string;
  kind: DirectoryKind;
  text: string;
  onTextChange: (text: string) => void;
  onSelect: (item: DirectoryItem) => void;
  /** Why an item cannot be chosen here, or null when it can. */
  disabledReason?: (item: DirectoryItem) => string | null;
  placeholder: string;
  inputClassName: string;
  icon: 'user' | 'group' | 'search';
  ariaLabel?: string;
  describedBy?: string;
  invalid?: boolean;
  inputRef?: RefObject<HTMLInputElement | null>;
}

/** A text field with a live list of users or groups from the tenant (combobox pattern). */
function DirectorySearchBox({
  id,
  tenantId,
  kind,
  text,
  onTextChange,
  onSelect,
  disabledReason,
  placeholder,
  inputClassName,
  icon,
  ariaLabel,
  describedBy,
  invalid,
  inputRef,
}: SearchBoxProps) {
  const [focused, setFocused] = useState(false);
  const [dismissed, setDismissed] = useState(false);
  const [active, setActive] = useState(-1);
  const search = useDirectorySearch(tenantId, kind, text, focused);
  const listId = `${id}-list`;
  const open = focused && !dismissed && text.trim().length >= MIN_CHARS;
  const reasons = search.items.map((item) => disabledReason?.(item) ?? null);
  const firstEnabled = reasons.findIndex((reason) => reason === null);
  const activeIndex = active >= 0 && active < search.items.length && reasons[active] === null ? active : firstEnabled;
  const optionId = (index: number) => `${id}-option-${index}`;
  const anchorRef = useRef<HTMLDivElement>(null);
  const [place, setPlace] = useState<Placement | null>(null);

  // The list floats over the page (the form panel is often low): below the field, or above it
  // when there is little room below. It follows the field when the form or window scrolls.
  useLayoutEffect(() => {
    if (!open) return;
    const update = () => {
      const rect = anchorRef.current?.getBoundingClientRect();
      if (rect) setPlace(placement(rect));
    };
    update();
    window.addEventListener('resize', update);
    window.addEventListener('scroll', update, true);
    return () => {
      window.removeEventListener('resize', update);
      window.removeEventListener('scroll', update, true);
    };
  }, [open]);

  useEffect(() => {
    if (open && activeIndex >= 0) {
      document.getElementById(`${id}-option-${activeIndex}`)?.scrollIntoView({ block: 'nearest' });
    }
  }, [open, activeIndex, id]);

  const choose = (index: number) => {
    const item = search.items[index];
    if (!item || reasons[index] !== null) return;
    setDismissed(true);
    setActive(-1);
    onSelect(item);
  };

  const move = (step: 1 | -1) => {
    const count = search.items.length;
    if (count === 0) return;
    let index = activeIndex;
    for (let i = 0; i < count; i += 1) {
      index = (index + step + count) % count;
      if (reasons[index] === null) {
        setActive(index);
        return;
      }
    }
  };

  const onKeyDown = (event: KeyboardEvent<HTMLInputElement>) => {
    if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
      event.preventDefault();
      if (!open) {
        setDismissed(false);
        return;
      }
      move(event.key === 'ArrowDown' ? 1 : -1);
    } else if (event.key === 'Enter' && open) {
      // Choosing from the list must not submit the form.
      event.preventDefault();
      if (activeIndex >= 0) choose(activeIndex);
    } else if (event.key === 'Escape' && open) {
      event.preventDefault();
      event.stopPropagation();
      setDismissed(true);
    }
  };

  const Icon = icon === 'user' ? User : icon === 'group' ? Users : Search;
  const full = search.items.length >= 15;

  return (
    <div>
      <div ref={anchorRef} className="relative">
        <Icon className="pointer-events-none absolute top-1/2 left-2.5 size-4 -translate-y-1/2 text-subtle" aria-hidden="true" />
        <input
          ref={inputRef}
          id={id}
          type="text"
          role="combobox"
          aria-label={ariaLabel}
          aria-expanded={open}
          aria-controls={listId}
          aria-autocomplete="list"
          aria-activedescendant={open && activeIndex >= 0 ? optionId(activeIndex) : undefined}
          aria-invalid={invalid ? true : undefined}
          aria-describedby={describedBy}
          autoComplete="off"
          spellCheck={false}
          value={text}
          placeholder={placeholder}
          onChange={(event) => {
            setDismissed(false);
            setActive(-1);
            onTextChange(event.target.value);
          }}
          onFocus={() => setFocused(true)}
          onBlur={() => setFocused(false)}
          onKeyDown={onKeyDown}
          className={cx(inputClassName, 'h-9 pr-8 pl-8')}
        />
        {open && search.status === 'loading' && (
          <LoaderCircle className="absolute top-1/2 right-2.5 size-4 -translate-y-1/2 animate-spin text-subtle" aria-hidden="true" />
        )}
      </div>
      {open &&
        place &&
        createPortal(
          // oxlint-disable-next-line jsx-a11y/no-static-element-interactions -- vangt alleen mousedown af zodat het invoerveld de focus houdt
          <div
            style={{
              position: 'fixed',
              left: place.left,
              width: place.width,
              top: place.top,
              bottom: place.bottom,
              maxHeight: place.maxHeight,
            }}
            // mousedown would blur the input and close the list before a click lands
            onMouseDown={(event) => event.preventDefault()}
            className="pop-in z-50 flex flex-col overflow-hidden rounded-xl border border-line bg-card shadow-pop"
          >
            <ul
              id={listId}
              role="listbox"
              aria-label={kind === 'user' ? 'Gevonden gebruikers' : 'Gevonden groepen'}
              className="min-h-0 flex-1 overflow-y-auto py-1"
            >
              {search.items.map((item, index) => {
                const reason = reasons[index];
                return (
                  // oxlint-disable-next-line jsx-a11y/click-events-have-key-events -- het invoerveld bedient de lijst met de pijltjes en Enter (aria-activedescendant)
                  <li
                    key={item.id}
                    id={optionId(index)}
                    role="option"
                    aria-selected={index === activeIndex}
                    aria-disabled={reason !== null}
                    onMouseEnter={() => reason === null && setActive(index)}
                    onClick={() => choose(index)}
                    className={cx(
                      'px-3 py-1.5',
                      reason === null ? 'cursor-pointer' : 'cursor-not-allowed opacity-60',
                      index === activeIndex && 'bg-raised-2',
                    )}
                  >
                    <div className="flex min-w-0 items-center gap-1.5">
                      <span className="truncate text-sm text-fg">{highlight(item.displayName, text)}</span>
                      <Tags tags={item.tags} />
                    </div>
                    {item.secondary && <div className="truncate font-mono text-meta text-subtle">{item.secondary}</div>}
                    {reason && <div className="text-meta text-risk-change">{reason}</div>}
                  </li>
                );
              })}
            </ul>
            {search.status === 'loading' && search.items.length === 0 && <p className="px-3 py-2 text-xs text-muted">Zoeken…</p>}
            {search.status === 'done' && search.items.length === 0 && (
              <p className="px-3 py-2 text-xs text-muted">Niets gevonden voor “{text.trim()}”.</p>
            )}
            {search.status === 'error' && <p className="px-3 py-2 text-xs text-risk-destructive">{search.error}</p>}
            {search.status === 'done' && full && (
              <p className="border-t border-line-subtle px-3 py-1.5 text-meta text-subtle">
                De eerste 15 treffers; typ verder om te verfijnen.
              </p>
            )}
          </div>,
          document.body,
        )}
    </div>
  );
}

interface PickerProps {
  id: string;
  tenantId: string;
  kind: DirectoryKind;
  value: string;
  onChange: (value: string) => void;
  /** Groups whose members JorShell cannot change are shown but cannot be chosen. */
  requireEditableMembers?: boolean;
  placeholder: string;
  inputClassName: string;
  describedBy?: string;
  invalid?: boolean;
}

/**
 * One user or group. A choice from the list puts its UPN (user) or object ID (group) in the
 * field and shows the name; typing a value yourself keeps working.
 */
export function DirectoryPicker({
  id,
  tenantId,
  kind,
  value,
  onChange,
  requireEditableMembers,
  placeholder,
  inputClassName,
  describedBy,
  invalid,
}: PickerProps) {
  const [selected, setSelected] = useState<DirectoryItem | null>(null);
  const [text, setText] = useState(value);
  const inputRef = useRef<HTMLInputElement>(null);
  const focusInput = useRef(false);
  const current = selected && selected.value === value ? selected : null;

  // A value from "Opnieuw" (for a group: an object ID) is shown by name when the tenant knows it.
  useEffect(() => {
    const start = value.trim();
    if (start.length < MIN_CHARS || (kind === 'group' && !GUID.test(start))) return;
    let cancelled = false;
    api.searchDirectory(tenantId, kind, start).then(
      (items) => {
        const hit = items.find((item) => item.value.toLowerCase() === start.toLowerCase());
        if (hit && !cancelled) setSelected(hit);
      },
      () => undefined,
    );
    return () => {
      cancelled = true;
    };
    // Only for the value the form opened with: the form remounts for another tenant or prefill.
  }, []);

  useEffect(() => {
    if (!current && focusInput.current) {
      focusInput.current = false;
      inputRef.current?.focus();
    }
  }, [current]);

  if (current) {
    const Icon = kind === 'user' ? User : Users;
    return (
      <div
        role="group"
        aria-labelledby={`${id}-label`}
        aria-describedby={describedBy}
        className="flex h-9 min-w-0 items-center gap-2 rounded-md border border-line bg-canvas pr-1 pl-2.5"
      >
        <Icon className="size-4 shrink-0 text-subtle" aria-hidden="true" />
        <span className="max-w-[65%] shrink-0 truncate text-sm text-fg" data-tip={current.displayName}>
          {current.displayName}
        </span>
        {current.secondary && (
          <span className="min-w-0 truncate font-mono text-meta text-subtle" data-tip={current.secondary}>
            {current.secondary}
          </span>
        )}
        <Tags tags={current.tags} />
        <button
          type="button"
          onClick={() => {
            focusInput.current = true;
            setSelected(null);
            setText('');
            onChange('');
          }}
          aria-label={`${current.displayName} wissen en opnieuw zoeken`}
          data-tip="Wissen en opnieuw zoeken"
          className="ml-auto grid size-7 shrink-0 place-items-center rounded-sm text-muted transition hover:bg-raised-2 hover:text-fg"
        >
          <X className="size-4" aria-hidden="true" />
        </button>
      </div>
    );
  }

  return (
    <DirectorySearchBox
      id={id}
      tenantId={tenantId}
      kind={kind}
      text={text}
      onTextChange={(next) => {
        setText(next);
        onChange(next);
      }}
      onSelect={(item) => {
        setSelected(item);
        setText(item.displayName);
        onChange(item.value);
      }}
      disabledReason={requireEditableMembers ? (item) => (item.membersEditable === false ? item.reason : null) : undefined}
      placeholder={placeholder}
      inputClassName={inputClassName}
      icon={kind === 'user' ? 'user' : 'group'}
      describedBy={describedBy}
      invalid={invalid}
      inputRef={inputRef}
    />
  );
}

/** The entries of a user list: one per line, or separated by commas or semicolons. */
export function userListEntries(value: string): string[] {
  return value
    .split(/[\r\n,;]+/)
    .map((entry) => entry.trim())
    .filter((entry) => entry !== '');
}

interface UserListProps {
  id: string;
  tenantId: string;
  label: string;
  value: string;
  onChange: (value: string) => void;
  placeholder?: string;
  inputClassName: string;
  describedBy?: string;
  invalid?: boolean;
}

/** A list of users (one UPN per line) with a search above it: each choice is added as a line. */
export function UserListField({ id, tenantId, label, value, onChange, placeholder, inputClassName, describedBy, invalid }: UserListProps) {
  const [text, setText] = useState('');
  const entries = userListEntries(value);
  const listed = new Set(entries.map((entry) => entry.toLowerCase()));

  return (
    <div className="space-y-2">
      <DirectorySearchBox
        id={`${id}-search`}
        tenantId={tenantId}
        kind="user"
        text={text}
        onTextChange={setText}
        onSelect={(item) => {
          const kept = value.replace(/\s+$/, '');
          onChange(kept === '' ? item.value : `${kept}\n${item.value}`);
          setText('');
        }}
        disabledReason={(item) =>
          listed.has(item.value.toLowerCase()) || listed.has(item.id.toLowerCase()) ? 'Staat al in de lijst.' : null
        }
        placeholder="Zoek een gebruiker om toe te voegen"
        inputClassName={inputClassName}
        icon="search"
        ariaLabel={`Gebruiker zoeken voor ${label}`}
      />
      <textarea
        id={id}
        rows={4}
        aria-invalid={invalid ? true : undefined}
        aria-describedby={describedBy}
        spellCheck={false}
        placeholder={placeholder}
        value={value}
        onChange={(event) => onChange(event.target.value)}
        className={cx(inputClassName, 'resize-y py-2 font-mono text-body')}
      />
      <p className="text-right text-meta text-subtle" aria-live="polite">
        {entries.length === 1 ? '1 gebruiker' : `${entries.length} gebruikers`}
      </p>
    </div>
  );
}
