import { useMemo, useState } from 'react';
import { ArrowDown, ArrowUp, ArrowUpDown } from 'lucide-react';
import type { Row } from '../types';
import { cx } from '../lib/util';
import { StatusPill, statusTone, tableClass } from './Table';

interface Props {
  columns: string[];
  rows: Row[];
  filter: string;
  /** Rows rendered at most; the rest stays available for filtering, sorting and export. */
  maxRows?: number;
  /** Makes user principal names clickable: opens Gebruiker 360°. */
  onOpenUser?: (upn: string) => void;
}

type Sort = { column: string; direction: 'asc' | 'desc' } | null;

/** Dates arrive as ISO 8601 UTC strings (see ConvertTo-JorRunValue). */
const ISO_DATE = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z$/;
const dateFormat = new Intl.DateTimeFormat('nl-NL', { dateStyle: 'short', timeStyle: 'short' });
const numberFormat = new Intl.NumberFormat('nl-NL', { maximumFractionDigits: 2 });
const collator = new Intl.Collator('nl-NL', { numeric: true, sensitivity: 'base' });
/** Addresses, UPNs and object ids read better in a monospace font. */
/** Columns whose e-mail-like values are users (UPN, User, Gebruiker, Owner, Manager...). */
const USER_COLUMN = /user|upn|gebruiker|owner|manager|member/i;
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const MONO = /^([^\s@]+@[^\s@]+\.[^\s@]+|[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12})$/i;

export function displayValue(value: unknown): string {
  if (value === null || value === undefined || value === '') {
    return '';
  }
  if (typeof value === 'boolean') {
    return value ? 'Ja' : 'Nee';
  }
  if (typeof value === 'number') {
    return numberFormat.format(value);
  }
  if (typeof value === 'string' && ISO_DATE.test(value)) {
    return dateFormat.format(new Date(value));
  }
  if (typeof value === 'object') {
    return JSON.stringify(value);
  }
  return String(value);
}

/** Sorts on the stored value: numbers as numbers, ISO dates in time order, empty cells last. */
function compareValues(a: unknown, b: unknown): number {
  const emptyA = a === null || a === undefined || a === '';
  const emptyB = b === null || b === undefined || b === '';
  if (emptyA || emptyB) {
    return emptyA === emptyB ? 0 : emptyA ? 1 : -1;
  }
  if (typeof a === 'number' && typeof b === 'number') {
    return a - b;
  }
  if (typeof a === 'boolean' && typeof b === 'boolean') {
    return Number(a) - Number(b);
  }
  return collator.compare(typeof a === 'string' ? a : JSON.stringify(a), typeof b === 'string' ? b : JSON.stringify(b));
}

export function DataTable({ columns, rows, filter, maxRows = 1000, onOpenUser }: Props) {
  const [sort, setSort] = useState<Sort>(null);

  const matching = useMemo(() => {
    const needle = filter.trim().toLowerCase();
    let result = needle ? rows.filter((row) => columns.some((column) => displayValue(row[column]).toLowerCase().includes(needle))) : rows;
    if (sort) {
      const factor = sort.direction === 'asc' ? 1 : -1;
      result = [...result].sort((a, b) => {
        const order = compareValues(a[sort.column], b[sort.column]);
        // Empty cells stay at the bottom in both directions.
        const aEmpty = a[sort.column] === null || a[sort.column] === undefined || a[sort.column] === '';
        const bEmpty = b[sort.column] === null || b[sort.column] === undefined || b[sort.column] === '';
        return aEmpty || bEmpty ? order : factor * order;
      });
    }
    return result;
  }, [rows, columns, filter, sort]);

  const visible = matching.length > maxRows ? matching.slice(0, maxRows) : matching;
  // A column of numbers aligns right, its header included.
  const numeric = useMemo(
    () =>
      new Set(
        columns.filter(
          (column) =>
            rows.some((row) => typeof row[column] === 'number') &&
            rows.every((row) => typeof row[column] === 'number' || row[column] == null || row[column] === ''),
        ),
      ),
    [rows, columns],
  );

  const toggleSort = (column: string) => {
    setSort((current) => {
      if (!current || current.column !== column) {
        return { column, direction: 'asc' };
      }
      return current.direction === 'asc' ? { column, direction: 'desc' } : null;
    });
  };

  return (
    <>
      <table className={tableClass.table}>
        <thead className={tableClass.thead}>
          <tr>
            {columns.map((column) => {
              const active = sort?.column === column;
              const Icon = !active ? ArrowUpDown : sort.direction === 'asc' ? ArrowUp : ArrowDown;
              return (
                <th
                  key={column}
                  scope="col"
                  aria-sort={active ? (sort.direction === 'asc' ? 'ascending' : 'descending') : 'none'}
                  className={cx(tableClass.th, 'py-0', numeric.has(column) && 'text-right')}
                >
                  <button
                    type="button"
                    onClick={() => toggleSort(column)}
                    className={cx(
                      'inline-flex h-8 items-center gap-1.5 transition-colors hover:text-fg',
                      numeric.has(column) && 'flex-row-reverse',
                    )}
                  >
                    {column}
                    <Icon className={cx('size-3', active ? 'text-accent' : 'text-subtle')} aria-hidden="true" />
                  </button>
                </th>
              );
            })}
          </tr>
        </thead>
        <tbody>
          {visible.map((row, index) => (
            <tr key={index} className={tableClass.row}>
              {columns.map((column) => {
                const value = row[column];
                const text = displayValue(value);
                return (
                  <td
                    key={column}
                    title={text.length > 60 ? text : undefined}
                    className={cx(
                      tableClass.td,
                      'max-w-[28rem] truncate whitespace-nowrap text-fg-2',
                      typeof value === 'number' && 'text-right font-mono text-[12px] tabular-nums',
                      typeof value === 'string' && MONO.test(value) && 'font-mono text-[12px]',
                    )}
                  >
                    {typeof value === 'boolean' ? (
                      <span
                        className={cx(
                          'rounded px-1.5 py-px text-[11px] font-medium',
                          value ? 'bg-risk-read/12 text-risk-read' : 'bg-line text-muted',
                        )}
                      >
                        {text}
                      </span>
                    ) : typeof value === 'string' && statusTone(column, text) ? (
                      <StatusPill tone={statusTone(column, text) ?? 'neutral'}>{text}</StatusPill>
                    ) : text === '' ? (
                      <span className="text-subtle">–</span>
                    ) : onOpenUser && typeof value === 'string' && USER_COLUMN.test(column) && EMAIL.test(value) ? (
                      <button
                        type="button"
                        onClick={() => onOpenUser(value)}
                        title="Openen in Gebruiker 360°"
                        className="text-left underline decoration-line-strong underline-offset-2 transition hover:text-accent hover:decoration-accent"
                      >
                        {text}
                      </button>
                    ) : (
                      text
                    )}
                  </td>
                );
              })}
            </tr>
          ))}
          {visible.length === 0 && (
            <tr>
              <td colSpan={Math.max(1, columns.length)} className="px-3 py-6 text-center text-xs text-subtle">
                Geen rijen die overeenkomen met het filter.
              </td>
            </tr>
          )}
        </tbody>
      </table>
      {matching.length > visible.length && (
        <p className="px-3 py-2.5 text-xs text-muted">
          De eerste {visible.length.toLocaleString('nl-NL')} van {matching.length.toLocaleString('nl-NL')} rijen worden getoond. Verfijn met
          het filter of exporteer voor alle rijen.
        </p>
      )}
    </>
  );
}
