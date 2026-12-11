import { Check, ChevronDown, Settings2 } from 'lucide-react';
import type { Tenant } from '../types';
import { CONNECTION_LABEL, connectionState, type ConnectionState } from '../lib/connection';
import { usePopover } from '../lib/usePopover';
import type { SignInControl } from '../lib/useSignIn';
import { cx, safeColor } from '../lib/util';
import { CopyButton } from './ui';

interface Props {
  tenants: Tenant[];
  active: Tenant;
  signIn: SignInControl;
  onSelect: (id: string) => void;
  onManage: () => void;
}

const STATE_TONE: Record<ConnectionState, string> = {
  app: 'text-muted',
  'signing-in': 'text-muted',
  connected: 'text-risk-read',
  partial: 'text-risk-change',
  'signed-out': 'text-risk-change',
};

/** The tenant's own color: the only place besides the stripe at the top where it is used. */
function TenantDot({ color, halo = false }: { color: string; halo?: boolean }) {
  return (
    <span
      aria-hidden="true"
      className="size-2.5 shrink-0 rounded-full"
      style={{ backgroundColor: color, boxShadow: halo ? `0 0 0 4px color-mix(in srgb, ${color} 22%, transparent)` : undefined }}
    />
  );
}

export function TenantSwitcher({ tenants, active, signIn, onSelect, onManage }: Props) {
  const { open, setOpen, ref } = usePopover();

  return (
    <div ref={ref} className="relative min-w-0">
      <button
        type="button"
        aria-haspopup="listbox"
        aria-expanded={open}
        aria-label={`Actieve tenant: ${active.displayName} (${active.primaryDomain}). Klik om te wisselen.`}
        onClick={() => setOpen((value) => !value)}
        className="flex h-10 max-w-72 min-w-0 items-center gap-3 rounded-lg pr-2 pl-2.5 text-left transition hover:bg-raised"
      >
        <TenantDot color={safeColor(active.accentColor)} halo />
        <span className="flex min-w-0 flex-col leading-tight">
          <span className="truncate text-sm font-semibold text-fg">{active.displayName}</span>
          <span className="truncate text-xs text-muted">{active.primaryDomain}</span>
        </span>
        {active.isHybrid && (
          <span className="rounded-sm bg-raised-2 px-1.5 py-0.5 text-[10px] font-semibold tracking-wide text-fg-3 uppercase">Hybride</span>
        )}
        <ChevronDown className={cx('size-4 shrink-0 text-muted transition', open && 'rotate-180')} aria-hidden="true" />
      </button>

      {open && (
        <div className="pop-in absolute top-full left-0 z-40 mt-1.5 w-[22rem] origin-top-left overflow-hidden rounded-xl border border-line bg-card shadow-(--shadow-pop)">
          <div className="eyebrow px-3 pt-3 pb-1.5">Tenant kiezen</div>
          <ul role="listbox" aria-label="Tenants" className="max-h-[50vh] overflow-y-auto pb-1">
            {tenants.map((tenant) => {
              const selected = tenant.id === active.id;
              const state = connectionState(tenant, signIn);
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
                      selected ? 'bg-raised' : 'hover:bg-raised',
                    )}
                  >
                    <TenantDot color={safeColor(tenant.accentColor)} />
                    <span className="flex min-w-0 flex-1 flex-col leading-tight">
                      <span className="truncate text-[13px] font-medium text-fg">{tenant.displayName}</span>
                      <span className="truncate text-xs text-muted">{tenant.primaryDomain}</span>
                    </span>
                    <span className={cx('shrink-0 text-xs', STATE_TONE[state])}>{CONNECTION_LABEL[state]}</span>
                    <Check className={cx('size-4 shrink-0 text-accent', !selected && 'invisible')} aria-hidden="true" />
                  </button>
                </li>
              );
            })}
          </ul>
          <div className="flex items-center gap-2 border-t border-line px-3 py-2">
            <div className="min-w-0 flex-1">
              <p className="text-xs text-muted">Tenant-ID van {active.displayName}</p>
              <p className="truncate font-mono text-xs text-fg-3">{active.tenantId}</p>
            </div>
            <CopyButton value={active.tenantId} label="Tenant-ID kopiëren" />
          </div>
          <button
            type="button"
            onClick={() => {
              setOpen(false);
              onManage();
            }}
            className="flex w-full items-center gap-2 border-t border-line px-3 py-2.5 text-left text-[13px] text-fg-3 transition hover:bg-raised hover:text-fg"
          >
            <Settings2 className="size-4 text-muted" aria-hidden="true" />
            Tenantbeheer
          </button>
        </div>
      )}
    </div>
  );
}
