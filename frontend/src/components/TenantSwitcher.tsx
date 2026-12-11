import { useEffect, useRef, useState } from 'react';
import { Building2, Check, ChevronDown, Settings2 } from 'lucide-react';
import type { Tenant } from '../types';
import { cx, safeColor } from '../lib/util';
import { StatusDot } from './Badges';

interface Props {
  tenants: Tenant[];
  active: Tenant;
  onSelect: (id: string) => void;
  onManage: () => void;
}

export function TenantSwitcher({ tenants, active, onSelect, onManage }: Props) {
  const [open, setOpen] = useState(false);
  const rootRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!open) {
      return;
    }
    const onPointer = (event: MouseEvent) => {
      if (!rootRef.current?.contains(event.target as Node)) {
        setOpen(false);
      }
    };
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        setOpen(false);
      }
    };
    document.addEventListener('mousedown', onPointer);
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('mousedown', onPointer);
      document.removeEventListener('keydown', onKey);
    };
  }, [open]);

  return (
    <div ref={rootRef} className="relative">
      <button
        type="button"
        aria-haspopup="listbox"
        aria-expanded={open}
        aria-label={`Actieve tenant: ${active.displayName}. Klik om te wisselen.`}
        onClick={() => setOpen((value) => !value)}
        className="tenant-tint tenant-border flex h-10 min-w-64 items-center gap-2.5 rounded-lg border pr-2 pl-2.5 text-left transition hover:brightness-125"
      >
        <span className="grid size-7 shrink-0 place-items-center rounded-md bg-(--tenant)/20 text-(--tenant)">
          <Building2 className="size-4" aria-hidden="true" />
        </span>
        <span className="flex min-w-0 flex-1 flex-col leading-tight">
          <span className="truncate text-[13px] font-semibold text-fg">{active.displayName}</span>
          <span className="truncate text-[11px] text-muted">{active.primaryDomain}</span>
        </span>
        {active.isHybrid && (
          <span className="rounded bg-line px-1.5 py-0.5 text-[10px] font-semibold tracking-wide text-fg-3 uppercase">
            Hybride
          </span>
        )}
        <ChevronDown className={cx('size-4 text-muted transition', open && 'rotate-180')} aria-hidden="true" />
      </button>

      {open && (
        <div className="absolute top-full left-0 z-40 mt-1.5 w-80 overflow-hidden rounded-lg border border-line bg-raised shadow-2xl shadow-black/50">
          <div className="px-3 pt-2.5 pb-1.5 text-[11px] font-semibold tracking-wider text-subtle uppercase">
            Tenant kiezen
          </div>
          <ul role="listbox" aria-label="Tenants">
            {tenants.map((tenant) => {
              const selected = tenant.id === active.id;
              return (
                <li key={tenant.id}>
                  <button
                    type="button"
                    role="option"
                    aria-selected={selected}
                    onClick={() => {
                      onSelect(tenant.id);
                      setOpen(false);
                    }}
                    className={cx(
                      'flex w-full items-center gap-3 px-3 py-2 text-left transition',
                      selected ? 'bg-raised-2' : 'hover:bg-raised-2/70',
                    )}
                  >
                    <span
                      className="size-2.5 shrink-0 rounded-full"
                      style={{ backgroundColor: safeColor(tenant.accentColor) }}
                    />
                    <span className="flex min-w-0 flex-1 flex-col leading-tight">
                      <span className="truncate text-[13px] font-medium text-fg">{tenant.displayName}</span>
                      <span className="truncate text-[11px] text-muted">{tenant.primaryDomain}</span>
                    </span>
                    {tenant.isHybrid && <span className="text-[10px] text-subtle uppercase">Hybride</span>}
                    <span title={`Laatste verbindingstest: ${tenant.connection.overall}`}>
                      <StatusDot status={tenant.connection.overall} />
                    </span>
                    <Check className={cx('size-4 text-accent', !selected && 'invisible')} aria-hidden="true" />
                  </button>
                </li>
              );
            })}
          </ul>
          <button
            type="button"
            onClick={() => {
              setOpen(false);
              onManage();
            }}
            className="flex w-full items-center gap-2 border-t border-line px-3 py-2.5 text-left text-[13px] text-fg-3 transition hover:bg-raised-2/70 hover:text-fg"
          >
            <Settings2 className="size-4 text-muted" aria-hidden="true" />
            Tenants beheren en verbindingen testen
          </button>
        </div>
      )}
    </div>
  );
}
