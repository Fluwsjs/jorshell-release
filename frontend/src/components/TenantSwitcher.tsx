import { Check, ChevronsUpDown, Settings2 } from 'lucide-react';
import type { Tenant } from '../types';
import { CONNECTION_LABEL, connectionDot, connectionState } from '../lib/connection';
import { usePopover } from '../lib/usePopover';
import type { SignInControl } from '../lib/useSignIn';
import { cx } from '../lib/util';
import { StatusDot } from './Badges';
import { CopyButton, menuItemClass, popoverClass, TenantMark } from './ui';

interface Props {
  tenants: Tenant[];
  active: Tenant;
  signIn: SignInControl;
  /** The sidebar is narrow: only the mark. */
  collapsed: boolean;
  onSelect: (id: string) => void;
  onManage: () => void;
}

/** The tenant's mark with the state of its connection as a dot in the corner. */
function ConnectedMark({ tenant, signIn, className }: { tenant: Tenant; signIn: SignInControl; className?: string }) {
  const dot = connectionDot(tenant, signIn);
  return (
    <TenantMark tenant={tenant} className={className}>
      <span className="absolute -right-1 -bottom-1 grid size-3 place-items-center rounded-full bg-card">
        <StatusDot status={dot.status} busy={dot.busy} />
      </span>
    </TenantMark>
  );
}

export function TenantSwitcher({ tenants, active, signIn, collapsed, onSelect, onManage }: Props) {
  const { open, setOpen, ref } = usePopover();
  const activeState = CONNECTION_LABEL[connectionState(active, signIn)];

  return (
    <div ref={ref} className="relative w-full min-w-0">
      <button
        type="button"
        aria-haspopup="listbox"
        aria-expanded={open}
        aria-label={`Actieve tenant: ${active.displayName} (${active.primaryDomain}), ${activeState}. Klik om te wisselen.`}
        data-tip={collapsed ? `${active.displayName} · ${activeState}` : undefined}
        data-tip-side="right"
        onClick={() => setOpen((value) => !value)}
        className={cx(
          'flex h-11 w-full min-w-0 items-center rounded-md text-left transition-colors hover:bg-raised',
          collapsed ? 'justify-center' : 'gap-2.5 px-2',
          open && 'bg-raised',
        )}
      >
        {collapsed ? <ConnectedMark tenant={active} signIn={signIn} /> : <TenantMark tenant={active} />}
        {!collapsed && (
          <>
            <span className="flex min-w-0 flex-1 flex-col">
              <span className="truncate text-dense leading-snug font-semibold text-fg">{active.displayName}</span>
              <span className="truncate text-meta text-muted">
                {active.primaryDomain}
                {active.isHybrid && ' · hybride'}
              </span>
            </span>
            <ChevronsUpDown className="size-3.5 shrink-0 text-subtle" aria-hidden="true" />
          </>
        )}
      </button>

      {open && (
        <div
          className={cx(
            popoverClass,
            collapsed ? 'top-0 left-full ml-3' : 'top-full left-0 mt-1.5',
            'w-[22rem] origin-top-left overflow-hidden',
          )}
        >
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
                    <ConnectedMark tenant={tenant} signIn={signIn} className="size-6 text-meta" />
                    <span className="flex min-w-0 flex-1 flex-col leading-tight">
                      <span className="truncate text-dense font-medium text-fg">{tenant.displayName}</span>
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
