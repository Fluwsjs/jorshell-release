import { Check, ChevronsUpDown, Settings2 } from 'lucide-react';
import type { Tenant } from '../types';
import { CONNECTION_LABEL, connectionDot, connectionState } from '../lib/connection';
import { usePopover } from '../lib/usePopover';
import type { SignInControl } from '../lib/useSignIn';
import { cx, safeColor } from '../lib/util';
import { StatusDot } from './Badges';
import { CopyButton, menuItemClass, popoverClass } from './ui';

interface Props {
  tenants: Tenant[];
  active: Tenant;
  signIn: SignInControl;
  onSelect: (id: string) => void;
  onManage: () => void;
}

/**
 * The tenant's mark: its first letter on its own color (the only place besides the stripe at the
 * top where that color is used), with the connection as a dot in the corner.
 */
function TenantMark({ tenant, signIn, size = 'md' }: { tenant: Tenant; signIn: SignInControl; size?: 'md' | 'sm' }) {
  const color = safeColor(tenant.accentColor);
  const dot = connectionDot(tenant, signIn);
  return (
    <span
      aria-hidden="true"
      className={cx(
        'relative grid shrink-0 place-items-center rounded-md font-semibold text-fg',
        size === 'md' ? 'size-7 text-body' : 'size-6 text-meta',
      )}
      style={{
        backgroundColor: `color-mix(in srgb, ${color} 22%, transparent)`,
        boxShadow: `inset 0 0 0 1px color-mix(in srgb, ${color} 55%, transparent)`,
      }}
    >
      {tenant.displayName.trim().charAt(0).toUpperCase() || '?'}
      <span className="absolute -right-1 -bottom-1 grid size-3 place-items-center rounded-full bg-panel">
        <StatusDot status={dot.status} busy={dot.busy} />
      </span>
    </span>
  );
}

export function TenantSwitcher({ tenants, active, signIn, onSelect, onManage }: Props) {
  const { open, setOpen, ref } = usePopover();
  const activeState = CONNECTION_LABEL[connectionState(active, signIn)];

  return (
    <div ref={ref} className="relative min-w-0">
      <button
        type="button"
        aria-haspopup="listbox"
        aria-expanded={open}
        aria-label={`Actieve tenant: ${active.displayName} (${active.primaryDomain}), ${activeState}. Klik om te wisselen.`}
        title={`${active.displayName} · ${activeState}`}
        onClick={() => setOpen((value) => !value)}
        className={cx(
          'flex h-9 max-w-64 min-w-0 items-center gap-2.5 rounded-lg pr-1.5 pl-1 text-left transition hover:bg-raised',
          open && 'bg-raised',
        )}
      >
        <TenantMark tenant={active} signIn={signIn} />
        <span className="flex min-w-0 flex-col leading-tight">
          <span className="truncate text-body font-semibold text-fg">{active.displayName}</span>
          <span className="hidden truncate text-meta text-muted md:block">{active.primaryDomain}</span>
        </span>
        {active.isHybrid && (
          <span className="hidden rounded-sm bg-raised-2 px-1.5 py-0.5 text-micro font-semibold tracking-wide text-fg-3 uppercase lg:inline">
            Hybride
          </span>
        )}
        <ChevronsUpDown className="size-3.5 shrink-0 text-subtle" aria-hidden="true" />
      </button>

      {open && (
        <div className={cx(popoverClass, 'top-full left-0 mt-1.5 w-[22rem] origin-top-left overflow-hidden')}>
          <div className="eyebrow px-3 pt-3 pb-1.5">Tenant kiezen</div>
          <ul role="listbox" aria-label="Tenants" className="max-h-[50vh] space-y-0.5 overflow-y-auto px-1.5 pb-1.5">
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
                      'flex w-full items-center gap-3 rounded-md px-2 py-1.5 text-left transition duration-150',
                      selected ? 'bg-raised' : 'hover:bg-raised',
                    )}
                  >
                    <TenantMark tenant={tenant} signIn={signIn} size="sm" />
                    <span className="flex min-w-0 flex-1 flex-col leading-tight">
                      <span className="truncate text-body font-medium text-fg">{tenant.displayName}</span>
                      <span className="truncate text-xs text-muted">{tenant.primaryDomain}</span>
                    </span>
                    <span className="shrink-0 text-meta text-muted">{CONNECTION_LABEL[connectionState(tenant, signIn)]}</span>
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
          <div className="border-t border-line p-1.5">
            <button
              type="button"
              onClick={() => {
                setOpen(false);
                onManage();
              }}
              className={menuItemClass}
            >
              <Settings2 className="size-4 text-muted" aria-hidden="true" />
              Tenantbeheer
            </button>
          </div>
        </div>
      )}
    </div>
  );
}
